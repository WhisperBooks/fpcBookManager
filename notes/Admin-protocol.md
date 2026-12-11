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
   one named, or is not named (an admin program before build 29). A call
   with `X-Link-Token` (the command line, on the server's own computer)
   names none.
3. A pairing comes from a ticket with a nonce (above) or from the admin
   token, proved:

| Call | Answer |
|---|---|
| `POST /admin/adopt?client=ID&nonce=N&proof=P` | needs no pairing. P = HMAC(admin token, `"bookmanagerd admin <server id> <client id> <nonce>"`). Good: the caller is paired as `admin` under ID (`how` `"admin token"`) with the token K = the first 32 hex digits of HMAC(admin token, `"bookmanagerd admin token <server id> <client id>"`), made at both ends and never sent; the answer is `{"ok":true,"proof":HMAC(K,"link2 paired <nonce>"),"role":"admin"}`. 403 when P is not good or there is no admin token. The pairing stays when the admin token is made again or taken away (`/admin/unpair` ends it) |

The ids and the nonce are lower case; HMAC is the link's (HMAC-SHA256 as
64 lower-case hex digits, the key the bytes of the token's text).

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
| `GET /admin/browse?path=P` | the server's folder P: `{"ok":true,"path","parent","books":<.epub files in it>,"dirs":[{"name","path"}]}`. P empty: where choosing starts (`/` and the home folder; on Windows the drives), `path` and `parent` empty. `parent` empty = back to the start. Hidden names (a leading dot) are left out. 404: no such folder |
| `POST /admin/unpair?id=ID` | ends that pairing. Answer: the state; 404 no such pairing |
| `POST /admin/pair/refuse` | the code offered is refused: the reader's confirm gets 403. Answer: the state |
| `POST /admin/reader/pair?id=ID` | asks the reader ID (one of the state's `readers`) to pair: the server POSTs `/pair?client=<its name>&id=<its id>` to the reader, which shows its code. Answer: the state; 404 the reader is not heard now; 403 with the reader's own words, or when ID is paired to manage the server (delivery 29 - an id is anybody's to announce); 502 it was not reached, or answered more than 64 kB. The server waits up to 5 s for the reader to be reached and 5 s for its answer: the caller should wait longer than its usual time (the admin program: 12 s) |
| `POST /admin/reader/confirm?id=ID&code=NNNNNN` | sends the reader the code it shows (`/pair/confirm`), keeps the token the reader answers under the reader's id, role `reader`. Answer: the state; 403 with the reader's words (wrong code, refused, ask again), or when the reader was not asked first (`/admin/reader/pair`, at most 5 minutes before) or is heard at another address or port than it was asked at - the code goes only where it was asked for; 404; 502 also when the reader's token is shorter than 16 characters |
| `POST /admin/site/activate?key=K` (`&label=L`, `&newid=1`) | the one-time key of the site's "Make a key": the server registers itself if it has not (as L, when given), and joins the account. Answer: the state; 403 with the site's words; **409** when the site knows the server's id already and the server no longer has the key the site gave for it - only a new id helps, and with it EVERY pairing is dropped: nothing is changed, and the call is made again with `newid=1` when the owner says so (delivery 29 - it was done unasked). The server asks the link site, up to three calls of 15 s + 15 s each: the caller waits (the admin program: 60 s) |
| `POST /admin/site/code` (`&label=L`) | a code for the OWNER TO TYPE ON THE SITE, signed in - the way in for a server with a screen (bookpanel, delivery 59), as the admin program's "Join my account". The server registers itself first if it has not (as L, else its label). Answer: `{"ok":true,"code":"ABCD-EFGH","url":<the site with the code in it, for a QR code>,"site":"link.epubunum.com","expiresIn":<s>,"interval":<s>}`. The code is never logged. A new code ends the one before. 409 an account has the server already (kept so) - or as activate's 409; 429 too many codes asked for (the site's: a few an hour); 502 the site not reached or not trusted; 403 its other refusals. Wait as for activate |
| `POST /admin/site/check` | whether an account has the server now: the site asked once (status.php), the answer kept, a change logged ("joined the account (by its code)"). Ask every `interval` s while the code is shown. Answer: the state (`site.claimed`); 502 the site not reached - nothing changed |
| `POST /admin/site/leave` | the server leaves its account (release.php); it stays known to the site and may join another (a code, or a key). Pairings already made stay; tickets are refused until it is in an account again. Answer: the state; 502 not reached |
| `POST /admin/token?new=1` (or `new=0`) | the admin token made again - `{"ok":true,"token":"..."}`, the only answer it is ever in - or taken away (`{"ok":true}`). 400 when `new` is neither (delivery 29 - without it the token was taken away) |
| `GET /admin/log?from=N` | `{"ok":true,"lines":[...],"next":M}`: the log from line N (the last 1000 are kept); ask from M next time |

### The state

    {"ok":true,"app":"BookManager","name":"...","nick":"<'' = none>","id":"...","version":"0.0.1",
     "os":"...","address":"192.168.1.20","port":47821,"uptime":<s>,
     "settings":"<the settings file>","codePairing":true,
     "site":{"registered":true,"claimed":true,"tickets":true},
     "folders":[{"path":"...","exists":true,"free":<bytes, -1 not known>}],
     "direct":["..."],"books":<count>,"bytes":<their size>,
     "paired":[{"id":"...","name":"...","role":"reader","since":"<UTC>",
                "how":"code"|"ticket","from":"<address of its last call>",
                "idle":<s since its last call, -1 none since the start>}],
     "readers":[{"id":"...","name":"...","host":"<address>","port":<its HTTP port>,
                 "paired":true}],
     "hearing":<UDP 47820 is listened on>,
     "pairing":null | {"client":"<id>","name":"...","code":"NNNNNN","seconds":<left>}}

`books` counts the `.epub` files of the folders and their sub folders; a
name that begins with a dot is left out, a file's or a folder's (delivery
29 - a Mac's `._Title.epub`, `.Trash-1000`), and is not served either.

`readers` are the readers whose link panel is open now (app `EpubReader`,
announced on UDP 47820, heard in the last 10 s): those that show a code.
An id is shown at the address it was first heard from: the same id from
another address is not taken while the first is still heard (64 readers
at most). `books` and `bytes` are the last look's; a look older than a
minute is made again behind the answer, for a later one.
`how` of a pairing made so is `"its code"`.

No token is ever in an answer except the one a pairing call of link 1
gives its caller, and `/admin/token?new=1`'s.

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
