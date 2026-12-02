# The admin calls: how BookManagerAdmin talks to bookmanagerd

Beside the link (epubunum's `notes/Link-protocol.md`), which the server
speaks as any BookManager. Written from `server/uServer.pas`; where this
note and the code differ, the code is right and this note is to be fixed.
A change to `/admin/...` changes this note in the same delivery.

Plain HTTP on the home network, the link's port. Every answer is JSON;
errors are `{"ok":false,"error":"<text>"}` with 400, 401 (no pairing), 403
(a pairing that only reads), 404, 500.

## What differs from a BookManager with a window

- `GET /info` has two more fields: `"headless":true` and
  `"version":"0.0.N"`. `"ticket"` is true once an account at the link site
  has the server.
- `POST /pair` (the protocol's section 6a): the code is not shown by the
  server - it is in `/admin/status` (`pairing`), for the admin program to
  show. 403 when pairing by the code is turned off.
- `POST /pair/ticket?client=ID&ticket=T`: the server asks the link site's
  `check.php`. The answer has `"token"` and `"role"`: `"admin"` when the
  site says the ticket was given to an installation whose app is
  `BookManagerAdmin`, else `"reader"`. The pairing is kept under the
  install id the SITE names, not under `client`.
- `/upload`, `/upload/check`: 507. `/taken`: `{"ok":false}` (nothing is
  offered). `/space`: the first book folder's free bytes, no audio folder,
  reserve 0.

## Roles

A token belongs to a pairing with a role:

| Role | Got by | May |
|---|---|---|
| `reader` | a reader's own code (the server asked it); the 6-digit code a reader asked the server for; a ticket of any other installation | `/books`, `/book`, `/slice`, `/space`, `/taken`, `/bye` |
| `admin` | a ticket of a `BookManagerAdmin` installation; the settings' admin token | those, and `/admin/...` |

## Calls (all need an admin's token: `X-Link-Token`)

| Call | Answer |
|---|---|
| `GET /admin/status` | the state, below |
| `POST /admin/config` | body: a JSON object with any of `name` (text), `folders` (array of the server's paths), `codePairing` (true / false), `direct` (array of IPv4 addresses announced to); what is not named stays. Answer: the state |
| `POST /admin/rescan` | the folders are looked through again at once. Answer: the state |
| `GET /admin/browse?path=P` | the server's folder P: `{"ok":true,"path","parent","books":<.epub files in it>,"dirs":[{"name","path"}]}`. P empty: where choosing starts (`/` and the home folder; on Windows the drives), `path` and `parent` empty. `parent` empty = back to the start. Hidden names (a leading dot) are left out. 404: no such folder |
| `POST /admin/unpair?id=ID` | ends that pairing. Answer: the state; 404 no such pairing |
| `POST /admin/pair/refuse` | the code offered is refused: the reader's confirm gets 403. Answer: the state |
| `POST /admin/reader/pair?id=ID` | asks the reader ID (one of the state's `readers`) to pair: the server POSTs `/pair?client=<its name>&id=<its id>` to the reader, which shows its code. Answer: the state; 404 the reader is not heard now; 403 with the reader's own words; 502 it was not reached |
| `POST /admin/reader/confirm?id=ID&code=NNNNNN` | sends the reader the code it shows (`/pair/confirm`), keeps the token the reader answers under the reader's id, role `reader`. Answer: the state; 403 with the reader's words (wrong code, refused, ask again); 404; 502 |
| `POST /admin/site/activate?key=K` | the one-time key of the site's "Make a key": the server registers itself if it has not, and joins the account. Answer: the state; 403 with the site's words |
| `GET /admin/log?from=N` | `{"ok":true,"lines":[...],"next":M}`: the log from line N (the last 1000 are kept); ask from M next time |

### The state

    {"ok":true,"app":"BookManager","name":"...","id":"...","version":"0.0.1",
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

`readers` are the readers whose link panel is open now (app `EpubReader`,
announced on UDP 47820, heard in the last 10 s): those that show a code.
`how` of a pairing made so is `"its code"`.

No token is ever in an answer except the one a pairing call gives its
caller. The pairing code is only in the state, and the state is only for
an admin.
