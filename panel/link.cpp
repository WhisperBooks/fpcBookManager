// link.cpp - the calls of link.hpp.
#include "link.hpp"

#include <arpa/inet.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>

#include <cerrno>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <sstream>

#include "sha256.hpp"

namespace lc {

namespace {

// What a BookManager calls itself.
const char* APP_SERVER = "BookManager";
// An answer is read to this many bytes and no further.
const size_t ANSWER_MOST = 4 * 1024 * 1024;
// The text a link 2 server answers when a session was forgotten.
const char* SESSION_GONE = "session gone";

// Seconds since some start.
double monotonic() {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

// s lower case.
std::string lower(std::string s) {
    for (auto& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

// s upper case.
std::string upper(std::string s) {
    for (auto& c : s) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    return s;
}

// s without blanks around it.
std::string trim(const std::string& s) {
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos) return "";
    size_t b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

// Two secrets compared in a time that does not tell where they differ.
bool sameSecret(const std::string& a, const std::string& b) {
    if (a.size() != b.size() || a.empty()) return false;
    unsigned char d = 0;
    for (size_t i = 0; i < a.size(); i++) d |= static_cast<unsigned char>(a[i] ^ b[i]);
    return d == 0;
}

// n random bytes of the system's source.
std::string randomBytes(size_t n) {
    std::string out(n, '\0');
    size_t got = 0;
    while (got < n) {
        ssize_t r = getrandom(&out[got], n - got, 0);
        if (r < 0) {
            if (errno == EINTR) continue;
            throw std::runtime_error("no random bytes could be had");
        }
        got += static_cast<size_t>(r);
    }
    return out;
}

// Bytes as lower-case hex.
std::string hex(const std::string& b) {
    static const char* d = "0123456789abcdef";
    std::string out;
    for (unsigned char c : b) {
        out += d[c >> 4];
        out += d[c & 15];
    }
    return out;
}

// The X-Link-Client header.
std::pair<std::string, std::string> clientHeader(const std::string& name) {
    return {"X-Link-Client", urlEncode(name)};
}

// An answer's body put together when it came in chunks.
std::string unchunk(const std::string& body) {
    std::string out;
    size_t i = 0;
    while (i < body.size()) {
        size_t eol = body.find("\r\n", i);
        if (eol == std::string::npos) break;
        unsigned long n = std::strtoul(body.substr(i, eol - i).c_str(), nullptr, 16);
        i = eol + 2;
        if (n == 0) break;
        out += body.substr(i, n);
        i += n + 2;
    }
    return out;
}

}  // namespace

AdminError notPaired(const std::string& text) {
    AdminError e(401, text);
    e.notPaired = true;
    return e;
}

std::string hmacHex(const std::string& key, const std::string& text) { return hmacSha256Hex(key, text); }

std::string newNonce() { return hex(randomBytes(16)); }

std::string newUuid() {
    std::string b = randomBytes(16);
    b[6] = static_cast<char>((b[6] & 0x0F) | 0x40);
    b[8] = static_cast<char>((b[8] & 0x3F) | 0x80);
    std::string h = hex(b);
    return h.substr(0, 8) + "-" + h.substr(8, 4) + "-" + h.substr(12, 4) + "-" + h.substr(16, 4) + "-" +
           h.substr(20);
}

bool isNonce(const std::string& text) {
    if (text.size() != 32) return false;
    for (char c : text)
        if (!std::isxdigit(static_cast<unsigned char>(c))) return false;
    return true;
}

std::string cleanId(const std::string& text) {
    std::string out;
    for (char c : lower(trim(text)))
        if (c != '{' && c != '}') out += c;
    return out;
}

std::string urlEncode(const std::string& text) {
    std::string out;
    for (unsigned char c : text) {
        if (std::isalnum(c) || c == '-' || c == '_' || c == '.' || c == '~') {
            out += static_cast<char>(c);
        } else {
            char buf[4];
            std::snprintf(buf, sizeof buf, "%%%02X", c);
            out += buf;
        }
    }
    return out;
}

std::string linkUnescape(const std::string& target) {
    std::string out;
    for (size_t i = 0; i < target.size(); i++) {
        if (target[i] == '%' && i + 2 < target.size() && std::isxdigit(static_cast<unsigned char>(target[i + 1])) &&
            std::isxdigit(static_cast<unsigned char>(target[i + 2]))) {
            out += static_cast<char>(std::strtol(target.substr(i + 1, 2).c_str(), nullptr, 16));
            i += 2;
        } else {
            out += target[i];
        }
    }
    return out;
}

std::string serverProof(const std::string& token, const std::string& sid, const std::string& cid,
                        const std::string& nonce, const std::string& address) {
    return hmacHex(lower(token), "link2 server " + lower(sid) + " " + lower(cid) + " " + lower(nonce) + " " + address);
}

std::string callProof(const std::string& token, const std::string& session, const std::string& nonce,
                      const std::string& method, const std::string& target) {
    return hmacHex(lower(token), "link2 call " + lower(session) + " " + lower(nonce) + " " + upper(method) + " " +
                                     linkUnescape(target));
}

std::string pairedProof(const std::string& token, const std::string& nonce) {
    return hmacHex(lower(token), "link2 paired " + lower(nonce));
}

std::string adminProof(const std::string& adminToken, const std::string& sid, const std::string& cid,
                       const std::string& nonce) {
    return hmacHex(lower(trim(adminToken)), "bookmanagerd admin " + lower(sid) + " " + lower(cid) + " " + lower(nonce));
}

std::string adminPairingToken(const std::string& adminToken, const std::string& sid, const std::string& cid) {
    return hmacHex(lower(trim(adminToken)), "bookmanagerd admin token " + lower(sid) + " " + lower(cid)).substr(0, 32);
}

std::string controlProof(const std::string& localToken, const std::string& sid, const std::string& nonce,
                         const std::string& address) {
    return hmacHex(lower(trim(localToken)), "bookmanagerd control " + lower(sid) + " " + lower(nonce) + " " + address);
}

std::string selfTest() {
    if (sha256Hex("abc") != "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        return "SHA-256 is not its test vector";
    if (serverProof("0123456789abcdef0123456789abcdef", "6f1d2c3b-aaaa-4bbb-8ccc-0123456789ab",
                    "9e8d7c6b-1111-4222-8333-444455556666", "00112233445566778899aabbccddeeff",
                    "192.168.1.20:47821") != "7915ec905401e944dcb83a1d635d4e8951dd68c0920099a72f935adbe37e1099")
        return "the server proof (12a) is not its test vector";
    std::string token = hmacHex("00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff",
                                "link2 token 6f1d2c3b-aaaa-4bbb-8ccc-0123456789ab 9e8d7c6b-1111-4222-8333-444455556666")
                            .substr(0, 32);
    if (token != "d84d1dbd54a5a108ed1afd1f24a88a6e") return "the ticket token (12c) is not its test vector";
    if (pairedProof(token, "00112233445566778899aabbccddeeff") !=
        "7a3591828e83e390705c261ccb03383deac9cbced6f1044789b8ab12915b8ccf")
        return "the pairing proof (12c) is not its test vector";
    return "";
}

int buildOf(const std::string& version) {
    size_t p = version.rfind('.');
    std::string tail = p == std::string::npos ? version : version.substr(p + 1);
    if (tail.empty()) return -1;
    for (char c : tail)
        if (!std::isdigit(static_cast<unsigned char>(c))) return -1;
    return std::atoi(tail.c_str());
}

std::string fits(const Json& info, const std::string& serverId) {
    if (!info.isObject() || info["app"].str() != APP_SERVER) return "this is not a BookManager";
    if (!info["headless"].boolean()) return "this is a BookManager with a window of its own";
    if (!serverId.empty() && cleanId(info["id"].str()) != cleanId(serverId))
        return "another server answers at this address now (" + info["name"].str("?") + ")";
    if (info["link"].integer(1) < 2 || buildOf(info["version"].str()) < SERVER_BUILD_MIN)
        return "bookmanagerd " + info["version"].str("?") + " is too old: build " + std::to_string(SERVER_BUILD_MIN) +
               " or later proves itself first";
    return "";
}

Answer httpCall(const std::string& host, int port, const std::string& method, const std::string& target,
                const std::vector<std::pair<std::string, std::string>>& headers, const std::string* body,
                double timeout) {
    std::string where = host + ":" + std::to_string(port);
    auto fail = [&](const std::string& why) { return AdminError(0, where + " was not reached: " + why); };
    addrinfo hints{};
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    addrinfo* res = nullptr;
    if (getaddrinfo(host.c_str(), std::to_string(port).c_str(), &hints, &res) != 0 || !res)
        throw fail("the name is not known");
    int fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) {
        freeaddrinfo(res);
        throw fail(std::strerror(errno));
    }
    struct Closer {
        int fd;
        ~Closer() { close(fd); }
    } closer{fd};
    // reached within TIMEOUT at most, whatever the answer may take
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
    int r = connect(fd, res->ai_addr, res->ai_addrlen);
    freeaddrinfo(res);
    if (r < 0 && errno != EINPROGRESS) throw fail(std::strerror(errno));
    if (r < 0) {
        pollfd p{fd, POLLOUT, 0};
        int ms = static_cast<int>(1000 * (timeout < TIMEOUT ? timeout : TIMEOUT));
        if (poll(&p, 1, ms) <= 0) throw fail("timed out");
        int err = 0;
        socklen_t len = sizeof err;
        getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len);
        if (err) throw fail(std::strerror(err));
    }
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK);
    timeval tv{};
    tv.tv_sec = static_cast<long>(timeout);
    tv.tv_usec = static_cast<long>((timeout - static_cast<double>(tv.tv_sec)) * 1e6);
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);

