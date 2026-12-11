"""The panel's calls to bookmanagerd: /info and everything under /admin/
(notes/Admin-protocol.md), as the admin program and the command line make
them.

Two ways in, both proved before anything goes to the server:

- LOCAL (the panel on the server's own computer, as the server's user):
  the command line's token from the server's settings file, sent as
  X-Link-Token to 127.0.0.1 only - and only after /info?control=N has
  answered the proof only that server can make (uControl.RunningPort).
- REMOTE (the panel on another computer): link 2, as the admin program
  since build 28. The panel is paired once by the server's admin token,
  which is proved and never sent (POST /admin/adopt); the pairing's token
  is made at both ends and kept in the panel's own state file. Before
  every session the server proves it holds that pairing, bound to the
  address called (12a); each call is then signed (12b), a body named in
  the address (body=<SHA-256>, delivery 29).

No token, admin token or pairing code is ever logged or printed here.
"""

import hashlib
import hmac
import http.client
import json
import os
import re
import secrets
import socket
import time

# The link's ports (common/uLinkCommon.pas).
LINK_HTTP_PORT = 47821
# How many ports from LINK_HTTP_PORT a server may listen on.
LINK_HTTP_PORTS = 10
# The UDP port of the announcements.
LINK_DISCOVERY_PORT = 47820
# What a BookManager calls itself in /info and its announcements.
APP_SERVER = "BookManager"
# The first build of bookmanagerd that proves itself to the command line
# and to an admin program (delivery 28).
SERVER_BUILD_MIN = 28
# An answer is read to this many bytes and no further.
ANSWER_MOST = 4 * 1024 * 1024
# How long a call may take, s.
TIMEOUT = 4.0
# ... one that makes the server ask a reader (it gives the reader 5 s + 5 s).
TIMEOUT_READER = 12.0
# The text a link 2 server answers when a session was forgotten.
SESSION_GONE = "session gone"


class AdminError(Exception):
    """A call that did not work: the server's own words, or what went wrong
    on the way. status: the HTTP status, 0 = the server was not reached."""

    def __init__(self, status, text):
        """An error with its HTTP status."""
        super().__init__(text)
        # 0 not reached, 401 not paired, 403 not allowed, 404 no such thing.
        self.status = status


class NotPaired(AdminError):
    """The server holds no pairing with this panel (any more)."""


def hmac_hex(key, text):
    """HMAC-SHA256 as the link writes it: 64 lower-case hex digits, the key
    the bytes of the token's text. text: a str (UTF-8) or bytes."""
    if isinstance(text, str):
        text = text.encode("utf-8")
    return hmac.new(key.encode("utf-8"), text, hashlib.sha256).hexdigest()


def new_nonce():
    """A nonce or a token of the link: 32 lower-case hex digits."""
    return secrets.token_hex(16)


def is_nonce(text):
    """Whether text is 32 hex digits."""
    return bool(re.fullmatch(r"[0-9a-fA-F]{32}", text or ""))


def clean_id(text):
    """An id as it is kept and compared: lower case, no braces, trimmed."""
    return (text or "").strip().lower().replace("{", "").replace("}", "")


def link_unescape(target):
    """A call's target as both ends sign it (uLinkCommon.LinkUnescape): each
    %XX made its byte, '+' left as it is. Bytes."""
    raw = target.encode("utf-8")
    out = bytearray()
    i = 0
    while i < len(raw):
        if raw[i] == 0x25 and i + 2 < len(raw) and re.fullmatch(rb"[0-9a-fA-F]{2}", raw[i + 1:i + 3]):
            out.append(int(raw[i + 1:i + 3], 16))
            i += 3
        else:
            out.append(raw[i])
            i += 1
    return bytes(out)


