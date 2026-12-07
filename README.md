# fpcBookManager - BookManager, headless

A BookManager without a window, for a machine nobody sits at - a Raspberry
Pi, a home server, a PC in a cupboard - and a small Lazarus program to
manage it from another computer.

| Folder | What it is |
|---|---|
| `server/` | `bookmanagerd` - the server. A console program, Free Pascal only. |
| `admin/` | `BookManagerAdmin` - its window, on another computer. Lazarus (LCL). |
| `common/` | what both use: the link's constants, the link site, sockets. |
| `notes/` | `Admin-protocol.md` - the calls the admin program makes. |

The server speaks **the link** of [epubunum](https://github.com/WhisperBooks/Epubunum)
(`notes/Link-protocol.md` there): to a reader it is a BookManager. It is
announced every 2 s, answers `/info`, pairs, lists its books (`/books`) and
serves them whole, by blocks (`/book`) and their audio by ranges
(`/slice`). Serving books is all it does so far.

**Both programs build and run on Windows (Free Pascal 3.2.2, Lazarus,
Win64), and the whole way in through the link site has been walked once
there** (2026-12-02: the admin token, Activate from the admin program, Join
my account, Pair through my account). **No reader has read a book from it
yet.** See "Not yet known".

## How it authenticates

A server has no screen to show a 6-digit code on, so it uses the link site,
https://link.epubunum.com:

1. **The server joins your account.** On the site, sign in and press
   **Make a key**; then, on the server, once:

       bookmanagerd --activate ABCD-EFGH-JKMN

2. **The admin program joins the same account.** Server tab, **Join my
   account...**: it shows a code, **Open in browser** opens the site's page
   with the code filled in.
3. **Pair through my account.** The admin program asks the site for a
   ticket for that server and hands it over (`/pair/ticket`); the server
   asks the site whether the ticket is good and who it was given to. An
   installation called `BookManagerAdmin` gets the right to manage the
   server; any other installation of the account gets a reader's pairing.
   From then on neither needs the site.

Two more ways in, for what the site does not cover yet:

- **The admin token.** `bookmanagerd --admin-token` makes a token and
  shows it once; typed into the admin program it gives the right to manage
  the server. For a server that is not in an account yet (the admin
  program can then send the activation key for it), or with no internet.
  The admin program never sends it (build 28): it proves it holds it, and
  the server pairs the program as admin with a token both ends make from
  it (`/admin/adopt`, notes/Admin-protocol.md).
- **The 6-digit code, shown by the admin program.** A reader that asks the
  server to pair (the protocol's section 6a - the Vega reader, the Apple
  TV) gets a code as from any BookManager; the server never prints or logs
  it - the admin program shows it on its Devices tab, and it is typed on
  the reader. A pairing made this way reads books and nothing else. It can
  be turned off there.

**Link 2** (delivery 26 - epubunum's notes/Link-protocol.md 12): the
server proves a pairing before a reader of link 2 sends it anything (its
`/info` answers a caller that gives its id and a nonce with a proof bound
to the address the call came in on, and a session); such a reader then
signs each call with the session and never sends its token; a pairing by
ticket with a nonce is answered with a proof, the token made at both ends
from a secret the link site gives them. The token of link 1 is still
taken (the Apple TV and Vega readers - by a ticket too, for a reader's
pairing only). Since build 28 the admin program speaks link 2 as well:
it has the server prove its pairing before it sends anything, signs its
calls, pairs by a ticket with a nonce and never sends a token - a device
that announces the server's id gets nothing from it. Admin program and
server go together: the admin program 28 sends nothing to a server
before 28. The hashes are
this program's own (common/uSha256.pas): checked at every start against
their test vectors - if that fails the log says "LINK 2 IS OFF" and only
link 1 is spoken. `server/linktest.lpr` runs the same check on its own:

    fpc -Fu../common linktest.lpr && ./linktest          (Linux, in server/)
    fpc '-Fu..\common' linktest.lpr ; .\linktest.exe     (Windows PowerShell)

**Most readers show a code themselves** (the Apple TV, iPhone, iPad,
Android phones and TVs, the desktop reader): open the reader's link panel
("Get books from BookManager"; an Apple device finds the server by Bonjour,
which the server does on Windows - on Linux see `--avahi` below), and the
reader appears on the admin program's Devices tab. **Ask it to pair**, type the
code it shows, **Pair**. The server sends its id with its name
(`notes/Link-id-proposal.md`), for readers that will keep the pairing under
the id.

## Building

Free Pascal 3.2 or later; Lazarus for the admin program. No package beyond
those that come with them.

Open `server\bookmanagerd.lpi` or `admin\BookManagerAdmin.lpi` in Lazarus
and Run > Build; the path to `common` is in each project. From a command
line:

    cd server
    fpc '-Fu..\common' bookmanagerd.lpr

    cd admin
    lazbuild BookManagerAdmin.lpi

The quotes are for PowerShell, which splits an argument that begins with a
dash at its first dot. With fpcupdeluxe, lazbuild is in its `lazarus`
folder and wants its configuration named:
`<fpcupdeluxe>\lazarus\lazbuild.exe --pcp=<fpcupdeluxe>\config_lazarus BookManagerAdmin.lpi`.

**HTTPS** is for the calls to the link site only (activation, tickets) -
books are served without it. The site's certificate is checked (delivery
24): what the site says makes a pairing that manages the server, so its
answer is taken only when the certificate is good and the site's own.

- Windows: WinHTTP, the system's own - nothing to put beside the
  programs (the OpenSSL DLLs of the builds before 24 are no longer used).
- Linux / Raspberry Pi OS: the system's OpenSSL, 3 (`libssl.so.3`)
  included. Free Pascal 3.2.2 does not look for that name by itself; the
  programs add it. Seen working on a Pi 5 with Debian 13 and OpenSSL 3.5
  (before the certificate was checked). The check wants OpenSSL 1.0.2 or
  later and the system's certificate authorities (the package
  `ca-certificates`).