    std::string req = method + " " + target + " HTTP/1.1\r\nHost: " + where + "\r\nConnection: close\r\n";
    for (const auto& h : headers) req += h.first + ": " + h.second + "\r\n";
    if (body) req += "Content-Type: application/json\r\nContent-Length: " + std::to_string(body->size()) + "\r\n";
    req += "\r\n";
    if (body) req += *body;
    size_t sent = 0;
    while (sent < req.size()) {
        ssize_t n = ::send(fd, req.data() + sent, req.size() - sent, MSG_NOSIGNAL);
        if (n < 0) {
            if (errno == EINTR) continue;
            throw fail(errno == EAGAIN ? "timed out" : std::strerror(errno));
        }
        sent += static_cast<size_t>(n);
    }
    std::string in;
    char buf[16384];
    size_t headEnd = std::string::npos, want = std::string::npos;
    double end = monotonic() + timeout;
    for (;;) {
        ssize_t n = recv(fd, buf, sizeof buf, 0);
        if (n == 0) break;
        if (n < 0) {
            if (errno == EINTR) continue;
            throw fail(errno == EAGAIN || errno == EWOULDBLOCK ? "timed out" : std::strerror(errno));
        }
        in.append(buf, static_cast<size_t>(n));
        if (in.size() > ANSWER_MOST) throw AdminError(0, where + " answered more than " + std::to_string(ANSWER_MOST) +
                                                             " bytes");
        if (headEnd == std::string::npos) {
            headEnd = in.find("\r\n\r\n");
            if (headEnd != std::string::npos) {
                std::string head = lower(in.substr(0, headEnd));
                size_t cl = head.find("\ncontent-length:");
                if (cl != std::string::npos) want = headEnd + 4 + std::strtoul(head.c_str() + cl + 16, nullptr, 10);
            }
        }
        if (want != std::string::npos && in.size() >= want) break;
        if (monotonic() > end) throw fail("timed out");
    }
    Answer a;
    if (in.compare(0, 5, "HTTP/") != 0) throw fail("no HTTP answer");
    size_t sp = in.find(' ');
    a.status = sp == std::string::npos ? 0 : std::atoi(in.c_str() + sp + 1);
    if (headEnd == std::string::npos) return a;
    std::string head = lower(in.substr(0, headEnd));
    std::string text = in.substr(headEnd + 4);
    if (head.find("transfer-encoding: chunked") != std::string::npos) text = unchunk(text);
    bool ok = false;
    Json obj = Json::parse(text, &ok);
    if (ok && obj.isObject()) a.obj = obj;
    return a;
}

Json checked(const std::string& host, int port, const Answer& a) {
    std::string where = host + ":" + std::to_string(port);
    if (!a.obj.isObject()) throw AdminError(a.status, where + " answered " + std::to_string(a.status));
    if (a.status != 200 || (a.obj["ok"].isBool() && !a.obj["ok"].boolean())) {
        std::string why = a.obj["error"].str();
        throw AdminError(a.status, why.empty() ? where + " answered " + std::to_string(a.status) : why);
    }
    return a.obj;
}

std::string resolveIpv4(const std::string& host) {
    addrinfo hints{};
    hints.ai_family = AF_INET;
    addrinfo* res = nullptr;
    if (getaddrinfo(host.c_str(), nullptr, &hints, &res) != 0 || !res) return "";
    char buf[INET_ADDRSTRLEN] = "";
    inet_ntop(AF_INET, &reinterpret_cast<sockaddr_in*>(res->ai_addr)->sin_addr, buf, sizeof buf);
    freeaddrinfo(res);
    return buf;
}

std::pair<std::string, int> splitAddress(const std::string& textIn) {
    std::string text = trim(textIn);
    if (lower(text.substr(0, 7)) == "http://") text = text.substr(7);
    text = text.substr(0, text.find('/'));
    int port = 0;
    size_t c = text.rfind(':');
    if (c != std::string::npos) {
        port = std::atoi(text.c_str() + c + 1);
        text = text.substr(0, c);
        if (port <= 0 || port > 65535) port = 0;
    }
    return {trim(text), port};
}

std::map<std::string, Heard> listenForServers(double seconds, const std::string& wantId) {
    std::map<std::string, Heard> found;
    int fd = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return found;
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &one, sizeof one);
    sockaddr_in sa{};
    sa.sin_family = AF_INET;
    sa.sin_port = htons(LINK_DISCOVERY_PORT);
    sa.sin_addr.s_addr = htonl(INADDR_ANY);
    if (bind(fd, reinterpret_cast<sockaddr*>(&sa), sizeof sa) < 0) {
        close(fd);
        return found;
    }
    double end = monotonic() + seconds;
    std::string want = cleanId(wantId);
    for (;;) {
        double left = end - monotonic();
        if (left <= 0) break;
        pollfd p{fd, POLLIN, 0};
        if (poll(&p, 1, static_cast<int>(left * 1000) + 1) <= 0) break;
        char buf[4096];
        sockaddr_in from{};
        socklen_t len = sizeof from;
        ssize_t n = recvfrom(fd, buf, sizeof buf, 0, reinterpret_cast<sockaddr*>(&from), &len);
        if (n <= 0) continue;
        bool ok = false;
        Json o = Json::parse(std::string(buf, static_cast<size_t>(n)), &ok);
        if (!ok || !o.isObject() || o["app"].str() != APP_SERVER || o["bye"].boolean()) continue;
        std::string id = cleanId(o["id"].str());
        long long port = o["port"].integer(0);
        if (id.empty() || port <= 0 || port > 65535) continue;
        char addr[INET_ADDRSTRLEN] = "";
        inet_ntop(AF_INET, &from.sin_addr, addr, sizeof addr);
        std::string name = o["nick"].str();
        if (name.empty()) name = o["name"].str();
        found[id] = Heard{addr, static_cast<int>(port), name};
        if (!want.empty() && id == want) break;
    }
    close(fd);
    return found;
}

