# fpcBookManager - BookManager, headless

A BookManager without a window, for a machine nobody sits at - a Raspberry
Pi, a home server, a PC in a cupboard - and a small Lazarus program to
manage it from another computer.

| Folder | What it is |
|---|---|
| `server/` | `bookmanagerd` - the server. A console program, Free Pascal only. |
| `admin/` | `BookManagerAdmin` - its window, on another computer. Lazarus (LCL). |
| `common/` | what both use: the link's constants, the link site, sockets. |
| `panel/` | `bookpanel` - the server's own screen and four buttons: a Raspberry Pi (Zero 2 W) with Pimoroni's Display HAT Mini or HyperPixel 4 (touch) - or a window on a desktop. Free Pascal. |
| `notes/` | `Admin-protocol.md` - the calls the admin program makes; `code-review-2026-12-11.md` - the panel's code review and what delivery 64 changed; `code-review-20261211-02.md` - the review of all of it and what delivery 65 changed; `download-while-playing.md` - a book downloaded in blocks while it plays, for a slow server (a Pico, a Zero 2 W) - a proposal, nothing built; `books-not-whole.md` - a book still being copied into a book folder, or left there by a copy that failed, is listed and served as a book (seen 2026-12-12): what happened, which ways of copying are safe today, and two proposals - nothing built. |

