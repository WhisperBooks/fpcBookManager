# The admin calls: how BookManagerAdmin talks to bookmanagerd

Beside the link (epubunum's `notes/Link-protocol.md`), which the server
speaks as any BookManager. Written from `server/uServer.pas`; where this
note and the code differ, the code is right and this note is to be fixed.
A change to `/admin/...` changes this note in the same delivery.

Plain HTTP on the home network, the link's port. Every answer is JSON;
errors are `{"ok":false,"error":"<text>"}` with 400, 401 (no pairing), 403
(a pairing that only reads), 404, 409, 500.

A request's body is JSON, 1 MB at most. A `multipart/...` body (a form
with files) is not read: the connection is closed without an answer
(delivery 29 - fphttpserver wrote each such file to the temp folder
before any call was looked at, and never deleted it).

## What differs from a BookManager with a window

- `GET /info` has two more fields: `"headless":true` and
  `"version":"0.0.N"`. `"ticket"` is true once an account at the link site
  has the server.
- `POST /pair` (the protocol's section 6a): the code is not shown by the
  server - it is in `/admin/status` (`pairing`), for the admin program to
  show. 403 when pairing by the code is turned off.
- `POST /pair/ticket?client=ID&ticket=T&nonce=N`: the server asks the link site's
  `check.php`. The answer has `"proof"` (epubunum's Link-protocol 12c - no
  token) and `"role"`: `"admin"` when the site says the ticket was given to
  an installation whose app is `BookManagerAdmin`, else `"reader"`. Without
  `nonce` (link 1) the answer has `"token"` - for a reader only since
  delivery 28: a `BookManagerAdmin` ticket without a nonce is 403 (it is
  spent at the site all the same). The pairing is kept under the
  install id the SITE names, not under `client`. A ticket that is not 64
  characters is 403 at once and is not counted; 429 after 5 tickets the
  site refused in a minute from one address, or 30 from all of them
  (delivery 24).
- `POST /pair/confirm` is 403 too while pairing by the code is turned off -
  and when `client` is an id that is paired to MANAGE the server, or one
  of the server's own two (`admin-token`, `command-line`): a reader's
  pairing never takes an admin's place (delivery 29). The code stays good.
- `/upload`, `/upload/check`: 507. `/taken`: `{"ok":false}` (nothing is
  offered). `/space`: the first book folder's free bytes, no audio folder,
  reserve 0.

## Roles

A token belongs to a pairing with a role:

| Role | Got by | May |
|---|---|---|
| `reader` | a reader's own code (the server asked it); the 6-digit code a reader asked the server for; a ticket of any other installation | `/books`, `/book`, `/slice`, `/space`, `/taken`, `/bye` |
| `admin` | a ticket of a `BookManagerAdmin` installation; the settings' admin token | those, and `/admin/...` |

## Proving the server, and the admin token (delivery 28)

The admin program speaks link 2 (epubunum's Link-protocol 12) and NEVER
sends a token:

1. `GET /info?client=<its id>&nonce=N`: the server's `"proof"` is checked
   against the address and port the program called (12a); nothing more
   goes to a server that does not prove the pairing. It also needs
   `"headless":true`, `"link":2` and a `"version"` of build 28 or later.
2. Every `/admin/...` call is signed with the `"session"` that came with
   the proof (12b: `X-Link-Id`, `X-Link-Session`, `X-Link-Nonce`,
   `X-Link-Proof`). "session gone": /info again, and the call once more.
   **A signed call that has a body names it in its address** (delivery
   29): `body=<SHA-256 of the body's bytes, 64 lower-case hex digits>`,
   as one more value of the query (`POST /admin/config?body=...`). The
   proof signs the address, not the body; with the body named there it
   cannot be changed on the way. 400 when a signed call's body is not the
   one named, or is not named (an admin program before build 29) - and
   when a body is named and none came (delivery 65). A call with
   `X-Link-Token` (the command line, on the server's own computer) names
   none.
   **A signed call's address is pinned, and what is secret in it or in
   its answer is sealed** (delivery 65) - the section below. 400 when a
   signed `/admin/` call is not pinned (an admin program or a panel before
   build 65).
3. A pairing comes from a ticket with a nonce (above) or from the admin
   token, proved:

| Call | Answer |
|---|---|
| `POST /admin/adopt?client=ID&nonce=N&proof=P` | needs no pairing. P = HMAC(admin token, `"bookmanagerd admin <server id> <client id> <nonce>"`). Good: the caller is paired as `admin` under ID (`how` `"admin token"`) with the token K = the first 32 hex digits of HMAC(admin token, `"bookmanagerd admin token <server id> <client id>"`), made at both ends and never sent; the answer is `{"ok":true,"proof":HMAC(K,"link2 paired <nonce>"),"role":"admin"}`. 403 when P is not good or there is no admin token. The pairing stays when the admin token is made again or taken away (`/admin/unpair` ends it). **A proof is taken once** (delivery 65): the server keeps N with its settings (`"adopted"`) for as long as the admin token and the server's id stay, and answers 403 to a proof with an N it has - the same call sent again by whoever heard it paired the program anew after its pairing was ended. One admin token makes 256 pairings; then 403 until a new one is made |

The ids and the nonce are lower case; HMAC is the link's (HMAC-SHA256 as
64 lower-case hex digits, the key the bytes of the token's text).

## The pinned address and sealed values (delivery 65)

For every `/admin/` call that is SIGNED with a session. A call with
`X-Link-Token` (the command line and a panel on the server's own
computer, 127.0.0.1) pins nothing and seals nothing: the names below
without `Sealed`, as before 65.

**Pinned.** The link's proof signs a call's address un-escaped (12b), so
one proof fits the same address escaped another way - `path=%2Fetc%26zz%3D1`
and `path=%2Fetc&zz=1` - which the server reads as other values. The
address therefore ends with `raw=<SHA-256 of the address as sent, up to
the "?" or "&" before raw=; 64 lower-case hex digits>`:

    GET /admin/browse?path=%2Fetc&raw=81ec2f8878ab12db742b3a8e68d0a46a45c144830160affcafeb63f20bf18256

`raw=` is the LAST value, after `body=` when there is one; the server looks
at it in the bytes that came, never decoded. 400 when it is not there or
is not the digest.

**Sealed.** The link signs; it hides nothing. What is secret goes as
`<name>Sealed` in place of `<name>`:

    key   = the bytes of HMAC(token, "bookmanagerd seal key <session> <nonce> <what> <block>")
            (32 bytes; <block> counts the text's 32-byte blocks from 0)
    hex   = the text's bytes XOR key, as lower-case hex
    value = hex + "." + the first 32 hex digits of
            HMAC(token, "bookmanagerd seal tag <session> <nonce> <what> " + hex)

`token` is the pairing's, `session` and `nonce` the call's own (`X-Link-Session`,
`X-Link-Nonce` - a nonce is taken once, so no key is made twice), all
lower case. `<what>` says which value it is: `ask.<name>` for a value of
the call's address, `answer.<name>` for a value of its answer
(`answer.pairing.code` for `code` inside `pairing`). A value whose tag is
not right is not opened.

| Where | Sealed value | `<what>` |
|---|---|---|
| `POST /admin/site/activate` | `keySealed` (the one-time key) | `ask.key` |
| `POST /admin/reader/confirm` | `codeSealed` (the code the reader shows) | `ask.code` |
| the state's `pairing` | `codeSealed` (the code a reader asked for) | `answer.pairing.code` |
| `POST /admin/site/code`'s answer | `codeSealed`, `urlSealed` | `answer.code`, `answer.url` |
| `POST /admin/token?new=1`'s answer | `tokenSealed` | `answer.token` |

400 when a signed call sends `key=` or `code=` in the clear. Test vector
(`linktest` prints it; `LinkSelfTest` checks it): token
`0123456789abcdef0123456789abcdef`, session
`00112233445566778899aabbccddeeff`, nonce
`ffeeddccbbaa99887766554433221100`, what `ask.key`, text `ABCD-EFGH-JKMN`:

    f249d28439ad1740e7b45917f313.7949835746578fc094cf101a6af2d638

The admin program's client (`admin/uAdminClient.pas`) does all of it: `Call`
pins, `CallSealed` seals a value, and the sealed values of an answer are
opened and put there under their plain names before the caller sees it.

## Calls (all need an admin's pairing)

Signed with a session as above, or `X-Link-Token` (link 1: the admin
program before 28, the command line on the server's own computer). The
header only (delivery 24): `token=` in the address, which the link takes
for a player's `/slice`, is not looked at for `/admin/...`.

| Call | Answer |
|---|---|
| `GET /admin/status` | the state, below |
| `POST /admin/config` | body: a JSON object with any of `name` (text), `folders` (array of the server's paths), `nick` (text; empty takes it away), `port` (the first port tried, from the next start), `codePairing` (true / false), `direct` (array of IPv4 addresses announced to); what is not named stays. A CHANGE of `codePairing` also ends the code offered and the wait that wrong codes made (off and on again is the owner's way out of that wait). Answer: the state |
| `POST /admin/rescan` | the folders are looked through again at once. Answer: the state |
| `GET /admin/browse?path=P` | the server's folder P: `{"ok":true,"path","parent","books":<books in it: .epub, .m4b, .m4a; its .mp3 files together one>,"dirs":[{"name","path"}]}`. P empty: where choosing starts (`/` and the home folder; on Windows the drives), `path` and `parent` empty. `parent` empty = back to the start. Hidden names (a leading dot) are left out. 404: no such folder |
| `POST /admin/unpair?id=ID` | ends that pairing. Answer: the state; 404 no such pairing |
| `POST /admin/pair/refuse` | the code offered is refused: the reader's confirm gets 403. Answer: the state |
| `POST /admin/reader/pair?id=ID` | asks the reader ID (one of the state's `readers`) to pair: the server POSTs `/pair?client=<its name>&id=<its id>` to the reader, which shows its code. Answer: the state; 404 the reader is not heard now; 403 with the reader's own words, or when ID is paired to manage the server (delivery 29 - an id is anybody's to announce); 502 it was not reached, or answered more than 64 kB. The server waits up to 5 s for the reader to be reached and 5 s for its answer: the caller should wait longer than its usual time (the admin program: 12 s) |
| `POST /admin/reader/confirm?id=ID&code=NNNNNN` (signed: `codeSealed=` in place of `code=`, delivery 65) | sends the reader the code it shows (`/pair/confirm`), keeps the token the reader answers under the reader's id, role `reader`. Answer: the state; 403 with the reader's words (wrong code, refused, ask again - one line of them, 80 characters at most: delivery 65), or when the reader was not asked first (`/admin/reader/pair`, at most 5 minutes before) or is heard at another address or port than it was asked at - the code goes only where it was asked for; 404; 502 also when the reader's token is shorter than 16 characters |
| `POST /admin/site/activate?key=K` (`&label=L`, `&newid=1`; signed: `keySealed=` in place of `key=`, delivery 65) | the one-time key of the site's "Make a key": the server registers itself if it has not (as L, when given), and joins the account. Answer: the state; 403 with the site's words; **409** when the site knows the server's id already and the server no longer has the key the site gave for it - only a new id helps, and with it EVERY pairing is dropped: nothing is changed, and the call is made again with `newid=1` when the owner says so (delivery 29 - it was done unasked). The server asks the link site, up to three calls of 15 s + 15 s each: the caller waits (the admin program: 60 s) |
| `POST /admin/site/code` (`&label=L`) | a code for the OWNER TO TYPE ON THE SITE, signed in - the way in for a server with a screen (bookpanel, delivery 59), as the admin program's "Join my account". The server registers itself first if it has not (as L, else its label). Answer: `{"ok":true,"code":"ABCD-EFGH","url":<the site with the code in it, for a QR code>,"site":"link.epubunum.com","expiresIn":<s>,"interval":<s>}` - to a signed call `codeSealed` and `urlSealed` in place of `code` and `url` (delivery 65: whoever types the code on the site first has the server in their account). The code is never logged. A new code ends the one before. 409 an account has the server already (kept so) - or as activate's 409; 429 too many codes asked for (the site's: a few an hour); 502 the site not reached or not trusted; 403 its other refusals. Wait as for activate |
| `POST /admin/site/check` | whether an account has the server now: the site asked once (status.php), the answer kept, a change logged ("joined the account (by its code)"). Ask every `interval` s while the code is shown. Answer: the state (`site.claimed`); 502 the site not reached - nothing changed |
| `POST /admin/site/leave` | the server leaves its account (release.php); it stays known to the site and may join another (a code, or a key). Pairings already made stay; tickets are refused until it is in an account again. Answer: the state; 502 not reached |
| `POST /admin/token?new=1` (or `new=0`) | the admin token made again - `{"ok":true,"token":"..."}`, the only answer it is ever in (`tokenSealed` to a signed call, delivery 65) - or taken away (`{"ok":true}`). 400 when `new` is neither (delivery 29 - without it the token was taken away) |
| `GET /admin/log?from=N` | `{"ok":true,"lines":[...],"next":M}`: the log from line N (the last 1000 are kept); ask from M next time |

### The state

    {"ok":true,"app":"BookManager","name":"...","nick":"<'' = none>","id":"...","version":"0.0.1",
     "os":"...","address":"192.168.1.20","port":47821,"uptime":<s>,
     "settings":"<the settings file>","codePairing":true,
     "site":{"registered":true,"claimed":true,"tickets":true},
     "folders":[{"path":"...","exists":true,"free":<bytes, -1 not known>}],
     "direct":["..."],"books":<count>,"audiobooks":<how many of those>,"bytes":<their size>,
     "paired":[{"id":"...","name":"...","role":"reader","since":"<UTC>",
                "how":"code"|"ticket","from":"<address of its last call>",
                "idle":<s since its last call, -1 none since the start>}],
     "readers":[{"id":"...","name":"...","host":"<address>","port":<its HTTP port>,
                 "paired":true}],
     "hearing":<UDP 47820 is listened on>,
     "pairing":null | {"client":"<id>","name":"...","code":"NNNNNN","seconds":<left>}}

To a signed call `pairing` has `codeSealed` in place of `code` (delivery
65). `uptime`, `seconds`, the wait after wrong codes and how long a reader
is heard go by the system's steady clock since delivery 65 (not the wall's,
which summer time and a clock set after the start move).

`books` counts the books of the folders and their sub folders: each
`.epub`, and since delivery 81 each `.m4b` and `.m4a`, and the `.mp3` files
of one folder as ONE (`/books` lists every file: the reader puts them
together). `audiobooks` is how many of `books` are not `.epub`; a server
before 81 does not say it, and serves none. `bytes` is the size of all the
files. A name that begins with a dot is left out, a file's or a folder's (delivery
29 - a Mac's `._Title.epub`, `.Trash-1000`), and is not served either.

`readers` are the readers whose link panel is open now (app `EpubReader`,
announced on UDP 47820, heard in the last 10 s): those that show a code.
An id is shown at the address it was first heard from: the same id from
another address is not taken while the first is still heard (64 readers
at most). `books` and `bytes` are the last look's; a look older than a
minute is made again behind the answer, for a later one.
`how` of a pairing made so is `"its code"`.

No token is ever in an answer except the one a pairing call of link 1
gives its caller, and `/admin/token?new=1`'s - sealed, when the call was
signed.

## The command line (delivery 28)

`bookmanagerd` run again on the server's computer sends its own token
(the settings' `localToken`, taken from 127.0.0.1 only) to the server it
finds there - at the port the settings say it last listened on
(`"listening"`, delivery 29), then at their first port and the nine above
it - only after `GET /info?control=N` (N: a nonce) answered
`"control"`: HMAC(local token, `"bookmanagerd control <server id> <N>
<address:port the call came in on>"`). The server answers it to
127.0.0.1 only. Anything else answering with the server's id gets
nothing, and the command line says so. The pairing code is only in the state, and the state is only for
an admin.