int findServerPort(const std::string& host, int port, const std::string& clientName, Json& info) {
    int first = port ? port : LINK_HTTP_PORT, last = port ? port : LINK_HTTP_PORT + LINK_HTTP_PORTS - 1;
    for (int p = first; p <= last; p++) {
        double began = monotonic();
        try {
            Answer a = httpCall(host, p, "GET", "/info", {clientHeader(clientName)}, nullptr);
            if (a.obj["app"].str() == APP_SERVER) {
                info = a.obj;
                return p;
            }
        } catch (const AdminError&) {
            // nobody at the address: the other ports would each wait as long
            if (monotonic() - began > TIMEOUT / 2) return 0;
        }
    }
    return 0;
}

// ---------------------------------------------------------------- PanelState

PanelState::PanelState(const std::string& path) : path_(path) {
    std::ifstream f(path);
    if (f) {
        std::stringstream ss;
        ss << f.rdbuf();
        bool ok = false;
        Json j = Json::parse(ss.str(), &ok);
        if (ok && j.isObject()) data_ = j;
    }
    if (cleanId(data_["clientId"].str()).empty()) {
        data_.set("clientId", newUuid());
        try {
            save();
        } catch (const std::exception&) {
            // kept in memory; written with the next change
        }
    }
}

std::string PanelState::clientId() const { return cleanId(data_["clientId"].str()); }