The server speaks **the link** of [epubunum](https://github.com/WhisperBooks/Epubunum)
(`notes/Link-protocol.md` there): to a reader it is a BookManager. It is
announced every 2 s, answers `/info`, pairs, lists its books - EPUBs and
audiobooks - (`/books`) and serves them whole, by blocks (`/book`) and
their audio by ranges (`/slice`). Serving books is all it does so far.

**Seen working** (the owner's machines; CLAUDE.md has each delivery):
both programs on Windows (Free Pascal 3.2.2, Lazarus, Win64 - the admin
token, Activate from the admin program, Join my account, Pair through my
account; an Apple TV paired by its code and listed the books); the server
on a Raspberry Pi 5 (Debian 13, aarch64, apt's Free Pascal 3.2.2 - an
Apple TV played a book from it, build 13; the desktop reader paired by
ticket over link 2 and read its books, build 26). **Build 65 - the fixes
of the second code review of 2026-12-11 - was built and run on x86-64
Linux only** (the server, the panel in `--sim`, the admin program
compiled and linked; `notes/code-review-20261211-02.md` says what was
seen): the owner's machines have not met it yet. See "Not yet known".

## How it authenticates

A server has no screen to show a 6-digit code on, so it uses the link site,
https://link.epubunum.com:

1. **The server joins your account.** On the site, sign in and press
   **Make a key**; then, on the server, once:

       bookmanagerd --activate ABCD-EFGH-JKMN

   **Or, where the server has bookpanel's screen** (build 59): Server,
   **Link site**, **Join** - the panel shows a code and its QR code; sign
   in at the site on a phone or computer and type the code (or scan it).
   The panel sees the server join. **Leave** takes it out of the account
   again (to join another - a box given to someone else).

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
  it (`/admin/adopt`, notes/Admin-protocol.md). Each proof is taken once
  (build 65). **After ending the pairing of an admin program or a panel
  that is lost, make a new admin token too** (`--admin-token`) when the
  old one may be known to whoever has it.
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
before 28, and a server of 29 takes a change of its settings only from
an admin program of 29 (which names the body in the address it signs -
notes/Admin-protocol.md). **Build 65: all three go together again** - the
admin program and a panel on another computer pin the address of each
signed call (`raw=`: the proof fitted the same address escaped another
way) and SEAL what is secret in it and in its answer with the pairing's
token (a pairing code, the link site's key and join code, a new admin
token - the link signs, it hid nothing), and a server of 65 takes a signed
`/admin/` call only so; the admin program and such a panel of 65 send
nothing to a server before 65. The command line and a panel on the
server's own computer are as they were. The hashes are
this program's own (common/uSha256.pas): checked at every start against
their test vectors - if that fails the log says "LINK 2 IS OFF" and only
link 1 is spoken. `server/linktest.lpr` runs the same check on its own:

    fpc -Fu../common linktest.lpr && ./linktest          (Linux, in server/)
    fpc '-Fu..\common' linktest.lpr ; .\linktest.exe     (Windows PowerShell)

**Most readers show a code themselves** (the Apple TV, iPhone, iPad,
Android phones and TVs, the desktop reader): open the reader's link panel
("Get books from BookManager"; an Apple device finds the server by Bonjour,
which the server does itself on Windows and on Linux - see Bonjour below), and the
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

**macOS** (Apple silicon or Intel; build 34 on - the server only so far):
the Xcode command-line tools (the linker) and Free Pascal 3.2.2 from
Homebrew, then the same line:

    xcode-select --install
    brew install fpc
    cd fpcBookManager/server
    fpc -Fu../common bookmanagerd.lpr

With fpcupdeluxe in place of Homebrew, its `fpc.cfg` lies beside its
compiler, where `fpc` does not look: pass it, `fpc -n
@<fpcupdeluxe>/fpc/bin/aarch64-darwin/fpc.cfg ...` (a small `fpc` script
earlier on the PATH does it every time). On Apple silicon add `-WM11.0`,
the oldest macOS there is for it - else the linker warns of every file
that it was "built for newer 'macOS' version (11.0) than being linked
(10.15)" (harmless). Seen: with `-WM11.0` after the cfg the build is
clean.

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
- macOS: NSURLSession, the system's own (build 37), which checks the
  certificate against macOS's trust store. Only Foundation is linked.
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
`--admin-token`, `--port`, `--name`, `--label`, `--new-id`, `--show`,
`--config FILE`, `--avahi`). An option that changes the settings does it, says so and
ends - and **when the server runs on the same computer, the running server
is told and takes the change at once** (delivery 23): the command line
sends it what the admin program would, with a token of its own kept in the
settings file (made at the server's start; the server takes it from this
computer only). Run it as the server's user - the settings are that
user's. With no server running, the file is changed for its next start.
`--port` is always for the next start - the server still running on the
old port is found all the same (the settings keep the port it listens
on, build 29). `--show`, `--status` and `--avahi` only look: where there
are no settings yet they make none.

`--activate` may answer that the link site knows this server's id already
and the server has lost the key the site gave for it (the settings were
reset, or an earlier activation's answer was lost on the way). Only a new
id helps then, and every reader paired with the server must pair again:
`bookmanagerd --activate KEY --new-id` - the admin program asks first.
Before build 29 this was done unasked.

A book is an `.epub` - or, since build 81, an audiobook's `.m4b`, `.m4a`
or `.mp3` - in a book folder or one of its sub folders. A name that begins with a dot is left out, a file's or a folder's (build 29):
the `._Title.epub` a Mac leaves on a USB drive, `.Trash-1000`.

**Audiobooks** (build 81; epubunum's notes/ui-audio-only.md has the
reader's side):

- Put an `.mp3` book's files in **a folder of their own**: the reader makes
  one book of the files of one folder, by their tags or their numbers. "Disc
  1" and "Disc 2" as folders are two books for now.
- The reader takes title, author, chapters and cover out of the files. A
  `cover.jpg` beside them is not served - the link has no call for a file
  that is no book - so one with no picture inside gets a made cover.
- The counts (the log, `--status`, the admin program, the panel) take the
  `.mp3` files of a folder as one book; the server does not read the tags,
  so a folder of unrelated `.mp3` files counts as one too.
- Every reader is given them. epubunum's Delphi reader plays them from
  0.0.817; a reader that does not know them (an older one, Apple TV, Vega,
  the LG TV) lists them as books it cannot open.
- An `.m4b` kept beside the EPUB that was made from it is a second cover in
  the reader's library: keep such sources outside the book folders.
- `.aax`, `.flac`, `.ogg`, `.opus`, `.wma`: not listed, no reader plays them.

**A book is listed from its first byte.** Copied straight into a book
folder (SFTP, a share, a stick) it is there as a book while it arrives,
and stays there in part if the copy fails - a reader cannot open it.
Until the server looks for itself (notes/books-not-whole.md): copy into
a folder beside the book folder and `mv` the finished books in, or use
rsync, which writes under a dot name until a file is whole.

`--nick` is the name to change: readers show it, nothing depends on it.
`--name` changes the server's own name, by which readers other than
epubunum's Delphi reader keep their pairing.

### On a Mac (build 34)

    ./bookmanagerd --name "Mac mini library"    a name of its own, before the first start
    ./bookmanagerd --add-folder ~/Books
    ./bookmanagerd --server

**Books or the program on an external disk** (`/Volumes/...`): macOS
mounts such a disk only when someone logs in. For a Mac that serves with
nobody logged in (started with the Mac, below), tell it once:

    sudo defaults write /Library/Preferences/SystemConfiguration/autodiskmount AutomountDisksWithoutUserLogin -bool true

Started from Terminal for now: it serves until Terminal is closed or
Ctrl+C. **Name it first** where the Delphi BookManager runs on the same
Mac - both would be "BookManager on <the Mac>", and Bonjour gives a name to
one of them only (the log says "the name ... is taken"). Beside it this
server takes the next free port (47822); both hear the readers'
announcements (build 30). macOS 15 and later ask once whether Terminal may
find devices on the local network: allow it, or readers are not heard.
The link site (`--activate`, Pair through my account, readers that pair
by themselves in your account) goes by macOS's own HTTPS, NSURLSession
(build 37) - no OpenSSL. Until the server is in your account the admin
program manages it by its admin token (`./bookmanagerd --admin-token`
prints one, typed into the Server tab once - **Connect** to the server
first). Started with the Mac: below.

### Started with the computer (Linux)

    sudo bookmanagerd --install-service       as you (sudo's user), or --user NAME
    sudo bookmanagerd --uninstall-service

`--install-service` writes `/etc/systemd/system/bookmanagerd.service`
(this program, where it is, with `--server`, as that user, restarted when
it fails), enables it for the boot and starts it. Then:
`systemctl status bookmanagerd`, `journalctl -u bookmanagerd -f` (its
log), `sudo systemctl restart bookmanagerd` after building it again.
Its settings are that user's own - the same file `bookmanagerd --nick
...` run as that user changes, while it runs. Windows: not yet
(start `bookmanagerd --server` from the system's own start-up).

### Started with the Mac (build 40)

    sudo ./bookmanagerd --install-service     as you (sudo's user), or --user NAME
    sudo ./bookmanagerd --uninstall-service

Stop the server you started by hand first (Ctrl+C) - the service starts
its own. `--install-service` writes
`/Library/LaunchDaemons/com.epubunum.bookmanagerd.plist` (this program,
where it is, with `--server`, as that user and with that user's home, so
the settings, the admin token and the account are the same ones) and
loads it: it runs at once, and at every start of the Mac **with nobody
logged in**. It is started again when it ends, for as long as the program
is where it was. Its log: `~/Library/Logs/bookmanagerd.log`
(`tail -f` it; made by that user - build 65: root made it and handed it
over by its name, whatever a link of that name led to). Its state: `sudo launchctl print
system/com.epubunum.bookmanagerd`. After building it again: `sudo
launchctl kickstart -k system/com.epubunum.bookmanagerd`.

**An external disk** (the program or the books on `/Volumes/...`) is
mounted by macOS only when someone logs in, unless it is told once:

    sudo defaults write /Library/Preferences/SystemConfiguration/autodiskmount AutomountDisksWithoutUserLogin -bool true

The service waits for the program's disk: it starts when the disk is
there. `--install-service` says so when the program is on such a disk.

**macOS asks twice** at the service's first start (seen, macOS 27): may
bookmanagerd read the external disk, and may it find devices on the
local network. Allow both while logged in. With nobody logged in that
answer does not cover the disk: give the program **Full Disk Access**
(System Settings > Privacy & Security > Full Disk Access > + > Shift-Cmd-G
and the program's path) - else a book on an external disk is listed but
not opened ("Operation not permitted" in the log). Seen: after a reboot
with nobody logged in, a book played.

**Build it signed** (build 45): a build with changed code is a new
program to macOS, and it asked again (seen). `sh build-mac.sh` in
`server/` builds, signs the program with your own code-signing identity
(an "Apple Development" one from Xcode, or one you make - the script's
head says how) under the name `com.epubunum.bookmanagerd`, and restarts
the service. Give Full Disk Access to the signed program once; builds
signed the same way keep it.

**FileVault** locks the disk at every restart until a password is given -
nothing runs before, the service included. Unlock at the Mac or by ssh
(it offers to: the first password unlocks, the second logs in); `sudo
fdesetup authrestart` restarts once without it. FileVault off serves after
any restart, the disk then unencrypted.

After a build that changes the service's file (build 43: no resource
limits for it), run `sudo ./bookmanagerd --install-service` again - it
replaces the service and starts it.

`notes/quirks-mac.md` has the Mac's whole story.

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
is the same unit for a user of its own, with the steps in its head.

**Bonjour** (iPhone, iPad and Apple TV readers find BookManager by it
only): the server advertises itself - on Windows and macOS (build 34) by
the system's own DNS-SD, on Linux by avahi-daemon (build 32), whose client
library it loads when it starts - nothing to build against. If the log says the library is not
there:

    sudo apt install avahi-daemon libavahi-client3

The log says `bonjour: on the network as "..." on port ...`. A rename is
advertised at once, the daemon stopped or started again is waited for.
The Avahi file of the builds before 32 is **no longer needed - delete it**:

    sudo rm /etc/avahi/services/epubunum.service

Left there, it holds the name and port of the day it was printed: when
they differ from the server's, the server cannot take its name (the log
says so, and it tries again every 30 s); when they are the same, it does
no harm. Where Avahi's client library cannot be had, `bookmanagerd
--avahi` still prints such a file:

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

## The panel (Display HAT Mini, HyperPixel 4)

`panel/` (delivery 53, Free Pascal): a Raspberry Pi (Zero 2 W, Pi 5)
with Pimoroni's Display HAT Mini - or HyperPixel 4, its four buttons
drawn at the sides and touched - manages the server: the code a reader
asks the server for is SHOWN there (the screen wakes, the HAT's LED
blinks blue), readers asking to pair (their link panel open) are paired, their code typed with
the buttons, pairings listed and ended, the library looked through
again, pairing by the code on or off, the server's state and log. On the
server's own Pi it needs nothing (the command line's token, proved as
the command line does); on another computer it is paired once by the
admin token (`bookpanel --adopt`) and speaks link 2 with the admin
program's own client. Which display it has is looked for at every start;
with neither, on a desktop (a monitor's, VNC's) it opens as a window -
the HyperPixel's layout, clicked or worked by the keys - and with none of
these it ends with "display not found". Built like the server:

    fpc -O2 -Fu../common -Fu../admin -FUlib bookpanel.lpr     (in panel/; mkdir lib first)

with `libfreetype-dev` and `fonts-dejavu-core` installed;
`sudo sh panel/install.sh` builds it and installs it as a service.
panel/README.md has the rest; the server is unchanged.

## Not built yet

- macOS (serves, pairs readers, advertises by Bonjour, the link site by
  NSURLSession from build 37, started with the Mac by launchd from build
  40): the admin program.
- The admin program as the owner's whole control of the server: every
  setting of the command line, stop / restart / start at boot, managing
  only by the owner's account, a build for macOS (the owner 2026-12-08).
- Sending books to a device (offers, uploads), fetching from EpubBuilder,
  covers, an index sent ahead - everything of BookManager that is not
  serving.
- A Windows service; an installer.
- Subnet broadcasts beyond the one network the machine's main address is
  on (a /24 is assumed); announcements to named hosts (addresses only).

## Not yet known

- Whether the admin program RUNS on Linux, and whether it builds for
  macOS. It builds for Linux (build 65: Lazarus 3.0, gtk2, FPC 3.2.2,
  x86-64 - `lazbuild --ws=gtk2 BookManagerAdmin.lpi`, no message from its
  own units; not run). (The server on Linux: seen, a Raspberry Pi 5.) The server on macOS: seen (build 35, a
  Mac mini, macOS 27, Apple silicon) - serving, Bonjour, a reader paired
  by its code; Intel Macs: compiled, not run.
- `fphttpserver` with a big book sent whole ON THE OWNER'S MACHINES
  (ranges of one: seen). Seen on x86-64 Linux, build 64: a 3 GB book
  whole, with the right Content-Length, and offsets past 2 GB.
- A request's body is limited to 1 MB, a form with files is refused
  (build 29) and a request that sends nothing for 30 s is dropped (build
  28); fphttpserver still takes any number of connections, a thread
  each, and header lines of any length. 64 connections may wait to be
  taken (build 65: 5 did, and the sixth of a burst waited a second).
- The reader that asks the server for a code (the protocol's 6a - the
  Vega reader): it asked, and the code was found in the admin program;
  whether it then listed and played is not said. SEEN with another
  reader of 6a (2026-12-12, ReaderWebOS's probe on an LG TV, the server
  build 66 on a Zero 2 W): the code shown on bookpanel's screen, typed
  on the TV, paired; link 2 proved; books listed, read and played
  (notes/books-not-whole.md 9). `/taken`, `/space`, `/bye`: no reader
  has called them.
- WHY A COPY OF BOOKS TO THE ZERO BY SFTP FAILED IN PART (2026-12-12),
  and whether serving a reader meanwhile had a hand in it
  (notes/books-not-whole.md 6).
- Two BookManagers on one computer: an Apple device announces itself
  straight to the address, and Windows hands such a packet to one listener
  on UDP 47820 only.

## Privacy

As the Delphi programs: the link site is told an install id, the program's
name (`BookManager`, `BookManagerAdmin`), the system's description, and a
label only if you give one (`--label`). Never the computer's name, a path
or a book.