def url_encode(text):
    """A value for an address's query, as uLinkCommon.UrlEncode makes it."""
    plain = set(b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
    return "".join(chr(b) if b in plain else "%%%02X" % b for b in text.encode("utf-8"))


def server_proof(token, server_id, client_id, nonce, address):
    """/info's proof (12a)."""
    return hmac_hex(token.lower(), "link2 server %s %s %s %s" % (server_id.lower(), client_id.lower(),
                                                                 nonce.lower(), address))


def call_proof(token, session, nonce, method, target):
    """A link 2 call's proof (12b)."""
    head = "link2 call %s %s %s " % (session.lower(), nonce.lower(), method.upper())
    return hmac_hex(token.lower(), head.encode("utf-8") + link_unescape(target))


def paired_proof(token, nonce):
    """What /admin/adopt answers (12c)."""
    return hmac_hex(token.lower(), "link2 paired " + nonce.lower())


def admin_proof(admin_token, server_id, client_id, nonce):
    """The proof that the admin token is held, the token never sent."""
    return hmac_hex(admin_token.strip().lower(), "bookmanagerd admin %s %s %s" % (
        server_id.lower(), client_id.lower(), nonce.lower()))


def admin_pairing_token(admin_token, server_id, client_id):
    """The pairing's token both ends make from the admin token."""
    return hmac_hex(admin_token.strip().lower(), "bookmanagerd admin token %s %s" % (
        server_id.lower(), client_id.lower()))[:32]


def control_proof(local_token, server_id, nonce, address):
    """The answer that proves the server on 127.0.0.1 is the one whose
    settings the command line (and this panel) read."""
    return hmac_hex(local_token.strip().lower(), "bookmanagerd control %s %s %s" % (
        server_id.lower(), nonce.lower(), address))


def self_test():
    """The link's HMACs against epubunum's Link-protocol test vectors (12a,
    12c). None when all are right, else what failed."""
    if server_proof("0123456789abcdef0123456789abcdef", "6f1d2c3b-aaaa-4bbb-8ccc-0123456789ab",
                    "9e8d7c6b-1111-4222-8333-444455556666", "00112233445566778899aabbccddeeff",
                    "192.168.1.20:47821") != "7915ec905401e944dcb83a1d635d4e8951dd68c0920099a72f935adbe37e1099":
        return "the server proof (12a) is not its test vector"
    token = hmac_hex("00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff",
                     "link2 token 6f1d2c3b-aaaa-4bbb-8ccc-0123456789ab 9e8d7c6b-1111-4222-8333-444455556666")[:32]
    if token != "d84d1dbd54a5a108ed1afd1f24a88a6e":
        return "the ticket token (12c) is not its test vector"
    if paired_proof(token, "00112233445566778899aabbccddeeff") != \
            "7a3591828e83e390705c261ccb03383deac9cbced6f1044789b8ab12915b8ccf":
        return "the pairing proof (12c) is not its test vector"
    return None


def build_of(version):
    """The build of a version text "0.0.28" (-1 = not one)."""
    try:
        return int(str(version).rsplit(".", 1)[-1])
    except ValueError:
        return -1


def http_call(host, port, method, target, headers=None, body=None, timeout=TIMEOUT):
    """One HTTP call as it is: (status, the JSON object answered or None).
    Raises AdminError(0, ...) when nothing answered."""
    conn = http.client.HTTPConnection(host, port, timeout=timeout)
    try:
        heads = dict(headers or {})
        data = None
        if body is not None:
            data = body.encode("utf-8")
            heads["Content-Type"] = "application/json"
        conn.request(method, target, body=data, headers=heads)
        resp = conn.getresponse()
        raw = resp.read(ANSWER_MOST + 1)
        if len(raw) > ANSWER_MOST:
            raise AdminError(0, "%s:%d answered more than %d bytes" % (host, port, ANSWER_MOST))
        try:
            obj = json.loads(raw.decode("utf-8"))
        except ValueError:
            obj = None
        if not isinstance(obj, dict):
            obj = None
        return resp.status, obj
    except (OSError, http.client.HTTPException) as e:
        raise AdminError(0, "%s:%d was not reached: %s" % (host, port, e))
    finally:
        conn.close()


def checked(host, port, status, obj):
    """An answer as Call takes it: the object when status is 200 and ok is
    not false, else AdminError with the server's words."""
    if obj is None:
        raise AdminError(status, "%s:%d answered %d" % (host, port, status))
    if status != 200 or obj.get("ok", True) is False:
        raise AdminError(status, str(obj.get("error") or "%s:%d answered %d" % (host, port, status)))
    return obj


def resolve_ipv4(host):
    """host as an IPv4 address in digits (a proof is bound to the address
    called). None when it is not found."""
    try:
        return socket.gethostbyname(host)
    except OSError:
        return None


def split_address(text):
    """'host' or 'host:port' taken apart: (host, port), port 0 when none."""
    text = (text or "").strip()
    if text.lower().startswith("http://"):
        text = text[7:]
    text = text.split("/", 1)[0]
    port = 0
    if ":" in text:
        text, p = text.rsplit(":", 1)
        try:
            port = int(p)
        except ValueError:
            port = 0
        if not 0 < port < 65536:
            port = 0
    return text.strip(), port


def listen_for_servers(seconds=3.0, want_id=None):
    """Listens to the announcements on UDP 47820 for a while: {id: (address,
    port, name)} of the BookManagers heard. Stops at once when want_id is
    heard. Empty when the port cannot be listened on."""
    found = {}
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        if hasattr(socket, "SO_REUSEPORT"):
            try:
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
            except OSError:
                pass
        sock.bind(("", LINK_DISCOVERY_PORT))
    except OSError:
        sock.close()
        return found
    end = time.monotonic() + seconds
    try:
        while True:
            left = end - time.monotonic()
            if left <= 0:
                break
            sock.settimeout(left)
            try:
                data, (addr, _) = sock.recvfrom(4096)
            except socket.timeout:
                break
            except OSError:
                break
            try:
                obj = json.loads(data.decode("utf-8"))
            except ValueError:
                continue
            if not isinstance(obj, dict) or obj.get("app") != APP_SERVER or obj.get("bye"):
                continue
            sid = clean_id(str(obj.get("id", "")))
            try:
                port = int(obj.get("port", 0))
            except (TypeError, ValueError):
                continue
            if not sid or not 0 < port < 65536:
                continue
            found[sid] = (addr, port, str(obj.get("nick") or obj.get("name") or ""))
            if want_id and sid == clean_id(want_id):
                break
    finally:
        sock.close()
    return found


def find_server_port(host, port=0, client_name=""):
    """Looks for a BookManager at host: at port when not 0, else 47821 -
    47830. (port, its /info) or (0, None)."""
    ports = [port] if port else range(LINK_HTTP_PORT, LINK_HTTP_PORT + LINK_HTTP_PORTS)
    for p in ports:
        began = time.monotonic()
        try:
            status, info = http_call(host, p, "GET", "/info", {"X-Link-Client": url_encode(client_name)})
        except AdminError:
            info = None
            if time.monotonic() - began > TIMEOUT / 2:
                # nobody at the address: the other ports would each wait as long
                return 0, None
            continue
        if info and info.get("app") == APP_SERVER:
            return p, info
    return 0, None


def fits(info, server_id=None):
    """Why /info's answer is not a server this panel can manage ('' = it
    is)."""
    if not info or info.get("app") != APP_SERVER:
        return "this is not a BookManager"
    if not info.get("headless"):
        return "this is a BookManager with a window of its own"
    if server_id and clean_id(str(info.get("id", ""))) != clean_id(server_id):
        return "another server answers at this address now (%s)" % info.get("name", "?")
    if int(info.get("link", 1) or 1) < 2 or build_of(info.get("version", "")) < SERVER_BUILD_MIN:
        return "bookmanagerd %s is too old: build %d or later proves itself first" % (
            info.get("version", "?"), SERVER_BUILD_MIN)
    return ""


class LocalClient:
    """The server on this computer, by the command line's token from its
    settings file (which only the server's user reads)."""

    def __init__(self, settings_path, client_name):
        """A client for the server whose settings are at settings_path."""
        # The server's settings file (bookmanagerd.json).
        self.settings_path = settings_path
        # The name sent as X-Link-Client.
        self.client_name = client_name
        # The port the server proved itself on (0 = not found yet).
        self.port = 0
        # The settings' id and command-line token, read by _read.
        self._id = ""
        self._token = ""
        # The settings' ports.
        self._ports = []

    @property
    def where(self):
        """Where the server is, for the screen."""
        return "127.0.0.1:%d" % self.port if self.port else "this computer"

    def _read(self):
        """The settings file read again: the server writes its token there
        when it starts."""
        try:
            with open(self.settings_path, "r", encoding="utf-8") as f:
                root = json.load(f)
        except OSError as e:
            raise AdminError(0, "the server's settings cannot be read (%s) - run the panel as the "
                                "server's user" % e.strerror)
        except ValueError:
            raise AdminError(0, "the server's settings file is not JSON")
        self._id = clean_id(str(root.get("id", "")))
        self._token = str(root.get("localToken", "")).strip()
        first = int(root.get("port", LINK_HTTP_PORT) or LINK_HTTP_PORT)
        listening = int(root.get("listening", 0) or 0)
        self._ports = ([listening] if listening > 0 else []) + [
            p for p in range(first, first + LINK_HTTP_PORTS) if p != listening and p < 65536]
        if not self._id or not self._token:
            raise AdminError(0, "the server has not run yet with these settings (no id or token in them)")

    def connect(self):
        """Finds the server on 127.0.0.1 and has it prove it is the one of
        the settings. Raises AdminError."""
        self.port = 0
        self._read()
        nonce = new_nonce()
        for p in self._ports:
            try:
                status, info = http_call("127.0.0.1", p, "GET", "/info?control=" + nonce,
                                         {"X-Link-Client": url_encode(self.client_name)}, timeout=1.5)
            except AdminError:
                continue
            if status != 200 or not info or info.get("app") != APP_SERVER:
                continue
            if clean_id(str(info.get("id", ""))) != self._id:
                continue
            why = fits(info, self._id)
            if why:
                raise AdminError(0, why)
            expected = control_proof(self._token, self._id, nonce, "127.0.0.1:%d" % p)
            if not hmac.compare_digest(str(info.get("control", "")).lower(), expected):
                raise AdminError(0, "something on 127.0.0.1:%d answers with the server's id but does not "
                                    "prove it is the server - nothing was sent to it" % p)
            self.port = p
            return info
        raise AdminError(0, "the server is not running on this computer")

    def call(self, method, path, body=None, timeout=TIMEOUT):
        """One /admin/ call; the answer's object. Found again once when the
        server started again (a new port or token)."""
        for attempt in (1, 2):
            if not self.port:
                self.connect()
            text = None if body is None else json.dumps(body)
            try:
                status, obj = http_call("127.0.0.1", self.port, method, path,
                                        {"X-Link-Client": url_encode(self.client_name),
                                         "X-Link-Token": self._token}, text, timeout)
            except AdminError:
                self.port = 0
                if attempt == 2:
                    raise
                continue
            if status == 401 and attempt == 1:
                self.port = 0
                continue
            return checked("127.0.0.1", self.port, status, obj)
        raise AdminError(0, "not reached")


class RemoteClient:
    """A server on the network, by a pairing made from its admin token
    (link 2: proved, signed, no token sent)."""

    def __init__(self, state, client_name):
        """A client for the server named in state (a PanelState)."""
        # The panel's own state: its id, the server's id and address, the
        # pairing's token.
        self.state = state
        # The name sent as X-Link-Client.
        self.client_name = client_name
        # The address called (IPv4 digits) and port; None = not found yet.
        self.host = None
        self.port = 0
        # The session /info gave with its proof ('' = not proved).
        self._session = ""

    @property
    def where(self):
        """Where the server is, for the screen."""
        return "%s:%d" % (self.host, self.port) if self.host else (self.state.get("server") or "the network")

    def _locate(self):
        """The server's address: the one configured, else the one it
        announces itself from (its id). Raises AdminError."""
        wanted = self.state.get("server") or ""
        sid = self.state.get("serverId") or ""
        if wanted and wanted != "auto":
            host, port = split_address(wanted)
            ip = resolve_ipv4(host)
            if not ip:
                raise AdminError(0, "%s is not found on the network" % host)
            port, info = find_server_port(ip, port, self.client_name)
            if not port:
                raise AdminError(0, "no BookManager answers at %s" % wanted)
            self.host, self.port = ip, port
            return info
        heard = listen_for_servers(3.0 if sid else 4.0, sid)
        if sid:
            if sid in heard:
                self.host, self.port = heard[sid][0], heard[sid][1]
                return None
            raise AdminError(0, "the server is not heard on the network")
        # not paired yet: the one bookmanagerd heard (a BookManager with a
        # window announces itself too)
        fit = []
        for one, (addr, port, name) in sorted(heard.items()):
            try:
                status, info = http_call(addr, port, "GET", "/info", {"X-Link-Client": url_encode(self.client_name)})
            except AdminError:
                continue
            if info and info.get("headless"):
                fit.append((addr, port, name, info))
        if len(fit) == 1:
            self.host, self.port = fit[0][0], fit[0][1]
            return fit[0][3]
        if not fit:
            raise AdminError(0, "no bookmanagerd is heard on the network - name its address")
        raise AdminError(0, "more than one bookmanagerd is heard (%s) - name its address" % ", ".join(
            "%s at %s" % (f[2], f[0]) for f in fit))

    def prove(self):
        """/info with a nonce: the server proves it holds our pairing, bound
        to the address called. Raises NotPaired or AdminError."""
        self._session = ""
        token = self.state.get("token") or ""
        sid = self.state.get("serverId") or ""
        cid = self.state.client_id
        if not token or not sid:
            raise NotPaired(401, "the panel is not paired with a server")
        if not self.host:
            self._locate()
        nonce = new_nonce()
        status, info = http_call(self.host, self.port, "GET",
                                 "/info?client=%s&nonce=%s" % (url_encode(cid), nonce),
                                 {"X-Link-Client": url_encode(self.client_name)})
        why = fits(info, sid)
        if why:
            self.host = None
            raise AdminError(0, why)
        if not info.get("paired"):
            raise NotPaired(401, "the server holds no pairing with this panel (any more)")
        expected = server_proof(token, sid, cid, nonce, "%s:%d" % (self.host, self.port))
        session = str(info.get("session", "")).lower()
        if not hmac.compare_digest(str(info.get("proof", "")).lower(), expected) or not is_nonce(session):
            self.host = None
            raise AdminError(0, "the server at %s did not prove our pairing - nothing was sent to it" % self.where)
        self._session = session
        return info

    def _send(self, method, target, text, timeout):
        """One signed call as it is: (status, object)."""
        nonce = new_nonce()
        heads = {
            "X-Link-Client": url_encode(self.client_name),
            "X-Link-Id": self.state.client_id,
            "X-Link-Session": self._session,
            "X-Link-Nonce": nonce,
            "X-Link-Proof": call_proof(self.state.get("token"), self._session, nonce, method, target),
        }
        return http_call(self.host, self.port, method, target, heads, text, timeout)

    def call(self, method, path, body=None, timeout=TIMEOUT):
        """One /admin/ call; the answer's object. A forgotten session is
        proved again and the call made once more."""
        text = None if body is None else json.dumps(body)
        target = path
        if text is not None:
            # the body named in the address, which is what the proof signs
            target += ("&" if "?" in target else "?") + "body=" + hashlib.sha256(text.encode("utf-8")).hexdigest()
        if not self._session:
            self.prove()
        try:
            status, obj = self._send(method, target, text, timeout)
        except AdminError:
            # the address may have changed (DHCP): found again next time
            self.host = None
            self._session = ""
            raise
        if status == 401 and obj and obj.get("error") == SESSION_GONE:
            self.prove()
            status, obj = self._send(method, target, text, timeout)
        if status == 401:
            self._session = ""
            raise NotPaired(401, str((obj or {}).get("error") or "not paired"))
        return checked(self.host, self.port, status, obj)

    def adopt(self, admin_token, address=None):
        """Pairs the panel as admin by the server's admin token, which is
        proved and never sent. The server's name. Raises AdminError."""
        if address:
            self.state.set("server", address)
        self.host = None
        info = self._locate()
        if info is None:
            port, info = find_server_port(self.host, self.port, self.client_name)
        why = fits(info)
        if why:
            raise AdminError(0, why)
        sid = clean_id(str(info.get("id", "")))
        cid = self.state.client_id
        nonce = new_nonce()
        made = admin_pairing_token(admin_token, sid, cid)
        status, obj = http_call(self.host, self.port, "POST", "/admin/adopt?client=%s&nonce=%s&proof=%s" % (
            url_encode(cid), nonce, admin_proof(admin_token, sid, cid, nonce)),
            {"X-Link-Client": url_encode(self.client_name)})
        obj = checked(self.host, self.port, status, obj)
        if not hmac.compare_digest(str(obj.get("proof", "")).lower(), paired_proof(made, nonce)):
            raise AdminError(0, "the server did not prove the pairing - nothing was kept")
        self.state.set("serverId", sid)
        self.state.set("token", made)
        self.state.save()
        self._session = ""
        return str(info.get("nick") or info.get("name") or "")


class PanelState:
    """The panel's own settings and pairing: one JSON file, readable by its
    owner only, written beside itself and put in place by one rename."""

    def __init__(self, path):
        """The state kept at path (read when it is there)."""
        # Where it is kept.
        self.path = path
        # Its values.
        self.data = {}
        try:
            with open(path, "r", encoding="utf-8") as f:
                obj = json.load(f)
            if isinstance(obj, dict):
                self.data = obj
        except (OSError, ValueError):
            pass
        if not clean_id(self.data.get("clientId", "")):
            import uuid
            self.data["clientId"] = str(uuid.uuid4())
            self.save()

    @property
    def client_id(self):
        """This panel's install id (made once)."""
        return clean_id(self.data.get("clientId", ""))

    def get(self, name, default=None):
        """A value."""
        return self.data.get(name, default)

    def set(self, name, value):
        """A value changed (saved by save)."""
        if value is None:
            self.data.pop(name, None)
        else:
            self.data[name] = value

    def save(self):
        """Written beside the file and renamed over it, mode 600."""
        folder = os.path.dirname(self.path) or "."
        os.makedirs(folder, exist_ok=True)
        temp = self.path + ".new"
        fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(self.data, f, indent=2, sort_keys=True)
            f.write("\n")
        os.replace(temp, self.path)