void PanelState::save() const {
    size_t slash = path_.rfind('/');
    if (slash != std::string::npos) {
        // the folders, as mkdir -p
        std::string dir = path_.substr(0, slash);
        for (size_t i = 1; i <= dir.size(); i++)
            if (i == dir.size() || dir[i] == '/') mkdir(dir.substr(0, i).c_str(), 0700);
    }
    std::string temp = path_ + ".new";
    int fd = open(temp.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
    if (fd < 0) throw std::runtime_error("cannot write " + temp + ": " + std::strerror(errno));
    std::string text = data_.dump(2) + "\n";
    bool good = write(fd, text.data(), text.size()) == static_cast<ssize_t>(text.size());
    fchmod(fd, 0600);
    good = (close(fd) == 0) && good;
    if (!good || rename(temp.c_str(), path_.c_str()) != 0)
        throw std::runtime_error("cannot write " + path_ + ": " + std::strerror(errno));
}

// --------------------------------------------------------------- LocalClient

LocalClient::LocalClient(const std::string& settingsPath, const std::string& clientName)
    : settings_(settingsPath), name_(clientName) {}

std::string LocalClient::where() const {
    std::lock_guard<std::mutex> g(lock_);
    return port_ ? "127.0.0.1:" + std::to_string(port_) : "this computer";
}

void LocalClient::read() {
    std::ifstream f(settings_);
    if (!f) throw AdminError(0, "the server's settings cannot be read (" + std::string(std::strerror(errno)) +
                                    ") - run the panel as the server's user");
    std::stringstream ss;
    ss << f.rdbuf();
    bool ok = false;
    Json root = Json::parse(ss.str(), &ok);
    if (!ok || !root.isObject()) throw AdminError(0, "the server's settings file is not JSON");
    id_ = cleanId(root["id"].str());
    token_ = trim(root["localToken"].str());
    int first = static_cast<int>(root["port"].integer(LINK_HTTP_PORT));
    if (first <= 0) first = LINK_HTTP_PORT;
    int listening = static_cast<int>(root["listening"].integer(0));
    ports_.clear();
    if (listening > 0) ports_.push_back(listening);
    for (int p = first; p < first + LINK_HTTP_PORTS && p < 65536; p++)
        if (p != listening) ports_.push_back(p);
    if (id_.empty() || token_.empty())
        throw AdminError(0, "the server has not run yet with these settings (no id or token in them)");
}

Json LocalClient::connect() {
    {
        std::lock_guard<std::mutex> g(lock_);
        port_ = 0;
    }
    read();
    std::string nonce = newNonce();
    for (int p : ports_) {
        Answer a;
        try {
            a = httpCall("127.0.0.1", p, "GET", "/info?control=" + nonce, {clientHeader(name_)}, nullptr, 1.5);
        } catch (const AdminError&) {
            continue;
        }
        const Json& info = a.obj;
        if (a.status != 200 || info["app"].str() != APP_SERVER || cleanId(info["id"].str()) != id_) continue;
        std::string why = fits(info, id_);
        if (!why.empty()) throw AdminError(0, why);
        std::string expected = controlProof(token_, id_, nonce, "127.0.0.1:" + std::to_string(p));
        if (!sameSecret(lower(info["control"].str()), expected))
            throw AdminError(0, "something on 127.0.0.1:" + std::to_string(p) +
                                    " answers with the server's id but does not prove it is the server - nothing "
                                    "was sent to it");
        std::lock_guard<std::mutex> g(lock_);
        port_ = p;
        return info;
    }
    throw AdminError(0, "the server is not running on this computer");
}

Json LocalClient::call(const std::string& method, const std::string& path, const Json* body, double timeout) {
    std::string text = body ? body->dump() : "";
    for (int attempt = 1; attempt <= 2; attempt++) {
        int port;
        {
            std::lock_guard<std::mutex> g(lock_);
            port = port_;
        }
        if (!port) {
            connect();
            std::lock_guard<std::mutex> g(lock_);
            port = port_;
        }
        Answer a;
        try {
            a = httpCall("127.0.0.1", port, method, path, {clientHeader(name_), {"X-Link-Token", token_}},
                         body ? &text : nullptr, timeout);
        } catch (const AdminError&) {
            std::lock_guard<std::mutex> g(lock_);
            port_ = 0;
            if (attempt == 2) throw;
            continue;
        }
        if (a.status == 401 && attempt == 1) {
            // the server started again: a new token, maybe a new port
            std::lock_guard<std::mutex> g(lock_);
            port_ = 0;
            continue;
        }
        return checked("127.0.0.1", port, a);
    }
    throw AdminError(0, "not reached");
}

// -------------------------------------------------------------- RemoteClient

RemoteClient::RemoteClient(PanelState state, const std::string& clientName)
    : state_(std::move(state)), name_(clientName) {}

std::string RemoteClient::where() const {
    std::lock_guard<std::mutex> g(lock_);
    if (!host_.empty()) return host_ + ":" + std::to_string(port_);
    std::string s = state_.text("server");
    return s.empty() ? "the network" : s;
}

Json RemoteClient::locate() {
    std::string wanted = state_.text("server");
    std::string sid = state_.text("serverId");
    if (!wanted.empty() && wanted != "auto") {
        auto hp = splitAddress(wanted);
        std::string ip = resolveIpv4(hp.first);
        if (ip.empty()) throw AdminError(0, hp.first + " is not found on the network");
        Json info;
        int port = findServerPort(ip, hp.second, name_, info);
        if (!port) throw AdminError(0, "no BookManager answers at " + wanted);
        std::lock_guard<std::mutex> g(lock_);
        host_ = ip;
        port_ = port;
        return info;
    }
    auto heard = listenForServers(sid.empty() ? 4.0 : 3.0, sid);
    if (!sid.empty()) {
        auto it = heard.find(cleanId(sid));
        if (it == heard.end()) throw AdminError(0, "the server is not heard on the network");
        std::lock_guard<std::mutex> g(lock_);
        host_ = it->second.address;
        port_ = it->second.port;
        return Json();
    }
    // not paired yet: the one bookmanagerd heard (a BookManager with a
    // window announces itself too)
    std::vector<std::pair<Heard, Json>> fit;
    for (const auto& h : heard) {
        try {
            Answer a = httpCall(h.second.address, h.second.port, "GET", "/info", {clientHeader(name_)}, nullptr);
            if (a.obj["headless"].boolean()) fit.emplace_back(h.second, a.obj);
        } catch (const AdminError&) {
        }
    }
    if (fit.size() == 1) {
        std::lock_guard<std::mutex> g(lock_);
        host_ = fit[0].first.address;
        port_ = fit[0].first.port;
        return fit[0].second;
    }
    if (fit.empty()) throw AdminError(0, "no bookmanagerd is heard on the network - name its address");
    std::string names;
    for (const auto& f : fit) names += (names.empty() ? "" : ", ") + f.first.name + " at " + f.first.address;
    throw AdminError(0, "more than one bookmanagerd is heard (" + names + ") - name its address");
}

Json RemoteClient::prove() {
    session_.clear();
    std::string token = state_.text("token"), sid = state_.text("serverId"), cid = state_.clientId();
    if (token.empty() || sid.empty()) throw notPaired("the panel is not paired with a server");
    bool located;
    {
        std::lock_guard<std::mutex> g(lock_);
        located = !host_.empty();
    }
    if (!located) locate();
    std::string host;
    int port;
    {
        std::lock_guard<std::mutex> g(lock_);
        host = host_;
        port = port_;
    }
    std::string nonce = newNonce();
    Answer a = httpCall(host, port, "GET", "/info?client=" + urlEncode(cid) + "&nonce=" + nonce,
                        {clientHeader(name_)}, nullptr);
    const Json& info = a.obj;
    std::string why = fits(info, sid);
    auto forget = [&]() {
        std::lock_guard<std::mutex> g(lock_);
        host_.clear();
    };
    if (!why.empty()) {
        forget();
        throw AdminError(0, why);
    }
    if (!info["paired"].boolean()) throw notPaired("the server holds no pairing with this panel (any more)");
    std::string expected = serverProof(token, sid, cid, nonce, host + ":" + std::to_string(port));
    std::string session = lower(info["session"].str());
    if (!sameSecret(lower(info["proof"].str()), expected) || !isNonce(session)) {
        forget();
        throw AdminError(0, "the server at " + host + ":" + std::to_string(port) +
                                " did not prove our pairing - nothing was sent to it");
    }
    session_ = session;
    return info;
}

Answer RemoteClient::send(const std::string& method, const std::string& target, const std::string* body,
                          double timeout) {
    std::string nonce = newNonce();
    std::string host;
    int port;
    {
        std::lock_guard<std::mutex> g(lock_);
        host = host_;
        port = port_;
    }
    return httpCall(host, port, method, target,
                    {clientHeader(name_),
                     {"X-Link-Id", state_.clientId()},
                     {"X-Link-Session", session_},
                     {"X-Link-Nonce", nonce},
                     {"X-Link-Proof", callProof(state_.text("token"), session_, nonce, method, target)}},
                    body, timeout);
}

Json RemoteClient::call(const std::string& method, const std::string& path, const Json* body, double timeout) {
    std::string text = body ? body->dump() : "";
    std::string target = path;
    // the body named in the address, which is what the proof signs
    if (body) target += std::string(path.find('?') == std::string::npos ? "?" : "&") + "body=" + sha256Hex(text);
    if (session_.empty()) prove();
    Answer a;
    try {
        a = send(method, target, body ? &text : nullptr, timeout);
    } catch (const AdminError&) {
        // the address may have changed (DHCP): found again next time
        std::lock_guard<std::mutex> g(lock_);
        host_.clear();
        session_.clear();
        throw;
    }
    if (a.status == 401 && a.obj["error"].str() == SESSION_GONE) {
        prove();
        a = send(method, target, body ? &text : nullptr, timeout);
    }
    if (a.status == 401) {
        session_.clear();
        std::string why = a.obj["error"].str();
        throw notPaired(why.empty() ? "not paired" : why);
    }
    std::string host;
    int port;
    {
        std::lock_guard<std::mutex> g(lock_);
        host = host_;
        port = port_;
    }
    return checked(host, port, a);
}

std::string RemoteClient::adopt(const std::string& adminToken, const std::string& address) {
    if (!address.empty()) state_.set("server", address);
    {
        std::lock_guard<std::mutex> g(lock_);
        host_.clear();
    }
    Json info = locate();
    std::string host;
    int port;
    {
        std::lock_guard<std::mutex> g(lock_);
        host = host_;
        port = port_;
    }
    if (info.isNull()) findServerPort(host, port, name_, info);
    std::string why = fits(info);
    if (!why.empty()) throw AdminError(0, why);
    std::string sid = cleanId(info["id"].str()), cid = state_.clientId(), nonce = newNonce();
    std::string made = adminPairingToken(adminToken, sid, cid);
    Answer a = httpCall(host, port, "POST",
                        "/admin/adopt?client=" + urlEncode(cid) + "&nonce=" + nonce +
                            "&proof=" + adminProof(adminToken, sid, cid, nonce),
                        {clientHeader(name_)}, nullptr);
    Json obj = checked(host, port, a);
    if (!sameSecret(lower(obj["proof"].str()), pairedProof(made, nonce)))
        throw AdminError(0, "the server did not prove the pairing - nothing was kept");
    state_.set("serverId", sid);
    state_.set("token", made);
    state_.save();
    session_.clear();
    std::string name = info["nick"].str();
    return name.empty() ? info["name"].str() : name;
}

}  // namespace lc
