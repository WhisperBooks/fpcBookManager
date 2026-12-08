# Mac mini: setting up the server, and what went wrong on the way

What it took to get `bookmanagerd` serving from the owner's Mac mini, in
the order it is done, with every fault met on 2026-12-08 and what cured
it. "Seen" means it ran on the owner's Mac; "not seen" means it is
believed and no more. notes/quirks-pi5.md is the same for the Pi.

The machine: Mac mini, Apple silicon (aarch64), macOS 27.0.1, FileVault
on. Free Pascal 3.2.4 (fpcupdeluxe). The program and the books on an
external SSD, /Volumes/SN770.

## 1. Build

    xcode-select --install          the linker
    fpc -Fu../common bookmanagerd.lpr     in server/

- fpcupdeluxe keeps its fpc.cfg beside the compiler, where fpc does not
  look: "Fatal: Can't find unit system". The owner's ~/.local/bin/fpc is
  a script that passes it: `fpc -n @<its bin>/fpc.cfg -WM11.0
  -k-no_warn_duplicate_libraries "$@"` (and plain fpc with no argument).
  (Seen.)
- `-WM11.0`: fpcupdeluxe's fpc.cfg says -WM10.15, every object is built
  for 11.0 (the first macOS on Apple silicon), and ld warned of each one,
  "built for newer 'macOS' version (11.0) than being linked (10.15)". With
  -WM11.0 after the cfg the build is clean. (Seen.)
- `ld: warning: ignoring duplicate libraries: '-lc'` from build 37 on:
  Free Pascal links "-lc -lobjc -lc" for any program that uses
  Objective-C (NSURLSession), and Xcode's newer ld warns. Not the code's.
  `-k-no_warn_duplicate_libraries` quiets it (offered; not seen).
- Free Pascal 3.2.4 deprecates TSearchRec.Time: uLibrary uses TimeStamp
  (3.2.2 has it too). (Seen: build 35 clean.)
- A new unit in a delivery (uMacHttps, 37): build with `-B` once.

## 2. First run, by hand

    ./bookmanagerd --name "Mac mini library"
    ./bookmanagerd --add-folder /Volumes/SN770/Books
    ./bookmanagerd --server

- A name of its own first: the Delphi BookManager on the same Mac is
  "BookManager on <the Mac>" too, and Bonjour gives a name to one only.
- ~/Books had no books (0 found): the library is on SN770. (Seen.)
- Bonjour by mDNSResponder, the Mac's own: "bonjour: on the network as
  "Mac mini library..." (by mDNSResponder)". (Seen.)
- The admin program (Windows) heard it (Find); its token box is greyed
  until it is CONNECTED to this server - Connect first. Then the admin
  token (`./bookmanagerd --admin-token`). (Seen.)
- The NVIDIA SHIELD paired by its code and read. (Seen.)

## 3. The link site (the account)

- macOS's own HTTPS, NSURLSession (build 37), never OpenSSL (macOS's
  libcrypto stub kills a program that loads it).
- `./bookmanagerd --activate KEY` (the server running): "joined the
  account". The SHIELD, its storage cleared, paired with it by itself
  through the account (the ticket checked with the site from the Mac).
  (Seen.)
- A reader whose pairing was ended on the server is not told and gets
  stuck ("paired - could not be checked", the books "Unavailable"):
  notes/unpair.md. Clearing the reader's storage was the way back.

## 4. Started with the Mac, nobody logged in

    sudo ./bookmanagerd --install-service

A launchd daemon (build 40): runs as the owner, with his home, so the
same settings, token and account. Its log: ~/Library/Logs/bookmanagerd.log.

What it also took, in order:

1. **The external disk mounted without a login** (else macOS mounts it
   at a login only):

       sudo defaults write /Library/Preferences/SystemConfiguration/autodiskmount AutomountDisksWithoutUserLogin -bool true

   (Seen: after the reboot SN770 was mounted.)
2. **Full Disk Access for the program.** macOS asked twice at the first
   start under launchd - the external disk, and the local network - and
   both were allowed while logged in. After a reboot with nobody logged
   in, listing worked but opening a book did not: "Unable to open file
   "/Volumes/SN770/Books/...epub": Operation not permitted". System
   Settings > Privacy & Security > Full Disk Access > + > (Shift-Cmd-G)
   /Volumes/SN770/src/fpcBookManager/server/bookmanagerd, on. After the
   next reboot a book opened and played. (Seen.)
   A build with changed code LOSES it (seen, build 43: macOS asked for
   the disk again): the linker signs ad hoc, and the grant follows that
   signature. From build 45 `sh build-mac.sh` signs every build with the
   owner's own identity under one name. Seen: Full Disk Access renewed
   once for the signed program (removed, added again), then a build with
   changed code (0.0.99) signed by the script - the service restarted over
   ssh with nobody logged in and saw all 31 books. A Full Disk Access entry
   keeps the signature the program had when it was ADDED: after the first
   signing, remove the entry and add it again.
