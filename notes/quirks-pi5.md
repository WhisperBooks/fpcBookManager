# Raspberry Pi 5: setting up the server, and what went wrong on the way

What it took to get `bookmanagerd` serving from a Raspberry Pi 5, in the
order it is done, with every fault met on 2026-12-02 and what cured it.
"Seen" means it ran on the owner's Pi; "not seen" means it is believed and
no more.

The machine: Raspberry Pi 5, Debian 13 (trixie), 64-bit (aarch64), kernel
6.18. Free Pascal 3.2.2 from apt. OpenSSL 3.5. avahi-daemon 0.8.

## 1. Build

    sudo apt install fpc git
    git clone https://github.com/WhisperBooks/fpcBookManager.git
    cd fpcBookManager/server
    fpc -Fu../common bookmanagerd.lpr

- Trixie's `fpc` is 3.2.2, the version the Windows builds use. No Lazarus
  and no `lazbuild` is needed for the server. (Seen: a clean compile, no
  hint, from build 12.)
- The admin program is not built on the Pi: it runs on a desktop and
  manages the Pi's server over the network.
- After a `git pull`, the same `fpc` line builds what changed.

## 2. First run

    ./bookmanagerd --add-folder <folder of books>
    ./bookmanagerd --admin-token
    ./bookmanagerd --server

- `./bookmanagerd` alone lists what it takes (delivery 23 - it served,
  before). An option that changes the settings does it, says so and ends;
  `--server` serves until Ctrl+C. With the server running, the same
  options change the running server (run as its user).
- Started with the Pi: `sudo ./bookmanagerd --install-service` (as the
  user running sudo; `--user NAME` for another) - section 7.
- `--admin-token` prints a token ONCE. It is typed into the admin
  program. It is a secret: not into a log, a chat or a commit.
- The settings are `~/.config/bookmanagerd/bookmanagerd.json` of the user
  that runs the server, readable by that user only. Changed from the
  command line while it runs, the server is told (delivery 23).
- The server's first lines say what it is and where:
  `link: "BookManager on <host>" (<id>) at <address>:47821`.

## 3. Managing it from the admin program

On the desktop: **Find** lists the Pi's server (it announces itself by UDP
broadcast on port 47820); **Connect**; the admin token into "or its admin
token", **Use token**. (Seen: Find, the token, the Library tab with the
folder's free space, the folder browser.)

If Find does not list it, type the Pi's address into Address and Connect:
broadcasts do not cross from one network to another.

## 4. Apple TV, iPhone, iPad: Bonjour

These readers find BookManager by Bonjour ONLY. They take no UDP in, and
the Apple TV has nowhere to type an address.

**From build 32 the server advertises itself** through avahi-daemon (its
client library, `libavahi-client.so.3`, loaded at the start - nothing to
build against). Whether the Pi has the library already is not known: if
the log says it is not there, `sudo apt install libavahi-client3`. The
log:

    bonjour: on the network as "<name>._epubunum._tcp.local" on port 47821 (by avahi-daemon)

A rename is advertised again at once; avahi-daemon not running at the
start, stopped or restarted is waited for and the service put back when it
returns. (Seen in a test machine with Avahi 0.8 and Free Pascal 3.2.2 -
x86-64 Ubuntu, not the Pi: found by `avahi-browse -rt _epubunum._tcp`, the
name and port right, the TXT record app / id / v, a rename, the daemon
killed and started again, the goodbye at a stop. SEEN ON THE PI,
2026-12-08 04:07, build 32 as a service, the Avahi file deleted:
"bonjour: on the network as "BookManager on pi5._epubunum._tcp.local" on
port 47821 (by avahi-daemon)" - libavahi-client3 was there already. The
owner's Mac, `dns-sd -B _epubunum._tcp` and `dns-sd -L "BookManager on
pi5" _epubunum._tcp`: found on two interfaces, "can be reached at
pi5.local.:47821", app=BookManager id=<the Pi's> v=0.0.32. NOT SEEN by an
Apple TV (away) or the iOS reader (to be updated) yet.)

**Delete the Avahi file of the builds before 32:**

    sudo rm /etc/avahi/services/epubunum.service

Left there, it is a snapshot of the name, id, version and PORT of the day
it was printed. When any of them differs from what the server registers,
Avahi gives the name to the file and refuses the server's, and the log
says:

    bonjour: not advertised: the name "<name>" is taken - on this computer most likely by an Avahi file ...