## Running the server

    bookmanagerd                              what it takes (nothing else)
    bookmanagerd --add-folder D:\Books        serve this folder (and its sub folders)
    bookmanagerd --activate ABCD-EFGH-JKMN    join your account (key from the site)
    bookmanagerd --server                     serve until stopped (Ctrl+C, SIGTERM)

    bookmanagerd --nick "Bedroom server"      the name readers show it by
    bookmanagerd --status                     whether it runs here, and how it is

`bookmanagerd` alone lists the rest (`--no-nick`, `--code-pairing on|off`,
`--admin-token`, `--port`, `--name`, `--label`, `--show`, `--config FILE`,
`--avahi`). An option that changes the settings does it, says so and
ends - and **when the server runs on the same computer, the running server
is told and takes the change at once** (delivery 23): the command line
sends it what the admin program would, with a token of its own kept in the
settings file (made at the server's start; the server takes it from this
computer only). Run it as the server's user - the settings are that
user's. With no server running, the file is changed for its next start.
`--port` is always for the next start.

`--nick` is the name to change: readers show it, nothing depends on it.
`--name` changes the server's own name, by which readers other than
epubunum's Delphi reader keep their pairing.

### Started with the computer (Linux)

    sudo bookmanagerd --install-service       as you (sudo's user), or --user NAME
    sudo bookmanagerd --uninstall-service

`--install-service` writes `/etc/systemd/system/bookmanagerd.service`
(this program, where it is, with `--server`, as that user, restarted when
it fails), enables it for the boot and starts it. Then:
`systemctl status bookmanagerd`, `journalctl -u bookmanagerd -f` (its
log), `sudo systemctl restart bookmanagerd` after building it again.
Its settings are that user's own - the same file `bookmanagerd --nick
...` run as that user changes, while it runs. Windows and macOS: not yet
(start `bookmanagerd --server` from the system's own start-up).

The settings are one JSON file, `bookmanagerd.json`, in the user's
configuration folder (`%LOCALAPPDATA%\bookmanagerd\`,
`~/.config/bookmanagerd/`). It holds the link site's key and the tokens:
on Linux it is readable by its owner only. Each change is written beside
the file and takes its place by one rename - a power cut leaves the old
settings or the new, never none (delivery 24).

Windows asks about the firewall the first time: allow private networks.
The ports are the link's: UDP 47820 (announcements), TCP 47821 or the next
free up to 47830.

**Raspberry Pi:** `--install-service` above; `server/bookmanagerd.service`
is the same unit for a user of its own, with the steps in its head. For
iPhone, iPad and Apple TV readers, which find
BookManager by Bonjour, `bookmanagerd --avahi` prints an Avahi service
file:

    bookmanagerd --avahi | sudo tee /etc/avahi/services/epubunum.service

## The admin program

- **Server**: **Find** listens three seconds for announcements; or type
  the address (the server's log shows it). Then the right to manage it
  (above), your account, and **Shown to readers as** - a nickname
  ("Bedroom server") readers show the server by, set at once; its own
  name, and every pairing, stay as they are (delivery 21). Its own name
  or nothing takes the nickname away.
- **Library**: the folders served, chosen by walking the *server's*
  folders; how many books it found.
- **Devices**: who is paired, when each last called, **End its pairing**;
  a reader waiting for its code.
- **Log**: the server's log.

Its own settings (its id, its key at the site, the tokens servers gave it)
are in `BookManagerAdmin.ini` in the user's configuration folder.

## Not built yet

- Bonjour from the server itself on Linux and macOS (Windows has it; on
  Linux the Avahi file above).
- Sending books to a device (offers, uploads), fetching from EpubBuilder,
  covers, an index sent ahead - everything of BookManager that is not
  serving.
- A Windows service; an installer.
- Subnet broadcasts beyond the one network the machine's main address is
  on (a /24 is assumed); announcements to named hosts (addresses only).

## Not yet known

- Whether either builds for Linux (the unix branches have not met a
  compiler).
- `fphttpserver` under a player's range requests (many short connections,
  hung up half way), and with a 500 MB book sent whole.
- A request's body is limited to 1 MB and a request that sends nothing
  for 30 s is dropped (build 28); fphttpserver still takes any number of
  connections, a thread each, and header lines of any length.
- A reader: pairing (either way round), the list of books, a book
  streamed. Nothing but the admin program has called it. The pairing of a
  reader that shows a code (`server/uReaders.pas`) was written from the
  protocol note and the Delphi client, and has met no reader.
- Two BookManagers on one computer: an Apple device announces itself
  straight to the address, and Windows hands such a packet to one listener
  on UDP 47820 only.

## Privacy

As the Delphi programs: the link site is told an install id, the program's
name (`BookManager`, `BookManagerAdmin`), the system's description, and a
label only if you give one (`--label`). Never the computer's name, a path
or a book.