3. **FileVault**: after a restart the disk is locked until a password is
   given - nothing on it runs, the daemon included. ssh offers to unlock
   it ("This system is locked. To unlock it, use a local account name and
   password"): the first password unlocks, that connection is then
   refused, the second logs in. Planned restarts: `sudo fdesetup
   authrestart`. A power cut leaves it locked until unlocked. FileVault
   off serves after any restart, the internal disk then unencrypted - the
   owner's choice. (Seen.)

## 5. Quirks

### 5.1 Started before the network (seen)

launchd started the server at 06:54:33, before the Mac had an address:
"link: ... at :47821" and "link site: not reached (... The Internet
connection appears to be offline. (NSURLErrorDomain -1009))". Harmless:
the announcer asks for the address again every 30 s, Bonjour follows
the network by itself, and "not reached" keeps the account as it was (a
ticket is checked with the site when it comes, by then the network is
up). Only the log's first lines show it. launchd has no "after the
network" for a daemon.

### 5.2 The name taken for 30 s after a reboot (seen)

"bonjour: not advertised: the name "Mac mini library" is taken ..." at
06:45:30, "on the network" again at 06:46:01. The Mac's own host name
went from Simons-Mac-mini-2 to -3 over the same reboot: the Mac's old
Bonjour records were still answered on the network for a while (most
likely a Bonjour sleep proxy). The server waits and takes its name back,
as built (no "(2)").

### 5.3 Announcements every 4.3 s under launchd (seen; cured in build 43)

After the reboot the admin program's Find (it listens 3 s) heard the Pi
but not the Mac, though the admin program managed the Mac and the SHIELD
read from it. tcpdump on the Mac: the announcements went out - every 4.12
to 4.68 s, where the server sends every 2 s. A launchd daemon without a
ProcessType runs under "light resource limits": its timers are stretched
(each 100 ms nap of the announcer took about 210 ms) and its disk is
throttled. From build 43 the plist says ProcessType Interactive (no
limits, as an app) and the announcer keeps time by the clock. The plist
is written by --install-service: run it again after building 43. Seen
(build 46): Find heard both servers.

### 5.4 Installing over a running service (seen; cured in build 44)

`sudo ./bookmanagerd --install-service` with the service running stopped
it ("ending" in the log) and then said only "bookmanagerd: launchctl
bootstrap system /Library/LaunchDaemons/com.epubunum.bookmanagerd.plist:"
- nothing after the colon - and the service was down. launchctl's
`bootout` comes back before launchd has let the job go, and a `bootstrap`
right after is refused; its reason went to stderr, which was not read.
From build 44 the install waits until the old job is gone (`launchctl
print` fails), tries the bootstrap up to five times a second apart, and
shows launchctl's own words. By hand, once the old job has gone:

    sudo launchctl bootstrap system /Library/LaunchDaemons/com.epubunum.bookmanagerd.plist

## 6. Doing it - the commands

Every Mac build, at the Mac or by ssh (in server/):

    sh build-mac.sh            or  sh build-mac.sh -B  after a delivery with a new unit

It builds, signs (`signed by: Apple Development: ...`, a `designated =>`
line), and restarts the service. Over ssh it asks for the login password
once, to unlock the keychain (codesign says "errSecInternalComponent"
otherwise - seen).

A delivery applied on the Mac (the zips hold paths from the repository's
root; 44 before 45 and so on):

    cd /Volumes/SN770/src/fpcBookManager && unzip -o ~/Downloads/fpcBookManager-NN-topic.zip && cd server && sh build-mac.sh

When the service's own file changes (a delivery says so):

    sudo ./bookmanagerd --install-service

Is it serving, and how many books:

    tail -8 ~/Library/Logs/bookmanagerd.log
    grep "library:" ~/Library/Logs/bookmanagerd.log | tail -1

Its announcements (every 2 s):

    sudo tcpdump -i en0 -n -c 5 udp port 47820 and src host 192.168.1.164

What macOS goes by (the identity and the name, not the file):

    codesign -dr - bookmanagerd

After a restart of the Mac: unlock FileVault by ssh (the first password
unlocks, the second logs in), nothing else.

## 7. Seen working (2026-12-08 07:50, build 46)

A restart; FileVault unlocked by ssh (the first password only - no
login, anywhere); then the admin program on Windows found both servers,
managed the Mac and listed its 31 books, and the SHIELD played a Mac
book.

## 8. Not done yet on the Mac
- The admin program for macOS; stop / restart / start at boot from it
  (CLAUDE.md, the owner's plan).