The server tries again every 30 s, so deleting the file is enough - no
restart. (Seen in the test machine.) It never takes another name ("<name>
#2"): readers would show the server twice.

Before build 32 the file was the only way, and its snapshot was the
trouble: a file that said another port than the server listened on looked
like this on the Apple TV, every 10 seconds, for as long as it lasted:

    bonjour: "BookManager on <host>" heard (...)
    bonjour: "BookManager on <host>" gave no address in 5 s

That is exactly what quirk 6.1 caused. `bookmanagerd --avahi` still
prints the file, for a Linux without Avahi's client library.

## 5. The link site (the account): OpenSSL 3

Activate (admin program, Server tab, a key made on the link site; or
`./bookmanagerd --activate KEY`) is an HTTPS call from the Pi.

- Free Pascal 3.2.2 looks for `libssl.so`, then `libssl.so.1.1` and
  older names. It does not know `libssl.so.3`, the only one trixie has.
  The call fails with **"Could not initialize OpenSSL library"**. (Seen,
  build 13.)
- `sudo apt install libssl-dev` cures it: the development package brings
  the plain name `libssl.so`. (Seen: "link site: joined the account".)
  So Free Pascal 3.2.2 does work with OpenSSL 3.5 once it has loaded it.
- From build 15 the programs add `.3` to the names tried, so that the
  development package is not needed. NOT SEEN: it wants a Pi without
  `libssl-dev`. If the message comes back there, install the package.
- From build 24 the site's certificate is checked (its chain against the
  system's certificate authorities, its name): NOT SEEN on the Pi. It
  wants the package `ca-certificates` (Pi OS has it). If Activate or
  "Pair through my account" says **"the link site was not trusted: ..."**
  the words after it are OpenSSL's reason - send them.
- Books are served, and readers paired by their code, without any of
  this: OpenSSL is for the link site only.

## 6. Quirks

### 6.1 The server came back on port 47822 (cured in build 13)

Stopped and started again within a minute, the server took 47822 and the
Avahi file still said 47821. Linux keeps a port "in use" for up to a
minute while a stopped server's last connections close (the admin
program asks every 2 seconds, so there are always some). The server's
test for a free port did not allow for that, though the real bind does.
From build 13 the test binds as the real server does (SO_REUSEADDR, Unix
only). If a start ever says 47822 again:

    ss -ltn | grep 4782

shows what is listening. A second `bookmanagerd` still running is the
other way to get there.

### 6.2 Two addresses

With Ethernet and Wi-Fi both up the Pi has two addresses. The server
reports one (the one it reaches other networks from); Avahi may hand a
reader the other. It works either way - the pairing call and the book
calls simply arrive from different addresses - but the books may then
travel by Wi-Fi. To keep Avahi to the wire, in
`/etc/avahi/avahi-daemon.conf`, section `[server]`:

    allow-interfaces=eth0

then `sudo systemctl restart avahi-daemon`. (Not seen here.)

### 6.3 `fpStatFS`

The free-space call is in Free Pascal's unit `Unix`, not `BaseUnix`
(its record, `TStatFS`, is in `BaseUnix`). The first Linux compile
stopped there; build 12.

### 6.4 The reader keeps what it heard

- The Apple TV keeps a BookManager's list after that BookManager has
  gone: the same folder served by two servers shows every book twice,
  once available and once not. The reader's matter (ReaderTVOS).
- A reader keeps its pairing under BookManager's NAME: rename a server
  and the reader must be paired again.
  (`notes/Link-id-proposal.md` is the cure proposed.) Since delivery 21
  the admin program does not rename: it sets the NICKNAME readers show
  (`"nick"`), which nothing depends on; the Delphi reader (epubunum
  0.0.649) also finds a renamed server by its id.
- ReaderTVOS 0.0.42: after the app comes back from the background its
  Bonjour browse can fail ("-65569: DefunctConnection") and is not
  started again while an older BookManager still has an address. Close
  the app fully and open it before a test.

### 6.5 A name that is not UTF-8 (cured in build 32)

libdbus, which Avahi's client library speaks through, ABORTS THE WHOLE
PROCESS on a string that is not UTF-8. A server started without a UTF-8
locale (LANG unset or C - a bare `su`, some cron and ssh setups) took
every character past ASCII as '?' or worse: a name set with accents died
there. (Seen in the test machine.) From build 32 the server's strings are
UTF-8 whatever the locale (as they were on Windows), and the name is made
valid UTF-8 before it goes to Avahi. Whether the Pi's service ever ran
without a UTF-8 locale is not known; from build 32 it does not matter.

## 7. Not done yet on the Pi

- Build 32's Bonjour by a reader: the Apple TV (away) or the iOS reader
  (to be updated) finding the server without the Avahi file. The Pi's log
  and the Mac's `dns-sd` have seen it (section 4).
- Running at boot: `sudo ./bookmanagerd --install-service` (delivery 23)
  writes and starts a systemd unit running this build with --server as
  sudo's user - the same settings as before, nothing done again.
  `server/bookmanagerd.service` is the by-hand unit for a user of its own
  (then the folder, the admin token and the activation are done again as
  that user). Whether the Pi's service is the installed one or the
  by-hand one has not been said.
- The quick stop-and-start that proves 6.1's cure, and build 15 on a Pi
  without `libssl-dev`.
