# CLAUDE.md - working rules for this repository

Read README.md first, then this file. Keep both up to date with every
change. The rules follow epubunum's CLAUDE.md (same owner, same
conventions); where this file is silent, that one applies.

## What this is

A headless BookManager in Free Pascal (`server/`, bookmanagerd) and its
Lazarus admin program (`admin/`, BookManagerAdmin); `common/` is shared.
`panel/` is bookpanel: the server on a Pimoroni Display HAT Mini's screen
and four buttons, or a HyperPixel 4's, the buttons drawn and touched -
FREE PASCAL SINCE DELIVERY 53 (the owner 2026-12-11: "didn't want
Python", 03:27; the C++ of 52 removed for fpc, 64ff09e "Swith to fpc" -
never bring Python or C++ back). Nothing beyond what comes with FPC: the
link is uLinkCommon and admin/uAdminClient.pas (no LCL in it - the panel
uses it as it is: keep it so), text is FreeType through fcl-image
(freetypeh), the displays are the kernel's interfaces through
uPanelKernel.pas - structures copied from the C headers, CHECKED AT
EVERY START (KernelCheck: sizes, offsets, ioctl numbers; wrong = no
display driven). Built in panel/: fpc -O2 -Fu../common -Fu../admin
-FUlib bookpanel.lpr (install.sh does it as the folder's owner). FPC 3.2
has no anonymous functions: a call to the server is a TPanelJob that
says what is done with its answer, handled by TPanel, never by a screen
(a screen may be gone by then); screens taken off are freed at the next
turn of the loop. THE DISPLAY IS LOOKED FOR AT EVERY START (the owner
02:51: "It must check which it has and if none of them must exit with a
display not found error") - never the HAT's pins while the HyperPixel's
overlay is set. A DESKTOP WINDOW (delivery 54) when neither is there and
DISPLAY is set: libX11 is LOADED (uPanelX11, dynlibs), never linked -
FPC's xlib unit, even for its types alone, makes libX11 a library the
program needs to start, and Lite has none (readelf -d bookpanel: NEEDED
is libfreetype and libc only - keep it so). The same rules as the server
otherwise.
The server speaks epubunum's link (its notes/Link-protocol.md is the
reference; the Delphi code there - demos/common/uLink.pas, uLinkSite.pas -
is what these units were ported from) and the admin calls of
notes/Admin-protocol.md.

## Rules

- NOTHING IS COMPILED HERE unless Free Pascal is set up: say in every
  delivery what is not known until it runs - ONCE, in its summary. It
  CAN be set up (the workspace rules below): do it, and build, run and
  check before a delivery - Linux by apt, macOS by tools/check-macos.sh.
- THE OWNER BUILDS AND TESTS EACH DELIVERY AS IT COMES (2026-12-08 03:32:
  "I build and test incrementally"; 03:35: "fpc is built and tested -
  it's fine / Everything to date has been built and tested"): "NEXT"
  AFTER A DELIVERY MEANS IT BUILT AND WAS RIGHT; what is wrong he says.
  Never ask him for a build before going on, never count deliveries
  "not compiled", never hold work back for one.
- Free Pascal 3.2.2 is the floor: nothing newer in the code without
  saying so. No package beyond what comes with FPC (server) and the LCL
  (admin). {$mode objfpc}{$H+} everywhere; strings are UTF-8.
- In objfpc mode a local variable or parameter must not have the name of
  a member of its class or an ancestor (in a form: Name, Text, Caption,
  Left, Top, Width, Height, Tag, Hint, Color, Font, Cursor ...).
- A unit that uses Windows writes SysUtils.FindClose (and DeleteFile ...)
  qualified.
- ASCII-only sources; a comment on every declaration; NEVER a closing
  brace inside a brace comment.
- A change to /admin/... changes notes/Admin-protocol.md in the same
  delivery; a change to what a reader sees is a change to the link and
  belongs in epubunum's notes/Link-protocol.md too.
- A form's .lfm and its class go together: every object in the .lfm is a
  published field of the same type, every event named there a method.
- SECRETS: a token, the link site's key, a pairing code or an activation
  key is never logged, never printed (but --admin-token's own line) and
  never in an answer other than the one that hands it over. AND NEVER IN
  THE CLEAR ON THE NETWORK IN AN /admin/ CALL OR ITS ANSWER (delivery 65):
  the link signs, it hides nothing - the server puts a secret into an
  answer with AddSecret and reads one of a call with SecretOf (uServer),
  a client sends one with CallSealed (uAdminClient, TPanelClient); a new
  secret value gets a row in notes/Admin-protocol.md's table. A LOG LINE
  IS ONE LINE: what somebody else said goes through Tidy before it is
  kept, shown or logged (uLog scrubs control characters besides).
- WHAT A CALLER SAYS IS CHECKED BEFORE IT IS USED: two numbers of a
  caller are never added before they are checked; a path is served only
  when it is a book (uLibrary.BookTypeOf: .epub; .m4b, .m4a, .mp3 since
  delivery 81) inside a book folder; a role comes from the link
  site's word or the admin token, never from the caller.
- No absolute paths, user names, machine names or e-mail addresses in
  tracked files.
- VERSIONS: every delivery sets VERSION_BUILD in common/uVersion.pas.

## Deliveries

The repository is WhisperBooks/fpcBookManager. Zips are
fpcBookManager-NN-topic.zip: only the files changed since the one before,
paths from the repository's root. Never commit or push.

- SINCE 2026-12-07 THE OWNER BUILDS ON THE PI 5 ("fpc is on Pi5":
  `fpc -Fu../common bookmanagerd.lpr` in server/); epubunum's BookManager
  runs on his Mac (ARM). Windows: he "will build Windows" (2026-12-08
  03:23, of epubunum's BookManager) - whether bookmanagerd is built
  there again he has not said.
- Before that the owner built on Windows with Free Pascal 3.2.2 from
  fpcupdeluxe, in PowerShell: `fpc '-Fu..\common' bookmanagerd.lpr` in server/ (quoted -
  PowerShell splits an argument that begins with a dash at its first dot).
- The Windows unit has records and functions named as classes and
  functions of other units (TCriticalSection, FindClose, DeleteFile ...):
  in a unit that uses it, write those qualified (SyncObjs.TCriticalSection,
  SysUtils.FindClose) - zip 02.
- A function's dynamic array result starts as `Result := nil` (FPC warns
  on SetLength of a result not yet set).
- THE CLOUD WORKSPACE CAN BUILD AND RUN THE SERVER (delivery 32):
  `apt-get install fpc-3.2.2 fp-units-net fp-units-fcl fp-units-base`
  (Ubuntu noble's 3.2.2+dfsg-32, the Pi's version) builds bookmanagerd and
  linktest for x86-64 Linux; `avahi-daemon avahi-utils` with
  `dbus-daemon --system --fork` and `avahi-daemon -D --no-rlimits` runs
  Bonjour. Compile and run there before delivering what Linux runs; say
  what was seen there and what still wants the Pi (aarch64), Windows or the
  admin program (no Lazarus there - UNTIL DELIVERY 65: `apt-get install
  lcl-utils-3.0 lcl-gtk2-3.0 lcl-units-3.0 lazarus-src-3.0` (Ubuntu
  noble's Lazarus 3.0) and, in admin/, `lazbuild --ws=gtk2
  BookManagerAdmin.lpi` COMPILE AND LINK THE ADMIN PROGRAM for x86-64
  Linux; it is not run there - no display).
- MACOS IS COMPILED THERE TOO, UP TO THE ASSEMBLER (delivery 34) - every
  name and type checked, nothing linked (no Apple linker): `apt-get
  install fpc-source-3.2.2`, the sources copied to a writable folder; the
  darwin RTL built by hand with -dFPC_USE_LIBC (system.pp from rtl/bsd with
  -Us, sysinit.pas on its own, then the RTL units and rtl-extra's sockets
  through a program that uses them), the packages from source WITHOUT
  FPC_USE_LIBC (netdb would take cNetDB); `-Tdarwin -s`. For aarch64 (the
  owner's Mac mini) a cross compiler built from compiler/pp.pas with
  -dAARCH64 (msgtxt.inc made by compiler/utils/msg2inc from the installed
  errore.msg). Never -B in the second pass: it builds the RTL again
  without the define. Compare the hints with a Linux build at the same -vewh:
  only the difference is the Mac's - and make that Linux list FRESH, from
  the same sources (one made before a change hid two new hints, session
  2026-12-08). All of it is tools/check-macos.sh (delivery 48):
  `apt-get install fpc-3.2.2 fpc-source-3.2.2`, then
  `tools/check-macos.sh <a work folder> aarch64` (or x86_64; a third
  argument names another program, e.g. server/linktest.lpr). The first
  run builds the cross compiler and the RTL (a minute); it prints the
  program's messages and the compiler's exit.
- DNS-SD's code (macOS) RUNS ON LINUX against Avahi's compatibility
  library: `apt-get install libavahi-compat-libdnssd1`, build with
  `-B -dDNSSD_TEST` (-B: a uBonjour.ppu of the plain build is taken
  otherwise - seen). It takes no flag (Unsupported), so NoAutoRename and a
  taken name are not tried there.

## Session handover (2026-12-08, after delivery 48) - READ THIS FIRST

LATEST (2026-12-15, delivery 78): the work owed here is in deliveries
75 - 76 at the end of "Where things stand" - the panel's Power off,
the one-press code pairing, the 403's words, and older items from the
LG TV reader's session. No code between 74 and 81 (audiobooks).
Deliveries 77 - 78 are notes only: the Pico boards the owner has (the
Presto, a ResTouch 3.5 on a Pico Plus 2 W) - kickstarter.md 14.8 - and
the Pico firmware's own repository, WhisperBooks/PicoPanel (14.5): the
Pico work goes on there.

One long session: Bonjour from the server on Linux, then bookmanagerd on
macOS from nothing to a Mac mini serving with nobody logged in. The
2026-12-02 handover below is the history before it; "Where things
stand" is every delivery.

**Seen working** (the owner's machines, build 42 - 47):
- Raspberry Pi 5, Debian 13, apt's FPC 3.2.2 - build 42, `-B`: clean,
  linktest, the systemd service, a book read (07:08). Bonjour by
  avahi-daemon from the server itself (32): the Avahi file deleted, the
  Mac's `dns-sd -B/-L` found and resolved it.
- Mac mini, macOS 27.0.1, Apple silicon, fpcupdeluxe's FPC 3.2.4 - built
  by `sh build-mac.sh` (signed, Apple Development), a launchd daemon as
  the owner: after a restart, FileVault unlocked by ssh only (no login
  anywhere), the admin program found both servers, managed the Mac, 31
  books listed, the SHIELD played one (07:50). Bonjour by mDNSResponder
  (34), the link site by NSURLSession (37: activation; a ticket - the
  SHIELD paired by the account after its storage was cleared).
  notes/quirks-mac.md section 6 HAS EVERY MAC COMMAND - send him there
  or write the command out; never point back in the chat.
- Windows: the admin program 0.0.35 (unchanged since 31) manages both.
- Readers: the NVIDIA SHIELD (an Android TV reader - which app: ask)
  paired by code with the Mac, later by the account. The Apple TV was
  away all session; the iOS reader is to be updated (his words).

**The repository** at the start of this handover: build 47 pushed (the
owner pushes from the Mac now, where he applies the zips: `unzip -o
~/Downloads/fpcBookManager-NN-topic.zip` in the repository's root - there
is no `git pull` on the Mac). Verified here from a clone of it: Linux
built and ran (Bonjour, /info, announcements every 2.004 s), linktest,
aarch64- and x86_64-darwin compiled. .DS_Store had been pushed from the
Mac (Finder's; only a folder name in it): 48's .gitignore names it, and
`git rm --cached .DS_Store` (once, then commit) takes it out.

**Delivered, not yet confirmed**: 48 (this handover; the five hints
cleared - a code change, so `sh build-mac.sh` on the Mac and a build on
the Pi bring it).

**Open, in his order** (the plan he chose at 04:17, all four):
1. THE ADMIN PROGRAM AS THE OWNER'S WHOLE CONTROL OF THE SERVER - every
   command-line setting in it (port, code pairing, admin token, new id,
   ...); stop / restart / start at boot from it; managed only by the
   owner's account (ASK before the admin token goes: it is how a server
   without internet is managed); a macOS build (Lazarus, Cocoa; uMacHttps
   is private to itself, so CocoaAll beside it should not clash - not
   tried). He said "next" to nothing of it yet: offer 1 first. Lazarus is
   in Ubuntu's apt - the admin program can be built here for Linux before
   delivering (not tried).
2. /pair/end (notes/unpair.md) - epubunum's Link-protocol.md first; and
   the reader's part (a server's "not paired" must drop the token and pair
   again) - the SHIELD got stuck on it (39).
3. Small: a log line when the server's address appears (it starts
   before the network under launchd: "at :47821"); the token box of the
   admin program greyed until Connect, with no hint why.
4. Not this repository: ReaderTVOS (many BookManagers apart, its wait
   text, the browse after DefunctConnection), the token under the id
   (notes/Link-id-proposal.md), notes/code-only.md.

**What I got wrong this session - do not repeat:**
- "launchd daemons are spared the Local Network question" (TN3179 from
  memory): this one, running as the owner, was asked both questions.
- Hints compared with a Linux list made before the change: two new hints
  of mine were called "nothing Linux has not". Make the list fresh.
- "The command from earlier": he cannot find anything earlier. Write it
  out, every time.
- `-dDNSSD_TEST` without `-B` ran the plain build's uBonjour.ppu: a test
  of nothing. A test build always -B, and look that it is the build meant.
- Install over a running service: bootout returns early, and only stdout
  was read - "launchctl bootstrap ...:" with nothing after it (44).
- "Ask it to pair" offered for a reader that was not announcing - a
  server asks only readers it hears now.

**How he works** (beyond the Rules and the 12-02 list): he is at the Mac
or on it by ssh; FileVault needs an unlock after every restart (by ssh:
the first password unlocks, the second logs in); his `fpc` on the Mac is
~/.local/bin/fpc (fpcupdeluxe's fpc.cfg, -WM11.0,
-k-no_warn_duplicate_libraries); a Mac build is `sh build-mac.sh`
(signing; over ssh it asks for the login password to unlock the
keychain). Short answers; a screenshot or a log with a few words; "next"
means build and go on.

## Session handover (2026-12-02, after delivery 18)

The first day: from nothing to an Apple TV playing a book from a
Raspberry Pi. The list below is the state; "Where things stand" under it
is the history, delivery by delivery, and stays.

**Seen working** (the owner's machines):
- Windows (build 10 on): the server serves 24 books; Bonjour by
  dnsapi.dll; the admin program finds it, manages folders, renames,
  activates, joins the account, pairs through the account (admin by
  ticket); the Apple TV (ReaderTVOS 0.0.42) found it, was paired by its
  code from the Devices tab, listed the books and fetched their covers.
- Raspberry Pi 5, Debian 13, aarch64 (build 13): a clean compile with
  apt's FPC 3.2.2; managed from the admin program on Windows by the
  admin token; the Apple TV through an Avahi file - paired, listed,
  opened and PLAYED a book (/slice); activated into the account once
  libssl-dev was there. notes/quirks-pi5.md has all of it.

**Seen working after the handover was first written** (the same
evening; the Pi's server still build 13 then):
- The owner: "everything was applied" - deliveries 14 to 17 are in the
  repository. Whether 14 and 15 COMPILED and ran he did not say.
- THREE KINDS OF READER now pair with this server:
  1. Apple TV - found by Bonjour / Avahi, shows its own code, the server
     asks it (Devices tab: Ask it to pair, the code, Pair).
  2. Fire TV on VEGA - the protocol's 6a: an address typed on the
     reader, it POSTs /pair, the server logged "pairing: Fire TV (Vega)
     at ... asks for a code - it is shown in the admin program". The
     owner did not see the code on the Devices tab ("Never showed in
     devices", "No it isn't"), then "Oh - found it" - WHERE he found it
     and why it was missed he has not said: ASK, and make the panel
     harder to miss (it shows only while a code lives, above the paired
     list). Whether Vega then listed and played: not said.
  3. Fire TV stick on Android (32-bit) - hears the UDP announcements, no
     Bonjour; its link panel open, it appears in the readers list, Ask
     it to pair, its code, Pair. "That worked".
- The Pi's library grew to 13 books, 6.7 GB; the account has 4
  installations.

**Delivered, not yet confirmed by the owner** (ask what he saw before
building on any of it):
- 11: Enter in the reader's code box presses Pair.
- 13: the quick stop-and-start on the Pi still giving 47821.
- 14: the Server tab's two account boxes - the .lfm edited BY HAND (a
  new TGroupBox, GroupServerAccount); and whether that was what he
  called "misleading" at all (he did not say).
- 15: '.3' added to FPC's OpenSSL names (uLinkSite, Unix only) - not
  compiled on either system; his Pi has libssl-dev now, so only
  `sudo apt remove libssl-dev` there proves it.
- Playing a book from the WINDOWS server (only lists and covers seen).
- The 6a self-pairing (/pair on this server, the Vega reader), /taken,
  /space, /bye: no reader has called them.

**Open, his to choose** (he was asked "which next" and stopped for the
day):
1. The Pi as a service at boot (server/bookmanagerd.service - never
   tried; its user has its own settings, so folder, token, activation
   and the Avahi file are done again as that user).
2. Bonjour from the server itself on Linux (Avahi's D-Bus or its client
   library, or mDNS written here) in place of the printed file, which
   is a snapshot of name and port.
3. ReaderTVOS, another repo, only if he asks: many BookManagers shown
   apart (he: "You should be able to connect to many BookManager library
   sources" - I offered one entry a source, or one merged shelf; no
   answer yet); the wait text "open its reader tab"; the browse not
   started again after DefunctConnection; the token kept under the id
   (notes/Link-id-proposal.md - he: "That sounds better at least").
4. README's "Not built yet": sending books to a device, EpubBuilder,
   covers, an index sent ahead.
5. READERS PAIRED THROUGH THE LINK SITE (his question, 18:44: a link
   code on the TV, then link.epubunum.com authenticates it with
   BookManager; accounts needed, BookManagers registered). Answered:
   yes, and the site has every piece already - code.php gives an
   installation with a screen a code AND a url for a QR code, status.php
   says when it is claimed and lists the account's other installations,
   ticket.php gives a ticket for one of them, the server's /pair/ticket
   takes it and asks check.php. It is what the admin program does (Join
   my account, Pair through my account); THIS SERVER NEEDS NOTHING NEW -
   a ticket from an app that is not BookManagerAdmin gets the role
   reader. The work is in each reader (ReaderTVOS, ReaderVega, the
   Delphi readers) and the Delphi BookManager, whose /pair/ticket the
   protocol note says is "EpubBuilder only". Not offered by the site:
   where a BookManager IS - the reader still finds it on the network
   (Bonjour, UDP, a typed address). The code pairing stays, for a
   network without internet. Nothing decided; no code. Written up as
   notes/code-only.md (delivery 19), with its open questions.

**What I got wrong today - do not repeat:**
- "The Apple TV pairs itself": no, only the Vega reader does.
- "Type the server's address on the Apple TV": it has no such box; it
  finds BookManager by Bonjour ONLY. Read the reader's source before
  saying what a reader does.
- {%H-} and {$warn} above the uses clause (deliveries 4 and 5).
- Told him to swipe up to close the TV app without saying where; he
  answered that a TV remote cannot. Give the control by its name.

**How he works** (beyond the Rules):
- He sends a log, a console or a screenshot with a few words. The log
  first: say what it shows, then the cause, then the zip. Never a cause
  without the line that shows it; when it is read from source and not
  seen, say so.
- Short answers. A command in full, on one line, ready to paste. NEVER
  point back ("the command from earlier", "as before"): he cannot find
  anything earlier in the conversation (2026-12-08) - write it out again.
- He applies the zip, builds (Windows: the Lazarus IDE; Pi: git pull
  and the fpc line), runs and pushes. Each zip says what it goes on top
  of. The title bar and the server's first line give the build that
  actually ran - check it before reading a fault into a log.
- The TV's log: `xcrun devicectl device copy from --device <id>
  --domain-type appDataContainer --domain-identifier com.epubunum.reader
  --source Library/Caches/EpubUnum/EpubReader-debug.log --destination
  ~/Downloads/EpubReader-debug.log` (`xcrun devicectl list devices` for
  the id). There is no terminal screen grab of a real Apple TV.
- An admin token was pasted into the chat early on: it was to be
  replaced. Never repeat one.

## Where things stand

Delivery 1 (2026-12-02): everything, never compiled. README "Not built
yet" and "Not yet known" are the list of what is open.
Delivery 2: the first build's error (uLibrary, TCriticalSection) and its
three warnings; common/ compiled, server/ as far as uLibrary. uServer,
uAnnounce, uActivate, the program and all of admin/ not compiled yet.

Delivery 3: THE SERVER COMPILES (the owner, Lazarus IDE, FPC 3.2.2 Win64,
12 hints - cleared here; not run yet). The owner builds in the IDE from
now on. Hints of his compile are cleared in the next zip: an unused
parameter that must stay - see delivery 5; a record is set with
Default(T), a dynamic array with nil, not FillChar / SetLength(X, 0).
admin/ and the unix branches not compiled yet.

Delivery 4: THE ADMIN PROGRAM COMPILES AND LINKS (the owner, clean build
in the IDE; 22 hints, all "Sender not used"). Its {%H-} markers were
wrong - delivery 5. Neither program has been run. The .lpi files are the
owner's once the IDE has saved them: pull before changing one, and say so.
Delivery 5: {%H-} ONLY HIDES A HINT IN THE IDE'S WINDOW - the compiler
still writes it, and the owner sends the compiler's own messages ("Copy
all original messages"). Never use it. A unit whose signatures are given
from outside (a form's event handlers, fphttpserver's events, TStream
overrides, system callbacks) has {$warn 5024 off} under its {$mode} line,
with why: uAdminMain, uServer, bookmanagerd.lpr. Only the last compile in
a pasted log is ours - everything before "Compiling BookManagerAdmin.lpr"
is Lazarus building its own packages.

Delivery 6: delivery 5's {$warn 5024 off} did NOT work under the {$mode}
line of uAdminMain (the same 22 hints, three lines lower). Taken to be:
the compiler compiled uAdminClient and common/ from inside uAdminMain's
uses clause and came back without the setting. Moved BELOW the
implementation's uses clause (the program: below its uses clause) in all
three. A GUESS until the owner's log shows it - if the hints are still
there, the next step is the project's own option (-vm5024 in the .lpi,
the owner's file) and not a fourth directive.

Delivery 7: delivery 6's placement of {$warn 5024 off} is CONFIRMED (the
owner's clean build of the admin program: no hint in our units). FIRST
RUNS, Windows, the owner: the server lists 24 books (18.3 GB) and
listens; Find hears it; the admin token; folders and free space; the
server's folders walked; Activate from the admin program (HTTPS to the
link site works from FPC 3.2.2 on his machine); Join my account (the code,
the site's "Yes, add it"); Pair through my account - the server logged
"paired by a ticket of the link site as admin". NOT YET: any reader.
Fixed here: the status bar kept "does not answer" after the server came
back and refused the token; buttons disabled from the timer lost their
captions (Invalidate in UpdateEnabled - a guess).
- Under the IDE's debugger ESocketError, EAdmin and ELinkSite stop the
  program though it handles them: "Ignore this exception type".
- The owner's server .exe was still build 3 through all of this: say which
  build a log is from before reading a fault into it.

Delivery 8: Rename did nothing (the owner, 14:24). The confirmation box
was open while the 2 s poll ran, and the poll put the server's present
name back into the edit box; the handler then read the box. RULE: a
handler reads what the user typed into locals BEFORE it opens a dialog -
the poll goes on underneath every modal box.
- THE APPLE TV DOES NOT PAIR ITSELF (I said it did - wrong): only the Vega
  reader does (the protocol's 6a). The Apple TV, iPad, phones, Android TV
  and the desktop reader show a code that BookManager types. So this
  server pairs none of them yet: it must hear a reader's announcement
  (UDP 47820), POST /pair and /pair/confirm to it, the code typed into
  the admin program. Offered as the next delivery; the owner renamed the
  server first (the TV keeps its token under BookManager's NAME).

Delivery 9: THE SERVER ASKS A READER TO PAIR (server/uReaders.pas, new):
it listens on UDP 47820 for app EpubReader, /admin/status lists them
("readers"), POST /admin/reader/pair and .../confirm make the reader's
/pair and /pair/confirm; the token the READER makes is kept under the
reader's id (TSettings.SetPairing). Both calls carry &id=<server id>:
notes/Link-id-proposal.md is the change proposed to epubunum's protocol
(a reader keeps the token under the id, looks up id first, name second) -
the owner: "That sounds better at least". The admin program's Devices tab
has the readers list, Ask it to pair, the code box, Pair. NOT COMPILED,
and it has met no reader. server/bookmanagerd.lpi is NOT in the zip (the
owner's file): uReaders.pas is found by the uses clause; the IDE lists it
in the project only once he adds it.

Delivery 10: BONJOUR FROM THE SERVER ON WINDOWS (server/uBonjour.pas,
new: the port of epubunum's TBonjourAdvert - dnsapi.dll's
DnsServiceRegister, _epubunum._tcp, TXT app / id / v). The Apple TV's log
of 2026-12-02 showed why its panel only waited: ReaderTVOS finds
BookManager by Bonjour ONLY (BonjourFinder.swift; it takes no UDP in and
has NO typed address - I had said it had one: wrong), and it announces
itself by unicast UDP only to a BookManager it found. This server did no
Bonjour, so the TV never saw it and never announced. The server logs
"bonjour: ..." at its start; a rename advertises it again under the new
name. The completion callback runs on a thread Windows made: it touches
no string and writes no log. NOT COMPILED.
- ReaderTVOS, seen in the same log, NOT fixed here (another repo): at
  01:33:41 "bonjour: the browse failed - -65569: DefunctConnection" after
  the app came back from the background, and no browse after it -
  lookAgainIfNothing starts one only while NO name has an address, and
  the old name kept its address. Until that is fixed the TV app is closed
  and opened again (not just brought back) before a test.
- uBonjour.pas is not in the owner's .lpi; found by the uses clause.

Delivery 11: Enter in the reader's code box is the Pair button (the
owner, 15:32). Delivery 10 RAN: the server logged "bonjour: on the network
as ...", the Apple TV (ReaderTVOS 0.0.42) found it, announced itself,
showed its code and PAIRED (server-asks, delivery 9's uReaders), and
listed and covered all 24 books from this server - the first reader, and
/books and the cover reads of /book or /slice, proven. Playing a book from
this server is NOT yet seen.
- Seen on the TV, ReaderTVOS's to fix, not this repo's: its wait text
  says "open its reader tab" (this server has none - the Devices tab of
  the admin program is the place); and every book twice, once available
  and once not - it keeps the closed Delphi BookManager's list ("1
  BookManager list(s) kept from before, 24 book(s)") beside this
  server's, the same files under two BookManagers.

Delivery 12: THE FIRST LINUX COMPILE (a Pi 5, Debian 13 trixie, aarch64,
FPC 3.2.2+dfsg-46 from apt: fpc -Fu../common bookmanagerd.lpr).
uLibrary.pas: fpStatFS is in unit Unix, not BaseUnix (TStatFS is in
BaseUnix). Units after uLibrary (uAnnounce, uBonjour, uActivate, uReaders,
uServer) and the .lpr have NOT met the Linux compiler yet. Trixie has
OpenSSL 3 only: the link site from FPC 3.2.2 there is expected to fail -
not seen yet.

Delivery 13: Delivery 12 RAN on the Pi: a clean compile (no hint), the
server serves, the admin program on Windows manages it (folder, free
space, folder browser). FAULT: stopped and started again within a minute
the server took 47822, not 47821 - and the Avahi file made just before
says 47821, so an Apple TV would ask the wrong port. uNet.PortFree bound
its test socket without SO_REUSEADDR, so the stopped server's closing
connections (the admin program asks every 2 s) kept the port "taken";
fphttpserver itself sets ReuseAddress on Unix (its SetupSocket), so the
real bind would have worked. PortFree now sets it too, on Unix only.
Read in FPC 3.2.2's source, NOT seen on the Pi: `ss -ltn` was not asked
for - if 47822 comes again, ask for it before another guess.
- The Avahi file holds the port and the name as they were when it was
  printed: after a rename or a --port it is printed again.

Delivery 14: the admin program's Server tab was misleading (the owner,
16:05, a screenshot of the Pi's server with no account): the box "Your
account at link.epubunum.com" said "This program is in your account."
with the SERVER's Activate row inside the same box. Now two boxes: "THIS
PROGRAM and your account ..." (Join, the code) and "THE SERVER and your
account" (its own state in words; the key box and Activate only while the
server is in no account). I took that to be what he meant - he did not
say. The key box's hint was ABCD-EFGH-JKMN, which read as a key typed in:
now "the key, as XXXX-XXXX-XXXX". NOT COMPILED; the .lfm was edited by
hand (a new TGroupBox, GroupServerAccount).
- Delivery 13 on the Pi: 47821 at a start minutes after the stop - the
  quick stop-and-start that proves PortFree is not seen yet.

Delivery 15: THE PI IS DONE BUT FOR THIS. On the Pi (build 13) the Apple
TV found the server through the Avahi file, paired by its code, listed,
opened and PLAYED a book (/slice of 511 MB, from the word it was left
at) - serving is proven on Linux. The TV's log also proved delivery 13's
fault: "gave no address in 5 s" for the four minutes the server sat on
47822 under an Avahi file saying 47821.
- OpenSSL: Activate on the Pi gave "Could not initialize OpenSSL
  library". FPC 3.2.2's openssl.pas tries libssl.so, .so.1.1 and older
  (var DLLVersions, 19 names), never .so.3. After `apt install
  libssl-dev` (which brings plain libssl.so) the server logged "link
  site: joined the account": FPC 3.2.2 WORKS with OpenSSL 3.5 once it is
  loaded. uLinkSite.pas now puts '.3' in the list's last place at start
  (Unix only), so no development package is needed - NOT COMPILED, and
  on his Pi libssl.so is there now, so only a machine without libssl-dev
  proves it.
- The Pi has two addresses (.128 the server reports, .130 Avahi gave the
  TV): Ethernet and Wi-Fi, probably. It works.
- Still open on the Pi: the systemd service; Bonjour from the server
  itself in place of the Avahi file.

Delivery 16: notes/quirks-pi5.md (the owner asked): the Pi 5 from the
build to the Apple TV playing, each fault of 2026-12-02 and its cure,
"seen" or "not seen" said of each. No code but the build number. Keep it
up when the Pi shows something new (the service, build 15 without
libssl-dev, the quick stop-and-start).

Delivery 17: the session handover above. No code but the build number.

Delivery 18: the handover brought up to the end of the day (three
kinds of reader paired; the question of readers paired through the link
site). No code but the build number.

Delivery 19: notes/code-only.md (the owner: "write that up") - the
proposal of readers paired through the link site by one code. A note
only; no code but the build number.
Delivery 20: every answer carries "Connection: close" (server/uServer.pas
HandleRequest, one line; common/uVersion.pas 20). NOT COMPILED.
- WHY (epubunum's session 28, 2026-12-03): the desktop reader (FFmpeg
  8.1 by TFFMpegAPI) could not play a book streamed from the Pi - text
  yes, sound "Invalid data found when processing input" 4.1 s after each
  Play. The owner's `ffprobe -v trace` of the /slice address shows it:
  the first answer (Range: bytes=0-) is right; to seek to the moov at
  the end FFmpeg "soft-seeks ... by draining 242375801 remaining
  byte(s)" - it READS THE REST of the answer to ask again ON THE SAME
  CONNECTION - and gets "Error reading HTTP response: End of file",
  because fphttpserver closed it. An HTTP/1.1 answer without "Connection:
  close" says the connection stays; FPC 3.2.2's fphttpserver never keeps
  one. curl's answers were right throughout (0-99 and 242000000-: 206,
  Content-Range, Accept-Ranges) and the server's log has no error.
- The Apple TV, Vega and the Android readers never showed it: they ask
  for ranges they read to the end, or open a connection a call.
- NOT KNOWN UNTIL IT RUNS: that FFmpeg 8.1 then opens a new connection
  for each seek (its `willclose`, set by this header - read in its
  source from memory, not tried: only FFmpeg 6.1 was at hand, which
  never reuses); that SetCustomHeader('Connection', ...) is sent by FPC
  3.2.2 as the two Range headers are. TO SEE: the ffprobe command again
  - "header='Connection: close'" in each answer, no "Soft-seeking", the
  book's duration printed; then the desktop reader plays at the first
  Play.
- THE PI RUNS BUILD 13 (its log's first line): this build there brings
  deliveries 14 - 19 with it (15's OpenSSL name, never compiled).
- If a later FPC keeps connections (fphttpserver's KeepConnections, FPC
  3.3.1): the header still makes each one end, which is right for
  answers this long; think again before taking it out.
- epubunum's notes/Link-protocol.md says the same of every server of the
  link (its zip 567).

Delivery 21: the NICKNAME readers show the server by. NOT COMPILED.
Files: server/uSettings.pas, server/uServer.pas, server/uAnnounce.pas,
admin/uAdminMain.pas + .lfm, README.md, notes/quirks-pi5.md,
common/uVersion.pas (21), CLAUDE.md.
- WHY (epubunum's session 30, 2026-12-04 21:52 - 22:07, the owner): "it
  would be better if you could name the server(s) ... both BookManager
  and the headless fpc server" / "There is no need to rename a server.
  This is only the displayed name, it's nickname which need have no
  internal relation to anything ... The server should just advertise
  itself as AKA e.g. "Bedroom server". This nickname can default to the
  current default but be changed by the user" / "This then allows the
  server to have a friendly name when shown to the user".
- Settings "nick" (TSettings.Nick / SetNick - '' = none); announced and
  in /info as "nick" only when set; the admin state has "nick" always;
  /admin/config takes {"nick": ...} ('' takes it away), logged.
- The admin program: "The name readers see" is now "Shown to readers
  as", its button Set (was Rename): it sends the NICK - no question, no
  pairing lost; the box shows the nick, else the name. The server's NAME
  can no longer be changed from the admin program (the "name" key of
  /admin/config still works - kept for an older admin).
- Readers: epubunum 0.0.650's Delphi reader shows a server by its nick
  (uLink's TLinkPeer.Nick / LinkPeerShown); ReaderTVOS and ReaderVega
  still show the name (OWED in their repositories) - a nick changes
  nothing for them.

Delivery 22 (on top of 21): `--nick NAME` and `--no-nick` on the command
line. NOT COMPILED. Files: server/bookmanagerd.lpr, README.md,
common/uVersion.pas (22), CLAUDE.md.
- The owner 22:33: "why is there no command like setting?" - delivery 21
  set the nick from the admin program only. Now: --nick NAME (a name
  needed), --no-nick; --help lists them before --name (which now says to
  use --nick); --show prints "shown as". Like every option that changes
  the settings: the server stopped first (README).

Delivery 23 (on top of 22): bookmanagerd as a daemon - no arguments list
the options, --server serves, the command line changes a RUNNING server,
--install-service / --uninstall-service (systemd). NOT COMPILED. Files:
server/bookmanagerd.lpr, server/uControl.pas (new), server/uService.pas
(new), server/uSettings.pas, server/uServer.pas, server/bookmanagerd.service,
README.md, notes/quirks-pi5.md, common/uVersion.pas (23), CLAUDE.md.
- The owner (2026-12-04 22:42): "I would like to deamonize the fpc server
  now. Once converted to a demon bookmanagerd with no arguments should
  display a list of options available for configuration one of which
  should be --server which will start daemon-mode. It should be possible
  to use further config switches to alter the configuration of a running
  daemon. There should also be system-friendly server auto-start as found
  with most server applications".
- NO ARGUMENTS: Usage (was: serve). --server: serves (refused when one
  runs here already - RunningPort; and alone, with --config). The unit
  file's ExecStart got --server. THE SYSTEMD UNIT FILES IN USE (by hand)
  MUST GET --server TOO - or they print the options and end, restarted
  every 5 s.
- A RUNNING SERVER CHANGED: settings "localToken" (TSettings.LocalToken /
  EnsureLocalToken at --server; FindToken -> a pairing LOCAL_CONTROL_ID,
  role admin, "the command line"; uServer.HandleRequest takes it from a
  loopback address only - IsLoopback). uControl: RunningPort (/info on
  127.0.0.1, the settings' port to +9, the same id), ControlCall (the
  token, 5 s, 30 s for activation; the server's words as EControl). The
  command line: folders / name / nick / codePairing / port ->
  POST /admin/config (port: new - from the next start); --admin-token /
  --no-admin-token -> POST /admin/token?new=1|0 (new); --activate ->
  /admin/site/activate&label= (label: new). --show / --status ask
  /admin/status (ShowLive). Not running: the file, as before ("kept for
  its next start"). New option: --code-pairing on|off.
- --install-service [--user NAME] (Linux, root, systemd): /etc/systemd/
  system/bookmanagerd.service - this program (/proc/self/exe) --server
  [--config], User = NAME or SUDO_USER (never root), Restart=on-failure,
  ProtectSystem=full, NoNewPrivileges; daemon-reload, enable --now.
  --uninstall-service: disable --now, the unit removed, daemon-reload.
  Done BEFORE any settings are read (root's are not the server's). Not
  Windows / macOS (says so). No fork / pid file: systemd keeps it
  (Type=simple; its log to the journal - uLog writes to stdout).
- A change asked as ANOTHER user than the running server's (another
  bookmanagerd - "headless" - with another id answers here: OtherPort):
  refused, naming the service's user (uService.ServiceUser reads the
  unit's User=) - not the file of the wrong user changed.
- NOT KNOWN until built and run: FPC 3.2.2's RunCommand / TFPHTTPClient /
  fpReadLink (unit Unix) as used; --install-service on the Pi; a change to
  the running server.

Delivery 24 (on top of 23): the eleven findings of a code review (the
owner, 2026-12-05: "code review", then "fix 1-11"). NOT COMPILED - on
either system. Files: common/uLinkCommon.pas, common/uLinkSite.pas,
common/uNet.pas, common/uVersion.pas (24), server/uActivate.pas,
server/uLibrary.pas, server/uReaders.pas, server/uServer.pas,
server/uSettings.pas, server/bookmanagerd.lpr, README.md,
notes/Admin-protocol.md, notes/quirks-pi5.md, CLAUDE.md.
1. THE LINK SITE'S CERTIFICATE IS CHECKED (uLinkSite.SitePost). FPC
   3.2.2 checks none, and /pair/ticket takes the role admin from the
   site's answer. Windows: WinHTTP (declared here, winhttp.dll) in place
   of fphttpclient + OpenSSL - the DLLs beside the programs are no
   longer used. Unix: TSiteSocket (a TOpenSSLSocketHandler given to the
   client by OnGetSocketHandler) checks after the handshake, before the
   request: X509_verify_cert with the default paths, X509_check_host -
   looked up by name in openssl's SSLLibHandle / SSLUtilHandle.
   THE RISKIEST CHANGE HERE; see "not known" below.
2. Settings: one rename in place of delete-then-rename (Unix rename,
   Windows MoveFileExW); a .tmp left beside no file is taken at start.
10. ... and the temp file is made 0600 and fsync'd, not chmod'ed after.
3. JInt never raises (a float that does not fit gave EInvalidOp on x86
   and ended TReaders' thread - one datagram); the thread's loop has its
   own try / except; ListenForPeers uses ParseAnnouncement.
4. A reader's code goes only to the host and port it was asked at
   (TReaders.FAsked, 5 minutes); an id heard from another address while
   the first is heard is not taken; goodbyes only from that address; 64
   readers at most; a reader's token of 16 characters at least.
5. TLibrary.Totals no longer looks through the folders unless there is
   no list; a list older than 60 s is made again in a thread
   (TRefreshThread). A look the folders were set under is not kept
   (FGeneration).
6. bookmanagerd.lpr: uService.ServiceUser was hidden by the program's
   own variable ServiceUser.
7. AskClaimed takes "no account" only from the site's 401 / 403.
8. /pair/ticket: a ticket not 64 long is not counted; refused tickets
   are counted by address (5 a minute) and for all (30). The code: the
   doubling is forgotten an hour after a wait ended; a CHANGE of
   codePairing ends the code and the wait (the owner's way out, logged
   when a wait begins); /pair/confirm is 403 while it is off.
9. Unix: tokens and codes from /dev/urandom (off Linux CreateGUID may be
   Random's). Windows as before.
11. Tidy is uLinkCommon's and is used on announcements; /admin/ takes
   the token from X-Link-Token only. NOT changed: /book with an offset
   past the end still answers from 0 (X-Link-Offset says so) - that is
   the link as the Delphi BookManager speaks it, and a change to it is
   epubunum's to make first.
- NOT KNOWN until built and run - ask for the compiler's messages first:
  - Unix, uLinkSite: that FPC 3.2.2 has, as written, TFPHTTPClient's
    OnGetSocketHandler (Sender; const UseSSL: Boolean; out AHandler:
    TSocketHandler), TOpenSSLSocketHandler.Connect to override and its
    SSL property with TSSL.SSL, and openssl's SSLLibHandle /
    SSLUtilHandle in its interface - all from memory. And that a
    handler's Connect answering False raises in the client (if it did
    not, SitePost still refuses the answer - Gate.Checked).
  - Windows: the WinHTTP declarations (written from the C headers).
  - TFileStream.Create(name, fmCreate, &600) and fpFsync as used.
  - TO SEE: Activate, or "Pair through my account", works as before on
    both systems; with "siteUrl" set to https://self-signed.badssl.com
    or https://wrong.host.badssl.com the call says "the link site was
    not trusted: ...".
- THE PI RUNS BUILD 13 still, as far as known: this brings 14 - 23 too.

Delivery 25 (on top of 24): THE FIRST COMPILE OF 24, the Pi (the owner,
2026-12-05 00:46, FPC 3.2.2+dfsg-46 aarch64): uVersion, uLinkCommon,
uLinkSite and uNet COMPILED - so on Linux the names 24 took from memory
for the certificate check are there (OnGetSocketHandler,
TOpenSSLSocketHandler.Connect, SSL.SSL, SSLLibHandle / SSLUtilHandle).
Then uSettings.pas(405,7) "Identifier not found fpFsync": BaseUnix has
none. Now the C library's fsync, declared in the unit (SettingsSync,
external 'c' - the program links it already, by cthreads). Files:
server/uSettings.pas, common/uVersion.pas (25), CLAUDE.md.
- NOT COMPILED YET: the rest of uSettings, uLibrary, uAnnounce, uBonjour,
  uActivate, uReaders, uServer, uControl, uService, the .lpr - and all of
  it on Windows (WinHTTP, MoveFileExW). Nothing of 24 has RUN.

Delivery 26 (on top of 25): LINK 2 - epubunum's notes/Link-protocol.md
12a - 12c in bookmanagerd. NOT COMPILED. Files: common/uSha256.pas (new),
common/uLinkCommon.pas, common/uLinkSite.pas, server/uSettings.pas,
server/uServer.pas, server/linktest.lpr (new), README.md,
common/uVersion.pas (26), CLAUDE.md.
- WHY (epubunum's session of 2026-12-06): its Delphi reader of 0.0.690 on
  refuses a BookManager of link 1 (the owner's choice, 12d: "Refuse it
  now") - the Pi's books have been faint since; 692 signs every call,
  695 pairs by ticket without a token. The owner: "next" (16:31).
- common/uSha256.pas: SHA-256 (FIPS 180-4) and HMAC-SHA256 (RFC 2104)
  written out - FPC 3.2.2's hash package has HMAC for MD5 and SHA-1 only.
  Every sum cast back to LongWord ({$Q-}{$R-}). Its logic was checked
  here by a line-for-line Python port against Python's hashlib (lengths
  0, 3, 55, 56, 64, 119, 1000 - the padding's edges); the Pascal itself
  is NOT compiled. Sha256SelfTest: FIPS's "", "abc" and two-block
  vectors, RFC 4231 cases 2 and 6.
- uLinkCommon: LINK_VERSION 2; LINK_SESSION_LASTS 600 / _PER_CLIENT 4 /
  _NONCES_MAX 100000; LinkIsNonce, LinkHmac, LinkServerProof,
  LinkUnescape, LinkCallProof, LinkSliceProof, LinkTicketToken,
  LinkPairedProof - each as epubunum's uLink writes it; LinkSelfTest
  (uSha256's, then the protocol note's 12a and 12c test vectors).
- uServer: at its creation LinkSelfTest (logged: "link: speaks link 2
  ..." or "LINK 2 IS OFF - ..."; off = /info says link 1, no proofs, no
  sessions). /info?client=ID&nonce=N: "paired" by the ID's token
  (TSettings.TokenOfId - by id, never a name), "proof" bound to the
  address the call came in on (ConnectionAddress: the connection's
  socket's LocalAddress), "session" + "lasts". A call with X-Link-Session
  or a /slice with &session=: CallToken - the session the id's, the proof
  (the target = ARequest.URL un-escaped; a slice's path / offset / length
  as QueryValue gives them), the nonce not used before - stands for the
  pairing's token, so every check after it is as before; 401 "session
  gone" / "not paired" / "used again". /admin/ never by a session.
  /pair/ticket with &nonce=: the token made from the site's secret
  (check.php's "secret" - uLinkSite TLinkSiteInstall.Secret), kept under
  the install id the site names (SetPairing), "proof" answered, NO token;
  no secret -> 403 "the link site gave no secret ... needs updating".
  Without nonce (the admin program, the TV readers): as before.
- NOT KNOWN until built and run - ask for the compiler's messages first:
  - FPC 3.2.2's TFPHTTPConnectionRequest.Connection, TFPHTTPConnection.
    Socket and TSocketStream.LocalAddress (TSockAddr; NetAddrToStr, NToHs
    from unit sockets) - all from memory. If one is missing, /info gives
    no proof (ConnectionAddress '') and the reader says "could not be
    checked".
  - That ARequest.URL is the request line's target as sent (path and
    query) - uServer already splits the query off it.
  - That FPC's LongWord sums wrap as cast: linktest says.
- TO SEE, in this order (the Pi: `cd fpcBookManager/server`, `git pull`):
  1. `fpc -Fu../common linktest.lpr && ./linktest` - four hashes and
     "all right - link 2 can be spoken here";
  2. `fpc -Fu../common bookmanagerd.lpr`, then `sudo systemctl restart
     bookmanagerd`; `journalctl -u bookmanagerd --since today --no-pager`:
     "link: speaks link 2 - pairings proved, calls signed";
  3. the Steam reader (epubunum 0.0.695): it signed out of the link site
     at 16:23 and forgot the Pi's pairing - it pairs again by ticket by
     itself (it tried at 16:24:22 and was told "link 1"; it tries again 5
     minutes after that, or at once when the reader is started again):
     the Pi's log "pairing: EpubReader ... paired by a ticket of the link
     site as reader (link 2 - no token sent)"; the reader's "proved our
     pairing (link 2)" for a60fad02...; the Pi's 20 books listed, one
     opened and played.
- EPUBUNUM'S NOTES OWED (one EpubUnum zip, later - one repository's zips
  at a time): notes/Link-protocol.md 12's "WHAT IS BUILT" - bookmanagerd
  speaks 12a - 12c since fpcBookManager 26; book-server.md 4.21 (the test
  of both servers) still open.
- ANNOUNCEMENTS say link 2 even when the self-test failed (uAnnounce
  takes the constant): readers go by /info's "link", which says 1 then.

- SEEN WORKING 2026-12-06 16:54 (the owner, after building it on the
  Pi: "Everything works") - linktest, the server's link 2, the Steam
  reader (epubunum 0.0.695) paired again by ticket and reading the Pi's
  books. So FPC 3.2.2 has every name 26 took from memory
  (TFPHTTPConnectionRequest.Connection, Socket.LocalAddress ...), and its
  LongWord sums wrap as written.

Delivery 27 (on top of 26): 26 recorded as seen working. No code but the
build number. Files: CLAUDE.md, common/uVersion.pas (27).
- The owner asked (16:39) whether the server would run on a Raspberry Pi
  Zero 2 W - told: yes as far as can be said without trying (64-bit
  Raspberry Pi OS Lite, the same FPC 3.2.2 and build; 512 MB is enough);
  its limits are 2.4 GHz Wi-Fi only (a whole-book copy for a reader
  takes minutes, streaming is fine) and one USB 2.0 OTG port for a
  drive. Not tried.

Delivery 28 (on top of 27): the findings of a code review (2026-12-07,
the owner: "y" to fixing them all). NOT COMPILED - there was no Free
Pascal where it was written; every FPC name below was read in FPC
3.2.2's own source (release_3_2_2), not from memory, but nothing ran.
Files: admin/uAdminClient.pas, admin/uAdminMain.pas, common/uLinkCommon.pas,
common/uLinkSite.pas, server/uServer.pas, server/uLibrary.pas,
server/uSettings.pas, server/uActivate.pas, server/uControl.pas,
server/bookmanagerd.lpr, notes/Admin-protocol.md, README.md,
common/uVersion.pas (28), CLAUDE.md.
- THE ADMIN PROGRAM SPEAKS LINK 2 (the review's worst two, together: a
  device that announced the server's id was sent the admin program's
  token - and its ticket, which /pair/ticket WITHOUT a nonce turned into
  an admin pairing for whoever passed it on). uAdminClient: Prove
  (/info?client=&nonce=, the proof checked against the address CALLED -
  a typed name is resolved first, ResolveIPv4, unit resolve), every call
  signed with the session (a "session gone" proved again and repeated
  once), PairTicket (the ticket with a nonce, TLinkSite.Ticket's new
  secret, the proof checked, K made here), Adopt (the admin token
  PROVED, never sent - POST /admin/adopt, new). It sends nothing at all
  to a server that is not headless, link 2 and build 28 or later
  (ADMIN_SERVER_BUILD), or whose proof is wrong: the Server tab says why.
  A token kept by an earlier build: a ticket's is proved as it is (the
  server holds it under the program's id); the admin token typed in
  before is taken over by Adopt the first time (TryAdmin), and the
  pairing it gives kept in its place.
- uServer: /admin/ calls may be signed with a session (26 refused it);
  /admin/adopt (anybody: the proof of the admin token; K from the admin
  token at both ends, "how" "admin token"); a BookManagerAdmin ticket
  WITHOUT a nonce is 403 - a reader's still gets its token (12d, the TV
  readers). Sessions /info gave but no call used count apart
  (SESSIONS_PENDING): anybody's /info no longer pushes out a reader's
  session. A nonce is looked for and kept in ONE lock (SessionUse - two
  copies of a call at once both passed). Tickets are counted before
  check.php is asked, and taken back when good. The 500's clean-up freed
  the content stream twice (fphttpserver's setter frees it too).
  TBookHttp / TBookConnection: a body over 1 MB refused before it is
  read (fphttpserver allocated Content-Length, up to 2 GB), 30 s
  SO_RCVTIMEO (reading only - a paused player holds its answer).
  /info?control=N, from 127.0.0.1 only: the command line's proof.
- uControl: RunningPort sends the command line's token only to a server
  that answered /info's "control" (bound to its port - a program on
  another port cannot relay it): -1 otherwise, and the command line says
  so (NOT_PROVED) - also when the server running is a build before 28.
- uLibrary: a link below a book folder is neither listed nor served
  (MayGet: NoLinkBelow, every part of the path; the folder itself may be
  one). FPC's FindFirst on Unix stat()s unless faSymLink is ASKED FOR
  (rtl/unix/sysutils.pp FindGetFileInfo), so the walk's "a link to a
  folder is not followed" never worked on Linux: FIND_ALL asks for it.
  Windows: a reparse point is a link only by its tag (junction, symlink,
  WSL) - OneDrive's files and folders are reparse points too.
- uLinkCommon: Tidy cuts at a character, not in one (80 bytes was half
  a Japanese or Russian character - invalid UTF-8 in the announcements,
  which Swift's JSON refuses whole). LinkAdminProof, LinkAdminToken,
  LinkControlProof.
- uSettings: FlushFileBuffers on Windows before the rename (as fsync on
  Unix). uActivate: one activation at a time.
- uAdminMain: BookManagerAdmin.ini and its folder its owner's only on
  Unix (0600 / 0700; it holds the program's site key).
- BEHAVIOUR THAT CHANGES - TELL THE OWNER:
  - Both programs go out together: the admin program 28 sends nothing to
    a server before 28 ("Update the server"); the admin program before
    28 cannot pair by ticket with a server of 28 (its typed admin token
    still works: link 1's X-Link-Token is still taken).
  - Linux: books reached through a LINKED SUB FOLDER (Books/usb ->
    /media/usb) are no longer listed or served - add the link's target,
    or the link itself, as a book folder of its own.
  - bookmanagerd --nick ... with a server before 28 running: refused
    (NOT_PROVED) - restart the service first.
- NOT KNOWN until built (ask for the compiler's messages first):
  TFPHTTPConnection.ReadRequestContent / SetupSocket and
  TFPCustomHttpServer.CreateConnection are protected virtual in 3.2.2's
  source - the overrides are as declared there; fpSetSockOpt on
  Socket.Handle (ssockets does the same); TSearchRec.FindData.dwReserved0
  on Windows; units sockets and resolve in the LCL program (in_addr,
  StrToNetAddr, THostResolver.NameLookup / AddressAsString).
- TO SEE, in this order:
  1. The Pi: `git pull`, `fpc -Fu../common bookmanagerd.lpr`, `sudo
     systemctl restart bookmanagerd`, then as its user `bookmanagerd
     --status` - "running yes" means the control proof worked.
  2. The admin program (Windows, 28) on the Pi: "This program may manage
     the server". Devices tab: its own pairing, "how" ticket or "admin
     token". The Pi's log has no "came without a nonce".
  3. A reader plays a book from the Pi (TBookConnection under /slice).
  4. On the Pi: `ln -s ~/.config/bookmanagerd/bookmanagerd.json
     ~/Books/x.epub` (any book folder) - not in the list, /book of it
     404; then `rm ~/Books/x.epub`.
- LEFT AS THEY WERE (protocol, epubunum's to decide): a link 1 reader's
  ticket still answers its token without a nonce (until link 1 can be
  turned off, 12d); LinkUnescape makes `a%26b` and `a&b` sign the same;
  a /slice address has no nonce and keeps its session alive; /book with
  an offset past the end answers from 0; header lines of any length and
  any number of connections (fphttpserver's own ReadString).

Delivery 29 (on top of 28): the findings of a third code review
(2026-12-07, the owner: "Code Review", then "fix all"). NOT COMPILED -
there was no Free Pascal where it was written, and 28 under it is not
compiled either. Every FPC name below was read in FPC 3.2.2's own source
(release_3_2_2); nothing ran. Files: admin/uAdminClient.pas,
admin/uAdminMain.pas, common/uLinkCommon.pas, common/uLinkSite.pas,
server/bookmanagerd.lpr, server/uActivate.pas, server/uBonjour.pas,
server/uControl.pas, server/uLibrary.pas, server/uLog.pas,
server/uReaders.pas, server/uServer.pas, server/uSettings.pas,
notes/Admin-protocol.md, README.md, common/uVersion.pas (29), CLAUDE.md.
- A FORM WITH FILES FILLED THE TEMP FOLDER, for anybody: fphttpserver
  takes a body apart before OnRequest (httpdefs InitPostVars) and writes
  each file of a multipart body to GetTempDir; nothing in 3.2.2 deletes
  it (TRequest.DeleteTempUploadedFiles is protected and never called).
  TBookConnection.ReadRequestContent refuses "multipart/" before a byte
  is read; uServer.DropUploads deletes by Files[I].LocalFileName should
  one come in all the same.
- uActivate: a 409 of register.php no longer makes a new id by itself
  (NewId drops every pairing; a first activation whose answer was lost
  was enough). EActivateNeedsNewId -> /admin/site/activate answers 409;
  again with &newid=1 (the admin program asks; --activate KEY --new-id).
- THE COMMAND LINE LOST THE RUNNING SERVER AFTER --port: the first port
  is saved at once, the server stays on the old one, RunningPort looked
  from the new one, said "not running" and changed the file behind the
  server's back. Settings "listening" (TSettings.Listening / SetListening,
  set by Serve): uControl.PortsToTry looks there first. It is only where
  to look - the control proof still decides.
- bookmanagerd.lpr: SIGPIPE ignored (Unix). fphttpserver sets
  MSG_NOSIGNAL on Linux and FreeBSD only, fphttpclient and OpenSSL
  nowhere; systemd ignores it for its services, a server started by hand
  (and every macOS one) had nobody.
- uLinkCommon: TCappedStream (an answer is read to ANSWER_MOST - 4 MB -
  or ANSWER_MOST_STRANGER - 64 kB, a reader's - and no further: uReaders,
  uAdminClient, uControl, uLinkSite on Unix); ParseJsonObject refuses a
  text nested deeper than JSON_DEPTH_MOST (fpjson's parser calls itself a
  level, no limit); Windows secrets from BCryptGenRandom (was a GUID);
  ParseByteRange's "-N" checked before it is subtracted; LinkBodyDigest.
- A SIGNED /admin/ CALL NAMES ITS BODY IN ITS ADDRESS (body=<SHA-256>):
  the proof signs the address only. uAdminClient.Call adds it,
  uServer.HandleRequest checks it (TCall.Signed), 400 when it is not
  there or not the body's.
- The admin program: prNotPaired no longer deletes the kept token (it is
  the word of whatever answers, before any proof); a kept token is
  offered as an admin token ONCE and only when it is not marked a
  pairing's ([Link2] in the .ini, written by KeepToken); Call has a
  timeout - ADMIN_TIMEOUT_READER 12 s (the server gives a reader 5 + 5),
  ADMIN_TIMEOUT_SITE 60 s (activation, a ticket's check).
- uLibrary: MayGet gives the path it checked and uServer opens THAT one
  (ExpandFileName takes "~", a backslash and ".." apart; the raw path
  was opened); a name that begins with a dot is neither listed nor served
  (NoHiddenBelow); TRefreshThread and uActivate's TClaimThread no longer
  Start inside their constructor (FreeOnTerminate, then Create(False):
  3.2.2 starts a thread from AfterConstruction).
- uSettings: every change is taken back when it cannot be written
  (State / SaveOrUndo); ReaderMayTake - a reader's pairing (/pair/confirm
  with a caller's client=, uReaders with an announced id) is never kept
  under an id that is paired as admin, nor under ADMIN_TOKEN_ID /
  LOCAL_CONTROL_ID.
- uLog: the console is written by a thread of its own (TLogWriter; a
  console that takes nothing held every thread that logged - LogFlush
  before the program ends); LogStranger, 20 lines a minute for what
  callers without a pairing cause (/pair logs a line a CODE, not a call).
- uBonjour: the destructor waits for BOTH of Windows' answers (Came >= 2)
  before it frees what they touch. uServer: /admin/token wants new=1 or
  new=0 (400 else); "port" by JInt. --show / --status / --avahi make no
  settings file where there is none.
- BEHAVIOUR THAT CHANGES - TELL THE OWNER:
  - Both programs go out together again: a server of 29 refuses a
    settings change (POST /admin/config) of an admin program of 28 - 400,
    "update the admin program". The admin program 29 works with a server
    of 28.
  - Books in a folder whose name begins with a dot (below a book folder)
    are no longer listed or served.
  - --activate on a server whose id the site knows and whose key is lost
    now STOPS and says --new-id; it used to go on and drop the pairings.
  - /pair is logged once a code, not once a call; the lines strangers
    cause stop at 20 a minute (one line says so).
- NOT KNOWN until built (ask for the compiler's messages first - and 28's
  list above is still open, this is on top of it):
  - `fpSignal(SIGPIPE, SignalHandler(SIG_IGN))` as written (the RTL's own
    unix.pp casts SigActionHandler(SIG_IGN); the same idiom).
  - The BCryptGenRandom declaration (from the C header; bcrypt.dll,
    Windows 7 and later) - both programs import it on Windows now: if it
    is wrong, neither starts.
  - TCappedStream.Write's override (TMemoryStream.Write(const Buffer;
    Count: LongInt): LongInt - read in classesh.inc), and that
    TFPHTTPClient writes its answer through it.
  - EActivateNeedsNewId = class(ELinkSite) made with ELinkSite's
    constructor; uActivate now uses uLinkSite in its interface.
  - ARequest.Files[I].LocalFileName, ARequest.ContentType (httpdefs,
    public there).
  - uLog's writer: RTLEventCreate / RTLEventWaitFor(event, 500) /
    RTLEventSetEvent, and a thread made at the first line.
  - TIntegerDynArray (unit Types) in uControl.
- TO SEE, in this order (after 28's own list):
  1. The Pi: `git pull`, `fpc -Fu../common bookmanagerd.lpr`, restart;
     the log comes as before (the writer); `bookmanagerd --port 47900`,
     then `bookmanagerd --status` - "running yes" on the OLD port.
  2. `curl -F f=@/etc/hostname http://<pi>:47821/x` - no answer (the
     connection closed), and no new file in /tmp.
  3. The admin program (29) on the Pi: a folder added, the nick set (the
     signed body); Pair through my account and a reader paired by its
     code, as before.
  4. A book folder with `._x.epub` or `.hidden/y.epub` in it: neither in
     the count.
- OFFERED, not done: a GitHub Actions job that builds both programs and
  runs linktest at every push - it would end "NOT COMPILED" for good.

Delivery 30 (on top of 29): what epubunum's comparison of the two servers
left owed here (its notes/book-server.md 4.31 and 4.32; the owner
2026-12-08: "next"). BUILT AND TESTED - the owner pushed it as delivered
(b112a72) and said 03:35 "fpc is built and tested - it's fine"; the
lines below are as they were written before that. Files: common/uLinkCommon.pas,
common/uNet.pas, common/uVersion.pas, server/uServer.pas,
notes/Link-id-proposal.md, CLAUDE.md.
- 29 IS BUILT: the owner 2026-12-07 "built", and pushed it as it was
  delivered (19cbe2a); "fpc is on Pi5". WHAT RAN after the build, and
  whether the admin program was built too, he has not said - 29's TO SEE
  list above is still open.
- /pair AND /pair/confirm READ `id` (Link-protocol 5, epubunum's zip 697:
  client=NAME&id=ID - what the Delphi programs send): the pairing was
  kept under the NAME, and link 2's /info?client=ID found none.
  uLinkCommon.LinkIsId (a UUID, with or without its four '-'; anything
  else is no id). uServer: FPairHasId; the pairing is kept under the
  first of - id= of /pair/confirm, its client= when that is an id (a
  reader's, 6a), the id /pair was given, client= of /pair/confirm,
  /pair's. (epubunum's own server takes /pair's id only.) With an id,
  client= is the NAME shown and logged. ReaderMayTake checks what it is
  kept under, as before. A pairing made BEFORE under a program's name
  stays in the list until the owner takes it out.
- UDP 47820 ON A MAC: uNet.SharePort - SO_REUSEADDR as before and, under
  `darwin`, SO_REUSEPORT (read in FPC 3.2.2's
  packages/rtl-extra/src/darwin/unxsockh.inc: $0200); both sockets that
  bind the port use it (TUdpListener, ListenForPeers). On Linux and
  Windows nothing changes. NOT BUILT FOR macOS: nobody has seen it there.
- OWED TO epubunum's notes (its own zip, after this is built): book-
  server.md 4.31 and 4.32 closed, and Link-protocol.md 5's /pair row
  ("its own /pair does not read it yet").
- NOT KNOWN until built: nothing new of FPC's is used but SO_REUSEPORT
  (darwin only - the Pi's build does not compile that line).
- TO SEE: the Pi: `git pull`, build, restart; the admin program finds it
  and a reader is heard as before (the shared port). Then the Delphi
  reader paired BY THE CODE: the admin program lists it under its id (a
  UUID), not its name, and the reader lists books - or by hand,
  `curl -X POST 'http://<pi>:47821/pair?client=Test&id=<a UUID>'`, the
  code from the admin program, `/pair/confirm?client=Test&id=<the
  UUID>&code=NNNNNN`: the pairing's id is the UUID.

Delivery 31 (on top of 30): NOTES ONLY - this file and the number in
common/uVersion.pas; no code.
- The owner 2026-12-08 03:35: "fpc is built and tested - it's fine /
  Everything to date has been built and tested". 28, 29 AND 30 ARE
  BUILT AND TESTED; their "NOT COMPILED", "NOT KNOWN until built" and
  TO SEE lists above are how each stood when it was written. He had
  been asked for a build again and again through a night of "next"s:
  the rule under "Rules" is the cure.
- epubunum's side is done too (its zips 743 - 754, all built and tested
  by him): its notes/book-server.md 4.22 - 4.32 are closed or decided
  (4.27: no question and no new id in BookManager's window); 4.33 there
  lists what bookmanagerd lacks by design - README's "Not built yet".
  Its Link-protocol.md 5 says bookmanagerd's /pair reads `id`.
- NOT SEEN, because nothing is built for it: macOS (uNet.SharePort's
  SO_REUSEPORT).
- OFFERED, not taken up: a GitHub Actions job that builds both programs
  and runs linktest at every push.

Delivery 32 (on top of 31): BONJOUR FROM THE SERVER ON LINUX - the
Avahi file is no longer needed. The owner 2026-12-08 03:45: "y" to it as
the next step. COMPILED AND RUN in the cloud workspace (x86-64 Ubuntu
24.04, FPC 3.2.2+dfsg-32, avahi-daemon 0.8): clean, no hint; linktest
"all right". NOT on the Pi, not by an Apple TV. Files: server/uBonjour.pas,
server/bookmanagerd.lpr, common/uVersion.pas (32), README.md,
notes/quirks-pi5.md, CLAUDE.md.
- uBonjour, Linux: libavahi-client.so.3 / libavahi-common.so.3 loaded at
  run time (dynlibs - nothing to build against; not there: the log says
  so, --avahi still prints a file). TAvahiWorker, a thread of its own,
  runs Avahi's SIMPLE poll: every Avahi call and callback is on it (so
  the callbacks may log). Same instance name (dots -> '-') and TXT as
  Windows; the constructor waits up to BONJOUR_WAIT_MS for the first
  outcome (FSettled 0/1/2 says who logs it); later outcomes are logged by
  the thread. The rename path of Serve is unchanged (free, make again).
- SEEN in the workspace: found by `avahi-browse -rt _epubunum._tcp` (name,
  port, app / id / v); a rename by `bookmanagerd --name` re-advertised in
  a second; avahi-daemon absent at the start -> "waiting for
  avahi-daemon", advertised when it came; the daemon stopped, and killed
  -9, under a running server -> back in seconds; the goodbye at a stop
  (nothing browsed after); SIGTERM ends in 0.3 s with the daemon up or
  down; the library hidden -> the message, the server serves on.
- AVAHI 0.8'S AVAHI_CLIENT_NO_FAIL waits for a daemon that is not there AT
  THE START only: a daemon that stops fails the client
  (AVAHI_CLIENT_FAILURE, "Daemon connection failed (-23)") - seen. FRenew:
  the thread frees the client (not inside its callback) and makes a new
  one, which waits in CONNECTING.
- A NAME TAKEN: an identical Avahi file is no conflict (Avahi shares the
  same records); a file whose port or version differs takes the name -
  add_service answers AVAHI_ERR_COLLISION (-8). The log says to delete the
  file; tried again every BONJOUR_RETRY_MS (30 s); never another name.
  BUG FOUND AND FIXED BEFORE DELIVERY: FTaken stayed set after the retry's
  add, and every poll turn reset the group - it spun and never reached
  ESTABLISHED. FTaken is cleared before each retry.
- LIBDBUS ABORTS THE PROCESS on a string that is not UTF-8 (seen: "dbus:
  arguments to dbus_message_iter_append_basic() were incorrect ...
  _dbus_check_is_valid_utf8"). CleanUtf8 (every byte outside a
  well-formed character -> '?', controls -> ' ') on the name and the TXT;
  CutUtf8 to 63 bytes at a character, TrimRight. Tested apart (overlong,
  surrogate, past U+10FFFF, cut short, emoji).
- bookmanagerd.lpr: SetMultiByteConversionCodePage(CP_UTF8) and
  SetMultiByteRTLFileSystemCodePage(CP_UTF8) on every system (were
  Windows only). A server started without a UTF-8 locale (LANG unset)
  made every character past ASCII a '?' - in the name sent to Avahi
  (seen); with it, "Bibliotheque du salon" with its accents and a folder
  "Ete a Paris" with its accents (1 book found) both right with LANG unset.
- --avahi's help line: "only where the server cannot advertise itself".
- BEHAVIOUR THAT CHANGES - TELL THE OWNER:
  - The Pi: `sudo rm /etc/avahi/services/epubunum.service` after this
    build. A stale file (another port or version) keeps the server's name
    to itself; an identical one does no harm.
  - Linux servers without a UTF-8 locale now keep non-ASCII names and
    paths as they are (they became '?').
- NOT KNOWN until it runs on the Pi: aarch64 (the same code, the same
  library names on Debian 13 - not seen); whether the Pi has
  libavahi-client3 (the log says); the Apple TV finding the server
  without the file.
- TO SEE: the Pi: `git pull`, `fpc -Fu../common bookmanagerd.lpr`, `sudo
  rm /etc/avahi/services/epubunum.service`, `sudo systemctl restart
  bookmanagerd`; `journalctl -u bookmanagerd --since today --no-pager |
  grep bonjour` - "on the network as ..."; `avahi-browse -rt
  _epubunum._tcp`; the Apple TV app closed and opened (6.4) lists the
  books.

Delivery 33 (on top of 32): 32 SEEN ON THE PI - notes only (this file,
notes/quirks-pi5.md, common/uVersion.pas 33).
- The owner 2026-12-08 04:07, the Pi's journal: "bonjour: on the network
  as "BookManager on pi5._epubunum._tcp.local" on port 47821 (by
  avahi-daemon)" (the line before it, 03:26, was the old build's "only
  Windows is advertised"). So aarch64 Debian 13 has libavahi-client3, and
  the Avahi file was deleted (or matched - no "taken" line).
- His Mac, 04:09: `dns-sd -B _epubunum._tcp` -> "BookManager on pi5" on
  interfaces 7 and 15; `dns-sd -L "BookManager on pi5" _epubunum._tcp` ->
  "can be reached at pi5.local.:47821", app=BookManager
  id=a60fad02-2b10-4f16-afb9-43647bbca0c8 v=0.0.32. That is what an Apple
  reader is given.
- NOT SEEN: a reader by it. The Apple TV is away "for a while"; the iOS
  reader "needs updating in a while" (its repository, not this one).
  When either is back: close the app fully, open it, the server listed.
- `dns-sd -B` / `-L` on the Mac is the check for Bonjour without a reader
  - ask for it first next time.

Delivery 34 (on top of 33): MAC A - bookmanagerd builds, serves and
advertises on macOS. The owner 2026-12-08 04:17: the Mac mini as the
library, "always on start at boot - ideally without login" (= launchd,
delivery C). Plan: A (this), B the link site's HTTPS on macOS, C launchd.
Files: server/uBonjour.pas, server/uService.pas, common/uLinkSite.pas,
common/uLinkCommon.pas, common/uVersion.pas (34), README.md, CLAUDE.md.
- COMPILED for aarch64-darwin and x86_64-darwin up to the assembler (see
  the rule above): bookmanagerd and linktest, no message the Linux build
  has not. NOT LINKED, NOT RUN on a Mac: ask for the build's messages
  first (Homebrew's fpc 3.2.2 and the Xcode tools' linker). Linux built
  and run again: clean, linktest, every Avahi test of 32 as before.
- uBonjour: TAdvertWorker (Linux and macOS: the first outcome, Say, Taken,
  the cleaned name and TXT) under TAvahiWorker (Linux, 32's code) and
  TDnsSdWorker (macOS): DNSServiceRegister / RefSockFD / ProcessResult /
  RefDeallocate from /usr/lib/libSystem.B.dylib, loaded at run time;
  kDNSServiceFlagsNoAutoRename (a taken name said, tried again every 30 s,
  "give this one a name of its own"); the socket select()ed half a second
  at a time; ProcessResult failing = mDNSResponder lost, registered again
  every 5 s; any refusal tried again in 5 s. The port by NtoBE.
  SEEN on Linux through libdns_sd (-dDNSSD_TEST): registered (port 47821
  right, TXT three entries), a rename, the goodbye, the daemon absent at
  the start (-65537 "Unknown", not ServiceNotRunning - so every refusal is
  retried in 5 s) and restarted under it. NOT SEEN: NoAutoRename and a
  taken name (the compatibility library takes no flag).
- uLinkSite on macOS: SitePost raises ELinkSite at once, before OpenSSL is
  touched - FPC 3.2.2's openssl unit loads plain libcrypto.dylib first
  (packages/openssl/src/openssl.pas: LoadLib(Value + DLLVersions[i] +
  '.dylib'), '' first), macOS's stub, which aborts the program (known of
  macOS since 10.15; not seen here). B replaces this.
- uLinkCommon: MachineName falls back to uname's node name without its
  domain (macOS has no /etc/hostname: "Simons-Mac-mini-2"; seen on Linux
  with /etc/hostname moved away); MachineOs "macOS 15.x" from
  SystemVersion.plist.
- uService: off Linux, Result set before the raise, BaseUnix / Unix only
  on Linux, {$warn 5024 off} - the Mac's compile showed 2 warnings and 3
  hints there (Windows' compile probably had the first four too: not
  reported).
- README: macOS building (xcode-select --install, brew install fpc) and
  "On a Mac": --name FIRST beside the Delphi BookManager (both are
  "BookManager on <Mac>"; NoAutoRename leaves one of them unadvertised);
  the next port; macOS 15's Local Network question for Terminal; the
  admin program by the admin token (no ticket without the site).
- THE ADMIN PROGRAM, THE OWNER'S PLAN (2026-12-08 04:17 "I'm starting to
  think that the admin program should control the server (for owner use
  only)"; asked which, he chose ALL FOUR): (1) every setting of the
  command line in the admin program - no Terminal or SSH; (2) stop,
  restart, start at boot from it; (3) managed only by the owner's account
  - no typed admin token; (4) a macOS build of the admin program (Lazarus,
  Cocoa). Not started; after the Mac's A - C, or between - ask. (3)
  changes how a server with no internet is managed (the admin token is
  that way today): ask before taking it away.
- TO SEE (the Mac): `xcode-select --install`, `brew install fpc`, in
  server/ `fpc -Fu../common bookmanagerd.lpr` - the messages if any;
  `./bookmanagerd --name "Mac mini library"`, `--add-folder ~/Books`,
  `--server`: the log's first line "macOS 15...", "bonjour: on the network
  as ... (by mDNSResponder)"; `dns-sd -B _epubunum._tcp` lists it; the
  admin program on it by `--admin-token`; a reader paired by its code.

Delivery 35 (on top of 34): 34 BUILT ON THE MAC - and the one warning it
gave. Files: server/uLibrary.pas, README.md, common/uVersion.pas (35),
CLAUDE.md.
- The owner 2026-12-08 05:08, his Mac mini (aarch64, macOS): bookmanagerd
  34 COMPILED AND LINKED. Free Pascal there is 3.2.4-66940ee6 [2026/11/07]
  from fpcupdeluxe - NOT 3.2.2 (keep the code 3.2.2's: it is the Pi's and
  the floor). His `fpc` is ~/.local/bin/fpc, a script: with no argument
  fpcupdeluxe's fpc as it is, else `fpc -n @<its bin>/fpc.cfg -WM11.0 "$@"`
  (fpcupdeluxe keeps fpc.cfg beside the compiler: without it "Can't find
  unit system"). The clone is on /Volumes/SN770/src/fpcBookManager.
- uLibrary.pas(442,59) Warning: Symbol "Time" is deprecated: "use
  TimeStamp instead" (3.2.4). Rec.TimeStamp now: in 3.2.2 it is
  FileDateToDateTime(Time) on every system (FindDataTimeToDateTime is
  declared nowhere in 3.2.2's RTL - read). What 3.2.4's TimeStamp does on
  Windows, if it declares that function: not read (no 3.2.4 source here).
- Two Notes, Move "marked as inline is not inlined" (uSha256 149,
  uLinkCommon 875): FPC's own, shown because fpcupdeluxe's fpc.cfg shows
  notes; nothing to do.
- ld: "object file ... was built for newer 'macOS' version (11.0) than
  being linked (10.15)" for every object, and "-macosx_version_min has
  been renamed to -macos_version_min": fpcupdeluxe's 3.2.4 links for 10.15
  by default. -WM11.0 offered (in his script); NOT SEEN whether it quiets
  them. Harmless: the program links.
- NOT RUN YET on the Mac (34's TO SEE).

Delivery 36 (on top of 35): THE MAC SERVES - notes only (this file,
README.md, common/uVersion.pas 36).
- 05:17: -WM11.0 in his script (after @fpc.cfg, whose line 310 is
  -WM10.15 - read by him): the build CLEAN, not one line from ld, the
  "renamed" line gone too.
- 05:21, his Mac mini, macOS 27.0.1 (aarch64), build 35 by hand from
  Terminal: "bookmanagerd 0.0.35 on macOS 27.0.1 (aarch64)" (MacVersion
  works), settings in ~/.config/bookmanagerd/, "library: 31 book(s), 20.0
  GB" from /Volumes/SN770/Books (~/Books had none), port 47821, link 2's
  self-test passed, "bonjour: on the network as "Mac mini library..." on
  port 47821 (by mDNSResponder)" - TDnsSdWorker on a real Mac.
- The admin program (Windows, 0.0.35): Find heard "Mac mini library" (the
  Mac's UDP announcements reach Windows); the token box was greyed while
  it was still CONNECTED TO THE PI (enabled only while the connected
  server is not managed by it - Connect first; he did not see that: a
  hint in the program would help).
- The NVIDIA SHIELD (Android TV reader) found the Mac's server and offered
  pairing through the account (cannot work until B: the server cannot ask
  check.php from macOS) or by its code; by its code from the Devices tab:
  the owner 05:34 "All works now".
- Not seen on the Mac: Local Network question (not mentioned), the Delphi
  BookManager beside it (it was not running), a taken name.
- NEXT: B, the link site's HTTPS on macOS; then C, launchd.

Delivery 37 (on top of 36): MAC B - the link site on macOS by
NSURLSession. The owner 05:36, offered /usr/bin/curl or the frameworks: "I
think frameworks is better". Files: common/uMacHttps.pas (new),
common/uLinkSite.pas, README.md, common/uVersion.pas (37), CLAUDE.md.
- uMacHttps (darwin only): MacHttpsPost - an ephemeral NSURLSession, a
  POST with Content-Type and User-Agent, timeouts (LINK_SITE_TIMEOUT per
  request, twice that in all), dataTaskWithRequest:completionHandler: with
  a C block ({$modeswitch cblocks}, FPC 3.2.2 has it: po_is_block, needs
  the RTL's blockrtl) made from a method of TMacCall. The block runs on a
  GCD thread: it only retains the data and the error, keeps the status
  (respondsToSelector('statusCode')) and sets an RTL event - no string, no
  exception, no FPC heap. The caller waits 2 x timeout + 5 s, then cancels
  and waits 5 s more; a call never answered leaves its TMacCall behind.
  NSURLErrorDomain -1206..-1200 (the secure connection / certificate) and
  -1022 (ATS) -> "not trusted". An autorelease pool round each call.
- ONLY FOUNDATION IS LINKED ({$linkframework Foundation}; seen in the
  check's link command: "-framework Foundation" and nothing else). FPC's
  own Foundation.pas was NOT used: it pulls CoreGraphics and dozens of
  univint units; a launchd daemon must not link AppKit and the like
  (Apple's TN2083). The ten classes used are declared in uMacHttps's
  implementation over objcbase (which objectivec1 adds by itself - naming
  it is "Duplicate identifier OBJCBASE"). The admin program on the Mac
  (LCL Cocoa, CocoaAll) can use the same unit: the declarations are
  private to it - NOT TRIED.
- uLinkSite: the OpenSSL section and KnowOpenSsl3 are Linux's (unix and
  not darwin); the uses clause takes no openssl unit on macOS (the check's
  start-up table has none - seen); 34's "not reached from macOS yet" gone;
  SitePost (darwin) over MacHttpsPost, the same ELinkSite words as the
  others ("not trusted: macOS did not accept its certificate - ...").
- COMPILED for aarch64-darwin and x86_64-darwin up to the assembler: no
  message Linux has not; the selectors and the seven classes are in the
  code (NSAutoreleasePool, NSData, NSMutableURLRequest, NSString, NSURL,
  NSURLSession, NSURLSessionConfiguration), __NSConcreteStackBlock used.
  Linux built clean, linktest. NOT RUN: nothing of NSURLSession runs here
  (GNUstep is not FPC's Objective-C runtime).
- TO SEE (the Mac, `git pull`, `fpc -B -Fu../common bookmanagerd.lpr`):
  a key made at the link site, then with the server running
  `./bookmanagerd --activate KEY` - "joined the account"; the SHIELD's
  "Try again now" pairs by itself (/pair/ticket asks check.php from the
  Mac); the admin program's "Pair through my account" for the Mac. If it
  fails, the log's "link site: ..." line has macOS's own words and code.

Delivery 38 (on top of 37): 37 SEEN ON THE MAC - notes only (this file,
common/uVersion.pas 38).
- 05:43 build 37 (-B: a new unit) clean but for FPC's two Move notes and
  "ld: warning: ignoring duplicate libraries: '-lc'". FPC 3.2.x itself
  links "-lc -lobjc -lc" for ANY program with {$modeswitch objectivec1}
  (seen in the check: a program of nothing but cthreads, sysutils and the
  modeswitch); Xcode's newer ld warns. Not ours: offered for his script
  `-k-no_warn_duplicate_libraries` after -WM11.0 - not seen yet. (Tried
  first and taken back: uSettings' own external 'c' fsync was NOT it.)
- 05:53 `./bookmanagerd --activate KEY` on the running server: "activated
  - the server is known to the link site", the log "link site: joined
  the account at https://link.epubunum.com". NSURLSession REACHED THE SITE
  FROM THE MAC: certificate accepted by macOS, register.php and the claim
  answered. (He pasted the key in the chat: one use, used.)
- The ticket check (check.php from the Mac, /pair/ticket) NOT SEEN: the
  SHIELD did not ask. At 05:49:56 the admin program (MONSTER) had ended
  its pairing ON THE SERVER; the reader was not told, kept its token, kept
  listing the Mac's books ("it didn't show any unavailable books"), and
  after a restart showed "Mac mini library - paired - could not be
  checked" - the server's /info for its id gives "paired": false and no
  proof (by the code: TokenOfId finds none). The server logged only
  "readers: "NVIDIA SHIELD Android TV" has its link panel open". It never
  tried /pair/ticket.
- OWED TO THE READER ON THE SHIELD (not this repository - which reader
  it is, ask): a server's "not paired" (401 on /books, "paired": false of
  /info) must drop the token, show that server's books unavailable, and
  pair again - by ticket when both are in the account. Until then the
  ticket from the Mac is tested when a reader with no pairing with it
  pairs by the account.
- His Mac's other entry "Simons-Mac-mini-2.local - paired - not on the
  network" on the SHIELD: the Delphi BookManager on the same Mac (not
  running).
- NEXT: C, launchd (started with the Mac, no login).

Delivery 39 (on top of 38): notes/unpair.md (new) - ending a pairing
from either end, a proposal. Notes only (it, this file, uVersion 39).
- 06:04 - 06:21: the SHIELD stuck after its pairing was ended on the
  server (38): "paired - could not be checked", the Mac's books
  "Unavailable", no dialog, so not heard, so the server could not ask it
  (/admin/reader/pair takes only readers heard now - read). Signing out
  of the site was offered; the owner CLEARED THE READER'S STORAGE on the
  SHIELD instead: it paired with the Pi and the Mac again BY ITSELF,
  through the account - so THE MAC'S TICKET CHECK (check.php by
  NSURLSession) WORKED: "Everything fine again" (06:21). The pairing line
  itself was not sent.
- The owner: "Important note that readers should be able to unlink as
  well as link and that server should handle it properly" -> the note:
  POST /pair/end (the calling pairing dropped, never another, never the
  admin token's or the command line's), the reader's duty on "paired":
  false / 401 "not paired", sign-out. epubunum's Link-protocol.md decides;
  nothing built. This server's /bye answers ok and does nothing.

Delivery 40 (on top of 39): MAC C - launchd. The owner: "next" (06:28).
Files: server/uService.pas, server/bookmanagerd.lpr, README.md,
common/uVersion.pas (40), CLAUDE.md.
- uService, darwin: --install-service (root; --user or SUDO_USER, never
  root; `id -u` / `id -g`; the home from `dscl . -read /Users/NAME
  NFSHomeDirectory`) writes /Library/LaunchDaemons/com.epubunum.
  bookmanagerd.plist (root:wheel 0644 - launchd's rule): ProgramArguments
  this program --server [--config], UserName, EnvironmentVariables HOME
  (the settings are the user's ~/.config one - GetAppConfigDir reads
  HOME), WorkingDirectory the home, RunAtLoad, KeepAlive {PathState
  {<the program>: true}} - running while the program is there, started
  when its disk is mounted - ThrottleInterval 10, stdout/stderr to
  ~/Library/Logs/bookmanagerd.log (made first as the user's, 0644).
  A loaded one is booted out first; `launchctl bootstrap system <plist>`.
  On /Volumes/... it prints AutomountDisksWithoutUserLogin (macOS mounts
  an external disk at a login only). --uninstall-service: `launchctl
  bootout system/<label>`, the file removed (settings and log stay).
  ServiceInstalled / ServiceUser (UserName of the plist) for macOS;
  ServiceStateCommand ("sudo launchctl print system/...") in --status;
  NOT_PROVED no longer names systemctl. Help: "(Linux, macOS; sudo)".
- BUG FOUND BEFORE DELIVERY: the plist's XML comment held
  "--install-service" - "--" is not allowed in an XML comment (Python's
  plistlib: "not well-formed"); launchd would have refused the file. The
  comment names the options without "--". The plist (a path with " & ",
  a --config with "<") parses with plistlib to the right values.
- COMPILED for aarch64-darwin and x86_64-darwin up to the assembler: no
  message, notes included, that Linux has not. Linux built clean (the
  Linux code is unchanged but for the Run helper's ifdef). NOT RUN on a
  Mac.
- NOT KNOWN until it runs: launchctl's answers on macOS 27; whether a
  launchd daemon running as the user reads /Volumes/SN770 without a TCC
  question (removable volumes) and is spared the Local Network question
  (Apple's TN3179 exempts launchd daemons, as far as remembered - not
  read here); KeepAlive PathState starting it when the disk comes.
- TO SEE (the Mac): Ctrl+C the server; `git pull`, `fpc -Fu../common
  bookmanagerd.lpr`; `sudo ./bookmanagerd --install-service` - its lines;
  `tail ~/Library/Logs/bookmanagerd.log` - "bonjour: on the network";
  `./bookmanagerd --status` - running yes, service installed; the SHIELD
  reads; then (the setting if SN770 is external) a restart of the Mac
  with nobody logged in, and the SHIELD reads again.

Delivery 41 (on top of 40): 40 SEEN ON THE MAC; README's external disk
made hard to miss (the owner: "That external Mac disk stuff should be in
the README.md" - it was, in "Started with the Mac", below Linux). Files:
README.md, CLAUDE.md, common/uVersion.pas (41).
- 06:33 `sudo ./bookmanagerd --install-service`: wrote the plist, "as
  simon", the AutomountDisksWithoutUserLogin line (the program on
  /Volumes/SN770/). The log under launchd: 31 books, Bonjour, "link site:
  in an account with 12 other installation(s); tickets are taken" -
  NSURLSession works from the daemon.
- macOS ASKED BOTH (the owner, 06:34: "asked for both"): the external disk
  and the local network - a launchd daemon with UserName is not spared
  them (I had said TN3179 spared daemons: wrong for this one). Answered
  while he was logged in.
- 06:38 a rebuild (nothing changed in the code - maybe the same binary)
  and `sudo launchctl kickstart -k system/com.epubunum.bookmanagerd`:
  "ending" and a new start in the same second; NO question. NOT SEEN: a
  build with changed code (an ad-hoc signature changes with the code;
  if macOS asks again then, sign with a certificate of his own after each
  build - offered, not done).
- NOT SEEN YET: a restart of the Mac with nobody logged in (SN770 auto
  mount set first, if it is external) and the SHIELD reading.

Delivery 42 (on top of 41): THE MAC IS A LIBRARY WITH NOBODY LOGGED IN -
notes only: notes/quirks-mac.md (new, the Mac's story as quirks-pi5.md is
the Pi's), README.md, CLAUDE.md, common/uVersion.pas (42).
- 06:44 reboot, ssh: SN770 mounted (AutomountDisksWithoutUserLogin = 1),
  the daemon ran, but `GET /book ... Unable to open file
  "/Volumes/SN770/Books/Project Hail Mary.epub": Operation not
  permitted` - TCC: the "allow" given at 06:33 while logged in did not
  cover the daemon with nobody logged in. FULL DISK ACCESS for the
  program (System Settings) - after the next reboot a book OPENED AND
  PLAYED (the owner 06:58 "Yes"). Not seen: a build with changed code
  after it.
- FILEVAULT is on: after a restart ssh says "This system is locked. To
  unlock it, use a local account name and password" - the first password
  unlocks, the second logs in. Nothing runs before the unlock (so "with
  nobody logged in" = after an unlock). README: authrestart, or FileVault
  off - his choice.
- Started before the network (06:54:33): "at :47821" and NSURLErrorDomain
  -1009. Harmless (read: the announcer asks PrimaryBroadcast every 30 s;
  /admin/status asks PrimaryAddress each time; AskClaimed keeps Claimed
  when not reached, and a ticket is checked when it comes). OFFERED, not
  done: a log line when the address appears.
- 06:45:30 "the name ... is taken", 06:46:01 on the network again: the
  Mac's own records still answered after the reboot (its host name went
  -2 -> -3 the same way). The retry did its job (seen).

Delivery 43 (on top of 42): ANNOUNCEMENTS UNDER LAUNCHD. Files:
server/uAnnounce.pas, server/uService.pas, notes/quirks-mac.md, README.md,
CLAUDE.md, common/uVersion.pas (43).
- 42 ON THE PI (the owner 07:08): "Everything tested fine on Pi5" - the
  -B build, linktest, the service, a book (34 - 42's shared changes on
  aarch64 Linux with apt's 3.2.2).
- The owner 07:09 "right now Windows doesn't manage Mac": his screenshot
  showed it DID manage it (connected, "This program may manage the
  server"); Find had heard only the Pi. tcpdump on the Mac (07:15:44 -
  07:16:06): the announcements left it every 4.12 - 4.68 s, not 2 - the
  3 s Find missed them. launchd's "light resource limits" for a daemon
  without ProcessType (timers stretched: each Sleep(100) ~210 ms; disk
  throttled). The plist: ProcessType Interactive. uAnnounce: the next
  announcement by GetTickCount64, not 20 naps counted (Linux, seen: every
  2.005 s). Linux built clean; the plist parses; aarch64-darwin compiles,
  nothing Linux has not.
- TO SEE (the Mac): `git pull`, `fpc -Fu../common bookmanagerd.lpr`,
  `sudo ./bookmanagerd --install-service` (rewrites the plist, boots the
  old one out); tcpdump as above - about 2 s; Find hears the Mac. And THE
  CHANGED CODE's first build after Full Disk Access: does macOS ask
  again, does a book still open (the log: no "Operation not permitted")?

Delivery 44 (on top of 43): --install-service over a running service on
macOS. Files: server/uService.pas, notes/quirks-mac.md, CLAUDE.md,
common/uVersion.pas (44).
- The owner 07:21, the Mac still on build 40 (43 not pushed yet - "It says
  v 40"): `sudo ./bookmanagerd --install-service` -> "bookmanagerd:
  launchctl bootstrap system /Library/LaunchDaemons/com.epubunum.
  bookmanagerd.plist:" and NOTHING after the colon; the log "07:19:55
  ending"; the service down. Two faults: (1) bootout returns before the
  job has gone, a bootstrap at once is refused (taken to be that: the
  words were lost - by hand, a minute later, is the check); (2) Run read
  stdout only - RunCommand keeps stderr apart (processbody.inc:
  RunCommandLoop's errorstring, dropped). Tried here: RunCommand of a sh
  writing "Bootstrap failed: 5: Input/output error" to stderr gives ''
  without poStderrToOutPut, the words with it.
- uService: Run passes [poStderrToOutPut] (Linux's systemctl words too);
  WaitGone (launchctl print system/<label> until it fails, 10 s at most)
  after the bootout; the bootstrap tried up to 5 times, 1 s apart; the
  last words in the exception. Linux built clean; aarch64-darwin compiles,
  nothing Linux has not.
- TO SEE: what the manual bootstrap said (07:21); then 43+44 pushed,
  pulled, built (0.0.44), `sudo ./bookmanagerd --install-service` with the
  service running - it comes back by itself; tcpdump about 2 s; Find hears
  the Mac; a book opens (Full Disk Access after a build with changed code).

Delivery 45 (on top of 44): server/build-mac.sh (new) - build, sign,
restart. Files: server/build-mac.sh, README.md, notes/quirks-mac.md,
CLAUDE.md, common/uVersion.pas (45).
- The owner 07:24: "Got 43 this time but it also asked for disk access
  (I'd already given it)" - A BUILD WITH CHANGED CODE LOSES THE TCC GRANT
  (Full Disk Access to the ad hoc signed program). With nobody logged in
  nobody answers: books listed, not opened.
- build-mac.sh: fpc, then `codesign --force --sign <identity>
  --identifier com.epubunum.bookmanagerd bookmanagerd` - the identity
  BOOKMANAGER_SIGN, else the first "Apple Development" (he builds
  ReaderTVOS: Xcode's), else "BookManager Signing" (self-signed, made in
  Keychain Access); prints the designated requirement; kickstarts the
  service when its plist is there. sh -n and shellcheck clean; the awk
  tried on security's output format. NOT RUN on a Mac (no codesign here).
  The theory: TCC keeps a grant by the designated requirement, which for
  a signed program is the identity and the identifier, not the file -
  read, not seen.
- Zips may lose the exec bit on Windows: `sh build-mac.sh`.
- TO SEE: `sh build-mac.sh` - "signed by: Apple Development: ..." and a
  designated line; Full Disk Access: the old bookmanagerd entry removed,
  the signed one added; then the NEXT delivery with changed code, built
  by the script - no question, a book opens.

Delivery 46 (on top of 45): SIGNED BUILDS KEEP FULL DISK ACCESS - seen.
Files: server/build-mac.sh, notes/quirks-mac.md, CLAUDE.md,
common/uVersion.pas (46).
- 07:29 the first signed build: macOS asked both again (a new program to
  it). 07:32 after a reboot: "library: 0 book(s)" - the Full Disk Access
  entry still the unsigned program's (an entry keeps the signature of the
  moment it was added). Renewed (removed, added), reboot: 07:37 "31
  book(s)". `codesign -dr -`: designated => identifier
  "com.epubunum.bookmanagerd" and anchor apple generic and certificate
  leaf[subject.CN] = "Apple Development: ..." - the identity and the name.
- 07:41 VERSION_BUILD 99 (changed code), `sh build-mac.sh` over ssh:
  "errSecInternalComponent" - the login keychain locked over ssh; the
  linker's unsigned program left on disk. `security unlock-keychain
  ~/Library/Keychains/login.keychain-db` (his password), the script again:
  signed, the service restarted, 07:42:37 "library: 31 book(s)" - THE
  GRANT SURVIVED A BUILD WITH CHANGED CODE, over ssh, nobody logged in.
- build-mac.sh: on a failed codesign it unlocks the login keychain (asks
  the password) and tries once more. sh -n, shellcheck clean.
- notes/quirks-mac.md 6 "Doing it - the commands": every command written
  out in full. THE OWNER (07:41): "Finding anything earlier in the
  conversation is impossible" - NEVER "the command from earlier": write
  it out again, every time, ready to paste.
- His Mac's uVersion said 99 locally: this zip's 46 replaces it.
- NOT REPORTED: Find hearing the Mac after 43.

Delivery 47 (on top of 46): THE MAC IS DONE - notes only (this file,
notes/quirks-mac.md, uVersion 47).
- The owner 07:50, build 46: a restart, FileVault unlocked by ssh (the
  first password only, no login anywhere): "Both servers found" (Find -
  43's announcements seen), "31 Books in library (via Admin)", "Book
  plays" (the SHIELD). Mac A, B and C all seen.
- NEXT (the owner's plan of 04:17): the admin program as the owner's whole
  control of the server - every command-line setting, stop / restart /
  start at boot, managed only by the owner's account (ask before the
  admin token goes), a macOS build. Also open: /pair/end (notes/unpair.md,
  epubunum's protocol first), a log line when the address appears.

Delivery 48 (on top of 47): SYNC, VERIFY, SESSION HANDOVER. The owner
07:55: "sync + verify then write session handover". Files: CLAUDE.md,
.gitignore, tools/check-macos.sh (new), common/uLinkCommon.pas,
common/uSha256.pas, server/uBonjour.pas, server/uLibrary.pas,
common/uVersion.pas (48).
- SYNC: the repository pulled (8448666 "Mac Done", build 47) is the
  delivered tree file for file; build-mac.sh mode 100755 in git;
  .DS_Store tracked (from the Mac) - .gitignore now names it, server/
  linktest, ppas.sh and symbol_order.fpc (what -Tdarwin -s leaves; the
  script removes them); `git rm --cached .DS_Store` is his to run.
- VERIFY (a fresh clone): Linux -B clean, linktest "all right", the
  server ran (Bonjour, /info 0.0.47, announcements every 2.004 s, a book
  folder with accents found); aarch64- and x86_64-darwin compiled.
- FIVE HINTS CLEARED (-vewh; FPC's default settings show none, Lazarus
  would): uBonjour - the unused TAdvertWorkerClass and ctypes (both mine,
  34: BaseUnix gives cint); uLibrary - BaseUnix (Unix gives TStatFS too);
  uSha256 - Msg, Result (2), Inner, Outer set to '' before SetLength;
  uLinkCommon.SystemRandom - ReadBuffer(PByte(@ABuffer)^, ...) (FillChar
  takes a var in 3.2.2: the hint moved to it). Now NO message at -vewh on
  Linux, the DNS-SD test build, aarch64- and x86_64-darwin; linktest's
  vectors unchanged; the random source made the local token.
- tools/check-macos.sh: the macOS check as a script of the repository -
  run from an empty folder for aarch64 and x86_64, both clean, nothing
  left in the tree; sh -n and shellcheck clean.
- The session handover above (READ THIS FIRST); the 12-02 one is
  history now.

Delivery 49 (on top of 48): THE PANEL - bookpanel on a Raspberry Pi Zero
2 W with Pimoroni's Display HAT Mini (the owner 2026-12-11: "take the
server and a Pi Zero 2W and one of these displays ... control the server
via the 4 buttons"). Files: panel/ (new: bookpanel.py, linkclient.py,
install.sh, README.md), README.md, CLAUDE.md, common/uVersion.pas (49).
The server is unchanged.
- Two ways in: LOCAL (same Pi, the server's user) by the command line's
  token after /info?control proves the server, as uControl; REMOTE by
  /admin/adopt (the admin token proved, never sent or kept), then link 2
  - /info's proof bound to the address called, signed calls, body= on a
  body. The server found by its announcements by id, or an address.
- Screens: start (counts), Readers nearby -> Pair -> the code typed with
  Up/Down, Paired devices -> End it (asked; never the panel's own),
  Library -> Rescan, pairing by the code on/off, Server, Log. The code of
  6a pops up (screen woken, LED blinking blue), Hide / Refuse; "X is
  paired" when it was used. Buttons by place (A up, B down, X OK, Y back;
  Y held = start), --flip turns them with the image.
- Hardware: Pimoroni's st7789 for the display; buttons and LED by gpiod
  lines (displayhatmini's RPi.GPIO edge events fail on recent kernels) -
  read every 20 ms, no edges.
- SEEN HERE (x86-64, bookmanagerd 48 built from this tree, --sim): both
  ways in; adopt; a forgotten session proved again; codePairing off/on,
  rescan, log; a fake reader (EpubReader announcements, /pair,
  /pair/confirm) asked, a wrong code refused with its words, the right
  one paired; that pairing ended; a 6a code shown, hidden, refused, and
  used ("paired" toast); not paired; flipped. Every screen looked at.
  `pip install st7789 pillow` in a venv: built and imported (gpiod 2.6).
- NOT KNOWN UNTIL THE PI: the display itself (Pimoroni's driver as their
  displayhatmini sets it up: SPI 0 CE1, DC 9, backlight 13, rotation 180),
  which corner each button is in (Pimoroni's A/B left, X/Y right; else
  "buttons" in panel.json), the LED's colours, install.sh on Raspberry Pi
  OS (raspi-config, the groups, pip on the Zero 2 W - numpy and spidev
  take a while).

Delivery 50 (on top of 49): THE PANEL ON THE HYPERPIXEL 4 TOO (the owner
02:51: "BookPanel should be able to connect to either display. It must
check which it has and if none of them must exit with a display not
found error"). Files: panel/bookpanel.py, panel/install.sh,
panel/README.md, README.md, CLAUDE.md, common/uVersion.pas (50).
- Detection, every start: HyperPixel 4 = "pimoroni,hyperpixel4" in the
  device tree (an enabled node) AND a Goodix input device (the touch
  chip answered: the board is there). Overlay without touch, or the
  Square: not found, with why - and the HAT is then NOT probed (its pins
  are DPI's). Display HAT Mini = /dev/spidev0.1, and the ST7789 pulses
  its tearing signal on GPIO 25 after TEON (the schematic: LCD_TE via
  RN2 to BCM 25; 60 Hz) - 3 rising edges in 0.3 s; none: every line and
  SPI let go of. Neither: "display not found" and why, exit 3; a
  HyperPixel another program has (fpcReader): exit 4. The unit has
  RestartPreventExitStatus=3 4. `--display hat|hyperpixel` skips the
  look (kept), for a board the look is wrong on.
- HyperPixel: pygame with SDL_VIDEODRIVER=kmsdrm, full screen; the
  screens drawn at scale 2 through Canvas (the same 320 x 240 coordinates,
  fonts twice the size - sharp, not blown up) into 640 x 480, between
  four 80 x 240 buttons at the sides (the HAT's places); the wide 800 x
  480 turned onto the upright 480 x 800 panel (--rotate 90 / 270, as
  fpcReader's), touches turned back (--touchrotate, "same"). A finger on
  a button = that button held (repeats, Y held); a touch between them =
  a tap: a list row chosen and opened, a code's digit chosen (again: +1).
  Status at the top. Backlight: the first writable
  /sys/class/backlight (install.sh writes fpcReader's udev rule), else
  the screen black.
- SEEN HERE: not-found on this machine (exit 3, both reasons); with fake
  gpiod / st7789: HAT pulses -> found (TEON, TEOFF sent), none -> not
  found and lines 25, 9, 13 and SPI released, --display hat -> no probe;
  HyperPixel overlay without touch -> not found, no HAT pin touched;
  Square -> not found; with pygame's dummy driver at 480 x 800: found,
  a finger on the drawn Up -> "A" held, a tap -> (160, 120), the picture
  turned 90 (looked at), backlight fallback black, set_mode failing ->
  busy. --sim-display hyperpixel against the server: rows and digits
  touched, a reader paired by touch alone. The HAT's screens unchanged.
- NOT KNOWN UNTIL THE PI: the TE pulses on the real HAT (if the look says
  no on a HAT that is there: --display hat, and say so); SDL's KMS/DRM
  from pygame on the Zero (fpcReader's is seen); which way 90 turns it;
  whether the touches land (touchrotate); the backlight's name.

Delivery 51 (on top of 50, pushed as 4f2a216 "Panel" - checked here: the
push is 49 + 50 byte for byte): .GITIGNORE (the owner 03:21: "the
linktest app needs to get .gitignore as do *.log"). `linktest` in any
folder (it was server/linktest only; linktest.lpr stays tracked), `*.log`,
and panel/cpp/bookpanel (the C++ panel's build, coming). Files:
.gitignore, CLAUDE.md, common/uVersion.pas (51).

Delivery 52 (on top of 51 and the owner's 49d0e00 "Remove python"): THE
PANEL IN C++ (the owner 03:09 "Can we havce a C/C++ version", 03:27 "I'm
removing panel - didn't want Python"). Files: panel/ (new: panel.cpp,
link.cpp/.hpp, hw.cpp/.hpp, gfx.cpp/.hpp, json.cpp/.hpp,
sha256.cpp/.hpp, Makefile, install.sh, README.md), .gitignore
(panel/bookpanel, not panel/cpp/), README.md, CLAUDE.md,
common/uVersion.pas (52).
- The same program as 50: screens, buttons, settings file
  (~/.config/bookpanel/panel.json), options, exit codes 3 / 4, service.
  Detection as 50 (device tree + Goodix; TE pulses on GPIO 25).
- HAT: ST7789 by spidev write() (4096 a time, RGB565 big-endian, 180 =
  the pixels last first), Pimoroni's start sequence; lines by
  GPIO_V2_GET_LINE_IOCTL on the chip labelled pinctrl-bcm2835 / -bcm2711
  / -rp1 (else pinctrl-*); TE by an edge request. HyperPixel: the first
  /dev/dri/card* with a connected DPI connector, its preferred mode on a
  32-bit dumb buffer (SETCRTC fails -> busy, exit 4), the CRTC put back at
  the end; Goodix by EVIOCGNAME, MT protocol B (one-finger fallback),
  axes by EVIOCGABS. SIGTERM / SIGINT end it cleanly (screen dark).
- SEEN HERE (x86-64, g++ 13, -Wall -Wextra clean): selfTest; --check both
  ways; --adopt from stdin (state 0600); no display -> exit 3 with both
  reasons; --sim (HAT) against the server: every screen, a reader paired
  by its code, a pairing ended... (as 50: the pictures match the Python
  panel's); a 6a code shown, hidden, refused; not paired; --sim-display
  hyperpixel: rows and digits touched, a reader paired by touch alone.
- NOT KNOWN UNTIL THE PI: everything of hw.cpp but the simulation - no
  GPIO chip, SPI, DRM or touch device here: the ST7789 driven, the TE
  look, the buttons, the DRM mode set, touch, which way 90 turns it; the
  build on the Zero (g++ there: a minute or two).

Delivery 53 (on top of 64ff09e "Swith to fpc", which removed the C++
panel): THE PANEL IN FREE PASCAL (the owner 09:54 "would a fpc version of
panel be possible?", 09:57 "build panel in fpc"). Files: panel/ (new:
bookpanel.lpr, uPanelUi.pas, uPanelLink.pas, uPanelHw.pas,
uPanelKernel.pas, uPanelGfx.pas, install.sh, README.md), README.md,
CLAUDE.md, common/uVersion.pas (53). .gitignore unchanged (lib/ and
panel/bookpanel were there). The server and admin/ unchanged.
- The same program as 50 / 52: screens, buttons, settings file
  (~/.config/bookpanel/panel.json), options, exit codes 3 / 4, service.
- Reused, not copied: uLinkCommon (proofs, LinkSelfTest, JSON helpers),
  uAdminClient.TAdminClient (Prove, Call, Adopt; FindServerPort,
  SplitAddress, ResolveIPv4), uNet (TUdpListener, ParseAnnouncement).
  The local token path is uPanelLink's own (uControl needs the server's
  uSettings): /info?control proved, X-Link-Token to 127.0.0.1.
- uPanelKernel: every record's size and the offsets that matter compared
  with gcc's sizeof/offsetof of linux/gpio.h, drm/drm*.h, linux/input.h
  on x86-64 (all equal); the ioctl numbers made from them equal gcc's.
  input_event's time is two PtrInt (32-bit ARM: 16 bytes, as there).
- fcl-image's FreeType binding: glyph widths equal the C build's (the
  same fonts, sizes, text) - its records are laid out right on 64-bit.
- SEEN HERE (x86-64, FPC 3.2.2, no warnings): --version, --help, bad
  options (exit 2); no display -> exit 3 with both reasons; --check both
  ways; --adopt from stdin (state 0600) and adopting by announcements;
  --sim against the server: every screen; a reader paired by its code
  (and a wrong code refused); a pairing ended; pairing by the code off and
  on; rescan; log following; a 6a code shown, hidden, refused, and used
  ("X is paired"); not paired; the server stopped and started (back by
  itself); --sim-display hyperpixel: a reader paired by touch alone;
  SIGTERM: exit 0, the last frame black.
- NOT KNOWN UNTIL THE PI: everything of uPanelHw but the simulation (no
  GPIO chip, SPI, DRM or touch here) - the ST7789, the TE look, the
  buttons, the DRM mode set, touch, which way 90 turns it; KernelCheck
  on 32-bit ARM (the Zero on a 32-bit OS); fcl-image's FreeType on ARM.

Delivery 54 (on top of 53): THE PANEL AS A DESKTOP WINDOW (the owner
11:11: "If running on a desktop - e.g. via monitor or VNC it would be
nice to see it that way as well"; 53 built and ran its --check on his Pi
5, aarch64). Files: panel/uPanelX11.pas (new), panel/uPanelHw.pas,
panel/bookpanel.lpr, panel/README.md, README.md, CLAUDE.md,
common/uVersion.pas (54).
- TDesktop (uPanelHw): an 800 x 480 window, fixed size, the HyperPixel's
  layout (HpCompose) through XPutImage of an XImage over our own pixels
  (colour shifts from the visual's masks; byte order set to the
  machine's). The mouse is a finger (TFingers); keys Up/a, Down/b,
  Enter/Right/Space/x, Esc/Backspace/Left/y; autorepeat made detectable
  (XkbSetDetectableAutoRepeat, when there). Closing it (WM_DELETE_WINDOW)
  or destroying it ends bookpanel, exit 0. Sleep blanks it; a click wakes.
- Found third in auto (after the HyperPixel and the HAT), when DISPLAY is
  set; also when the HyperPixel is busy (the desktop runs on it): then a
  window, not exit 4. `--display desktop` is for that run only - NOT kept
  (the service has no DISPLAY and would look for one).
- A QUICK PRESS WAS LOST (seen with xdotool): pressed and let go between
  two looks (20 ms) never showed as held. Now a press is held for the
  look after it (TDesktop's keys, TFingers' buttons - the HyperPixel's
  quick taps too).
- uPanelX11's records (XEvent, XButtonEvent, XClientMessageEvent,
  XImage, Visual, XSizeHints) checked against gcc's Xlib.h at load
  (X11Check), as uPanelKernel's.
- SEEN HERE (Xvfb, xdotool, ImageMagick's import): the window found by
  auto; rows and side buttons clicked (quick clicks too); Enter, Esc,
  Down, y; asleep black, woken by a click; destroyed -> exit 0; no
  DISPLAY -> the reason among the others, exit 3; the binary's NEEDED
  without libX11. NOT SEEN: a real desktop's window manager (the close
  box: WM_DELETE_WINDOW), Raspberry Pi OS's Wayland desktop through
  XWayland, VNC.

Delivery 55 (on top of 54 - 54 is not pushed yet): A BOX FOR SALE -
notes only: notes/kickstarter.md (new), CLAUDE.md, common/uVersion.pas
(55). PANEL_VERSION stays 0.0.54 (the panel did not change).
- WHY (the owner, 2026-12-11, "not for build - just discovering
  plausability"): a box (Zero 2 W, the HAT or the HyperPixel, a power
  supply, an SD card) with a Pi OS Lite image of the server and the
  panel; WiFi chosen at the first start; then the server with a Books
  folder and the panel; a normal user. Then, 12:03: books are put in
  "by a program like the Delphi BookManager ... tailored to uploading to
  a server", "also a new feature for Creator"; paid for by Kickstarter;
  SB Components (UK, campaigns before) as the maker. "This discussion
  needs detailing in notes/kickstarter.md".
- ANSWERED (in the note): no auto-login - two systemd units under a user
  with no password; WiFi by the phone's captive portal (the panel shows
  the hotspot and a QR code) or the HyperPixel's keyboard; the Zero is
  2.4 GHz only; a reset at power-on; a read-only system; rpi-image-gen;
  secrets made at the first start; A/B updates; the UK's PSTI and the
  EU's CRA; the Zero 2 W until 2030; Pimoroni's displays have no such
  promise; Kickstarter wants a working prototype.
- FOUND: bookmanagerd answers /upload and /upload/check 507 today. The
  sender exists in epubunum (the Delphi BookManager -> Creator and ->
  Android readers, Link-protocol.md section 8); a receiver here, and a
  role that may write (admin, or a new "library" role - a link change,
  epubunum first), are the work. Creator = EpubBuilder's public name.
- The repository has NO LICENCE FILE - asked in the note (12.7).
- Nothing decided; no code.

Delivery 56 (on top of 55): A PICO MODEL - notes only:
notes/kickstarter.md (section 14 new, question 12.9, sources), CLAUDE.md,
common/uVersion.pas (56).
- WHY (the owner, 12:29): "Would a Pico2W with SD Card + display work?
  One core could do display and the other serving." Answered: yes for a
  HAT-sized box, not the HyperPixel; a new program in C on the Pico SDK
  (Free Pascal's RP2350 support not found), its own repository. Tight:
  520 KB of RAM (PSRAM boards ease it), about 1 MB/s over WiFi. Gains: no
  OS, firmware in flash, A/B by the boot ROM - 8's duties lighter. 12:40
  ("there are alternative small displays"): the table of 14.3 - Display
  Pack 2.0 (the HAT's twin), Waveshare's Pico-LCD and ResTouch boards
  (2.8" and 3.5" with SD slots), Presto (a finished RP2350B device with
  touch, SD, PSRAM, WiFi). A one- or two-day spike suggested (14.6).
- Nothing decided; no code.

Delivery 57 (on top of 56, pushed as 6370e20): THE HYPERPIXEL LEFT DARK.
Files: panel/uPanelHw.pas, panel/uPanelUi.pas (PANEL_VERSION 0.0.57),
panel/README.md, CLAUDE.md, common/uVersion.pas (57).
- SEEN (the owner, 12:42 - 12:58, the Zero 2 W with the HyperPixel 4,
  bookmanagerd run by hand, not a service): THE PANEL WORKS - its first
  real hardware. Then Ctrl+C (to activate the server in his account):
  the screen stayed black - no console - and `./bookpanel` again showed
  nothing.
- WHY: TPanel.Close ends with Backlight(False); on the HyperPixel that is
  /sys/class/backlight/*/brightness = 0 (writable by the udev rule), and
  sysfs keeps it after the program. Nothing turned it on at the next
  start - only Wake does, and a panel starts awake. (The HAT's backlight
  is a GPIO line held by each run: not affected. The window: not either.)
- NOW: THyperPixel keeps a level for "on" (FOnLevel: the brightness
  found at the start, or max_brightness when found 0, or '1'), turns it on
  in its constructor, and writes it back in its destructor after the CRTC
  is given back (the console lit again). ReadLight / WriteLight.
- NOT SEEN: the fix on the Zero (built here, 9458 lines, no warnings;
  THyperPixel cannot run here). Until then: `for b in
  /sys/class/backlight/*; do cat $b/max_brightness > $b/brightness; done`.
- STILL NOT SEEN: the HAT (shipping), the desktop window on a Pi.

Delivery 58 (on top of 57): "READERS NEARBY" RENAMED AND MOVED. Files:
panel/uPanelUi.pas (PANEL_VERSION 0.0.58), panel/README.md, README.md,
CLAUDE.md, common/uVersion.pas (58).
- SEEN (the owner, 13:08 - 13:12, the Zero with the HyperPixel): Paired
  devices = 1, and its detail showed it was the Boox ("Oh, that's nice").
  Readers nearby = 0 while he has "loads" of readers around: "That's
  really bad wording then ... Should be "Readers asking to Pair" or
  something similar"; and "as that's hardly ever going to change it
  should be at the bottom of the screen not the top".
- NOW: "Readers asking to pair" - the start's row, the list's title, its
  empty text ("No reader is asking to pair. ..."), Paired devices' empty
  text. The row is the start's LAST (after Log); the code row, when there
  is one, stays first. The list is the same (readers whose link panel is
  open, paired or not).
- SEEN HERE (sims, a local server and the fake reader): HAT and
  HyperPixel start screens, the row at the bottom, selected, count 1; the
  list titled anew - all fit at 320 x 240.
- The admin program says nothing of "nearby" (its Devices tab: unchanged).

Delivery 59 (on top of 58): THE PANEL JOINS AN ACCOUNT BY A CODE. Files:
server/uActivate.pas, server/uServer.pas, panel/uPanelQr.pas (new),
panel/uPanelUi.pas (PANEL_VERSION 0.0.59), notes/Admin-protocol.md,
panel/README.md, README.md, CLAUDE.md, common/uVersion.pas (59).
- WHY (the owner, 13:46 - 13:49): a prototype for his sister, her WiFi
  set beforehand (nmcli, answered); then "This means that panel needs a
  way to add the link code to server." Chosen (said to him, 13:50): no key
  typed with four buttons - the panel SHOWS a code, as the admin
  program's "Join my account"; and Leave, since the box is in HIS account
  now and must leave it to join hers.
- THE SITE HAD IT ALL (epubunum's web/link/api, read): code.php gives any
  registered installation with no account a code ("ABCD-EFGH", url with
  ?code=, site, expires_in, interval; 409 has an account, 429 too many an
  hour); status.php says claimed; release.php leaves (stays registered).
  No change to the link or the site.
- SERVER: uActivate - RegisteredKey (Activate's registering, taken out),
  AskJoinCode, CheckClaimed, LeaveAccount, all under ActivateLock; the
  code NEVER logged. uServer - POST /admin/site/code, /check, /leave;
  SendSiteError (502 not reached, 409, 429, else 403 - the site's words).
  The start's "not activated" line names bookpanel's way too.
- PANEL: Server screen OK = "Link site" -> TSiteScreen (Account joined /
  none; Join / Leave). Join -> TJoinScreen: the QR code of the url (left,
  whole modules, 4 of light round it), "Scan it - or sign in at <site>
  and type:", the code in two halves (Digit font), minutes left; asks
  /admin/site/check every `interval` s (one at a time - Checking), its
  failures quiet (shown small on the screen); claimed -> back, toast
  "Joined the account", LED green. Run out: the QR code gone, the code
  grey, OK "New code". The screen does not sleep while it is shown.
  Leave asked first (TConfirmScreen). The server's "Link site" line now
  "in an account" / "in no account".
- uPanelQr.pas: QR codes, byte mode, level M, versions 1 - 10 (213
  bytes), Reed-Solomon, all 8 masks by the standard's penalties. Nothing
  beyond FPC.
- SEEN HERE: 23 texts (1 - 213 bytes, every version) encoded and read
  back by OpenCV's QRCodeDetector; the QR code read from the panel's own
  screenshots (HAT and HyperPixel) = the url with the code shown. With a
  fake site (a Python stand-in kept outside the repository, plain HTTP, the server's siteUrl pointed at
  it): join -> code shown -> "typed" -> "Joined the account" (HyperPixel's
  toast seen) -> Leave -> confirm -> none; a code run out (6 s) -> New code
  -> a new one; the site down -> "No code: the link site was not reached:
  Connect to 127.0.0.1:8099 failed."; no code in the server's log.
- NOT SEEN: the real link.epubunum.com (its code.php for an app of
  "BookManager" - the PHP takes any installation); a phone scanning the
  panel's QR code.

Delivery 60 (on top of 59 - 59 not pushed yet): THE PRESTO - notes only:
notes/kickstarter.md (14.3's Presto point, 14.6, 14.7 new, 12.9,
sources), CLAUDE.md, common/uVersion.pas (60). PANEL_VERSION stays 0.0.59.
- WHY (the owner, 16:24): "I've ordered a Pimoroni Presto"; 16:27 "Add
  notes".
- FOUND: the Presto's screen is an ST7701 RGB panel the RP2350 feeds all
  the time (PIO + DMA) - Pimoroni's driver holds a whole frame in RAM, a
  community one (ST7701Cached) holds it in PSRAM with 2,880 bytes cached.
  So the spike has a third question: the screen smooth while a book goes
  out (and speed measured with the screen running).
- A MicroPython timing on the day it comes is suggested as a THROWAWAY
  measurement (it is pre-loaded); the real spike on the Pico SDK from
  Pimoroni's boilerplate. Not this repository's code either way.
- Nothing decided; no code.

Delivery 61 (on top of 8979e1f): THE PRESTO'S WIFI - notes only:
notes/kickstarter.md (14.7.4 new, 14.7.5 was 14.7.4, sources), CLAUDE.md,
common/uVersion.pas (61). PANEL_VERSION stays 0.0.59.
- WHY (the owner, 16:40): "The presto has a CYW43439 - what's the Wifi
  like?"; answered, then "yes" to adding it.
- IN SHORT: a 2.4 GHz, one-stream radio; the limit is the half-duplex,
  one-line gSPI by PIO to the RP2350 - about 25 MHz with the RM2 - so
  about 1 - 2 MB/s: seconds for an EPUB, minutes for a read-along book.
  The spike also tries range in the aluminium stand and speed while the
  screen draws.
- Nothing decided; no code.

Delivery 62 (on top of 3393393): "TURBO MODE" - notes only:
notes/kickstarter.md (14.7.5 new, 14.7.6 was 14.7.5, a source),
CLAUDE.md, common/uVersion.pas (62). PANEL_VERSION stays 0.0.59.
- WHY (the owner, 17:00): the screen announces "Turbo Mode" and goes off
  during heavy traffic, so the second core can help download; back to
  "Display Mode" after. "y" (17:03) to noting it.
- ANSWERED: two cores cannot share one download (one gSPI wire; lwIP on
  one core); the screen off frees the bus (the panel's constant DMA) -
  likely the gain; core 1 helps by reading the card ahead while core 0
  sends (card and WiFi at once). Notice before dark, the LEDs for
  progress, touch wakes, a slower-refresh middle way, large books only.
  The spike times it four ways.
- Nothing decided; no code.

Delivery 63 (on top of 36e5018): A HANDOVER - notes only: CLAUDE.md,
common/uVersion.pas (63). PANEL_VERSION stays 0.0.59.
- SEEN (the owner, 17:12): 57 WORKS on the Zero 2 W with the HyperPixel -
  the backlight comes back after Ctrl+C and at the next start.
- 58 (Readers asking to pair, last on the start) and 59 (join an account
  by a code; the server rebuilt too): COMPILED ON THE ZERO, NOT TESTED
  YET (the owner is running several tests at once). 59 has never met the
  real link.epubunum.com, and no phone has scanned its QR code.
- THE ZERO'S SERVER is run by hand, not a service; as one: sudo
  ./bookmanagerd --install-service, then sudo sh panel/install.sh - and
  --activate again (or Join from the panel) if the service's user is not
  the owner's (the settings are per user).
- A PROTOTYPE FOR THE OWNER'S SISTER (planned, 13:46): her WiFi added
  beforehand (sudo nmcli connection add type wifi con-name sister ifname
  wlan0 ssid ... wifi-sec.key-mgmt wpa-psk wifi-sec.psk ...
  connection.autoconnect yes - tested with a phone hotspot of the same
  name and password; 2.4 GHz only); both programs services; LEAVE the
  owner's account (59) so she joins hers by the panel's code; her books
  put on it first (no upload yet - notes/kickstarter.md 5).
- ON THE WAY: the second Zero 2 W with the Display HAT Mini (the HAT never
  seen yet - its sims only), and a Pimoroni Presto (the spike of
  notes/kickstarter.md 14.6 / 14.7).
- UNDECIDED (the owner "will think it over", 17:10): a 2.4 GHz checker
  for buyers. Answered then: a web page cannot see WiFi bands (no browser
  API); Windows (netsh wlan show networks mode=bssid / the Native WiFi
  API), Linux (nmcli -f SSID,CHAN,FREQ dev wifi) and Android (a scan,
  location permission) can; macOS partly (CoreWLAN; names hidden without
  location permission); iPhone cannot (the current network's name only,
  no band, no scan). A scan is needed, not the band connected to (one
  name on both bands, phones prefer 5 GHz). Offered: a guided web page
  (per-device instructions, and the router settings that shut it out -
  2.4 GHz off, separate names per band, WPA3-only on 2.4, "Wi-Fi 6
  only"), "Check my WiFi" in the admin program (Lazarus: Windows, Linux),
  and the box's own first start saying "not seen - out of range or not
  2.4 GHz". NOT in the notes yet; nothing built.

Delivery 64 (on top of 3f800d5 "Presto handover"): THE PANEL'S CODE
REVIEW, FIXED (the owner 17:16 "Code Review ... panel"; 17:58 "fix +
document in notes/code-review-2026-12-11.md"). Files: panel/bookpanel.lpr,
panel/uPanelUi.pas (PANEL_VERSION 0.0.64), panel/uPanelLink.pas,
panel/uPanelHw.pas, panel/uPanelKernel.pas, panel/uPanelGfx.pas,
panel/README.md, notes/code-review-2026-12-11.md (new), README.md,
CLAUDE.md, common/uVersion.pas (64). Server, admin/, install.sh unchanged.
- The note has every finding, what changed and what was seen. In short:
  `--display hat` no longer drives the pins while a HyperPixel overlay is
  set (it did - the setting skipped the device tree); a failed poll counts,
  HTTP errors too, and the offline screen comes after 3 in a row, OVER the
  screens (back where it was when the server answers - it went to the
  start, and an HTTP error left the old state up, unsaid); the status line
  says a state not fresh; join-code checks give up after 8 s, 15 s after
  one that failed (60 s, and the poll waited behind them); lists keep the
  row chosen by its key (the "Code for" row moved the choice - OK could
  turn code pairing off); panel.json flushed before its rename, one not
  JSON kept as .broken (it was written over: pairing lost); at boot (up
  < 2 min) "display not found" looked for again 20 s; DropTop for the
  screens a pairing / unpairing takes off; SIGHUP and SIGQUIT caught,
  before the display is set up. FOUND WHILE TESTING: TLocalClient sent a
  POST again after a timeout (twice the wait, twice the site's call) - now
  again only when nothing went out, or for GET.
- Nits fixed: the log wrapped once per new lines (was every picture),
  glyphs 0 - 255 by a table, KernelCheck's input_event a number of its own
  (24 / 16), FileStamp (inode, ns, size) for ReloadState, --check's
  ArrCount. NOT changed, written down: the HAT's look takes GPIO 9 (SPI0's
  MISO) on any Pi with SPI on (README); "Display HAT panel" as the name on
  the HyperPixel too (ASK the owner); the worker not waited for at exit;
  no way out of the busy box; the HyperPixel drawn without a second buffer.
- SEEN HERE (x86-64, FPC 3.2.2, -B: no warnings; the hints as build 63's
  plus one "not inlined" note): --sim against bookmanagerd on the same
  machine, build 63 and 64 side by side - the server killed and started
  again (63: offline at once, back to the start; 64: "no answer - asking
  again", offline after 3, back to Library); a code from POST /pair
  hidden, used up by wrong codes (63: the choice moved; 64: stayed); the
  join code with a stand-in site whose status.php took 25 s (63: "51 s
  left" for 15 s; 64: counting, one site call a check); a fake device tree
  with the HyperPixel overlay + --display hat (63: on to the HAT; 64:
  refused, exit 3); /proc/uptime 30 s (20 s, exit 3) and real (at once);
  a broken and an empty panel.json (.broken, 600); strace of a save (fsync,
  rename, fsync); SIGHUP (exit 0, last frame black); a pairing ended from
  the panel; HyperPixel sim rows touched.
- NOT KNOWN UNTIL THE PI: the boot retry at a real start; the hardware
  paths (unchanged but for FindDisplay's order); a 32-bit build
  (KernelCheck's 16 not compiled here).

Delivery 65 (on top of 930b6d6 "code reviuew fixed"): THE WHOLE
REPOSITORY'S CODE REVIEW (the owner 2026-12-11 21:37 "Code Review", then
21:55 "fix + document in notes/code-review-20261211-02.md") - the note has
every finding, what changed and what was seen. ADMIN PROGRAM, PANEL AND
SERVER GO TOGETHER AGAIN: 65 on all three.
Files: common/uLinkCommon.pas, common/uVersion.pas (65),
server/uServer.pas, server/uSettings.pas, server/uReaders.pas,
server/uLog.pas, server/uActivate.pas, server/uService.pas,
server/linktest.lpr, admin/uAdminClient.pas, admin/uAdminMain.pas,
panel/uPanelLink.pas, panel/uPanelUi.pas (PANEL_VERSION 0.0.65),
panel/install.sh, panel/README.md, notes/Admin-protocol.md,
notes/code-review-20261211-02.md (new), README.md, CLAUDE.md.
- In short: a signed /admin/ call's address is PINNED (raw=<SHA-256 of the
  address as sent>, last - the proof signs it un-escaped and fitted
  another escaping, read as other values) and its secrets are SEALED with
  the pairing's token (LinkSeal: the link site's key, a reader's code, the
  pairing code in the state, the join code and its address, a new admin
  token - all crossed the network in the clear); a server of 65 refuses a
  signed /admin/ call that is not pinned (400), the admin program and a
  remote panel of 65 refuse a server before 65 (ADMIN_SEALED_BUILD). The
  command line and a local panel (X-Link-Token, 127.0.0.1) pin and seal
  nothing. A proof of the admin token is taken ONCE (its nonce kept in the
  settings, "adopted", with the token: the same /admin/adopt call sent
  again paired a program anew after its pairing was ended). A reader's
  words go through Tidy, and a log line is one line (they were logged
  with their line ends and a terminal's escapes). macOS --install-service
  has the USER make the log (root made it and chowned it by its name in
  the user's folder). A body named and not sent is refused; 64
  connections may wait (5); the pairing code's life, the wait after wrong
  codes, uptime and the readers heard go by GetTickCount64 (the wall
  clock); AskClaimed waits its turn (ActivateLock); the settings' save
  looks at fsync and syncs the folder; install.sh refuses an argument it
  does not know, leaves a 90-backlight.rules that is not this rule and an
  /opt/bookpanel without a venv.
- NOT changed, written down in the note: X-Link-Token is still taken for
  /admin/ from any address (link 1 - a secret then goes plain; ASK the
  owner whether 127.0.0.1 only); the same un-escaped proof for the
  readers' calls (/book, /slice - epubunum's Link-protocol 12b, its to
  change); uLibrary's and uSettings' wall-clock times (a list's age, a
  pairing's idle time: shown, nothing decided by them); .DS_Store is
  tracked (git rm --cached .DS_Store - a zip cannot); no tests in the
  repository beyond linktest (the review's were Python, kept outside).
- SEEN HERE (x86-64 Linux, FPC 3.2.2): the server -B, 2 hints (the
  config file's), linktest with the seal's and the pin's vectors; the
  panel -B (113 hints, 10 notes, as 64); THE ADMIN PROGRAM COMPILED AND
  LINKED (Lazarus 3.0, gtk2 - no message from its own units; not run);
  macOS aarch64 by tools/check-macos.sh: exit 0, no message. 37 checks
  against the running server with a client written apart from this code
  (Python: its seal and pin agree with LinkSeal / LinkPinTarget), a
  stand-in link site and a stand-in reader - all passed; uAdminClient
  itself against the server (adopt, a body, a sealed code to the reader,
  the join code opened); bookpanel paired over the network (--adopt,
  --check) and in --sim showing the pairing code it was sent sealed;
  bookpanel local --check; strace of a save (fsync, rename, fsync).
- NOT KNOWN UNTIL THE OWNER'S MACHINES: Windows (not compiled here: the
  changes are in shared code, none in a Windows branch); the admin
  program run (its Activate and reader's code now go through CallSealed);
  the Mac's --install-service (sudo -u for the log: compiled, not run);
  the Pi (aarch64, and 32-bit).

Delivery 66 (on top of e89fb3a "code reviuew fixed 2"): DOWNLOADING
WHILE PLAYING - notes only. Files: notes/download-while-playing.md (new),
notes/kickstarter.md (14.7.2, a fourth question for the spike),
README.md, CLAUDE.md, common/uVersion.pas (66). PANEL_VERSION stays
0.0.65; no code changed.
- The owner 2026-12-12 11:23: a slow server's book downloaded in blocks
  while it plays, played from the reader's copy once there, a progress
  line in the status bar, the same for caching a whole book; 11:27
  "mainly for Pi Pico and Zero 2W", and a skip to a part not downloaded
  goes back to streaming. "yes" to the write-up (11:27).
- In short: bookmanagerd needs nothing (/book with offset and length IS a
  block; /books has size and modified; each call stands alone, so a skip
  is no switch on the server). The reader puts ONE loader in front of
  its player: bytes in the copy from the copy, else fetched and written
  into it - a byte streamed is a byte downloaded, and "back to
  streaming" is the loader finding bytes missing. The downloader: the
  player first (paused under 30 s in hand), 1 MB blocks, from the
  playhead in reading order, started again from a skip's place; the copy
  kept by server id + path + size + modified and checked whole by the
  zip's CRC32s. A Pico's firmware must interleave two transfers to one
  reader (kickstarter 14.7.2 question 4). Optional, not built:
  X-Link-Modified on /book. Section 9 is the text for epubunum's
  Link-protocol.md (another repository: not changed here).
- Said there, not checked: tvOS keeps no lasting storage for an app (a
  whole book there is a cache); the hooks (AVAssetResourceLoader, Media3
  DataSource) are named, not tried; the Zero 2 W's serving speed and the
  owner's books' bitrate are not known.
- The second Zero 2 W with the Display HAT Mini arrived 2026-12-12. Its
  bring-up was given in the chat (64-bit Lite; SPI and the groups; the
  server and the panel built; the first line of ./bookpanel names the
  display; --display hat if the tearing look fails; --flip on). The HAT's
  pins in uPanelHw were checked against pinout.xyz's Display HAT Mini
  page: buttons 5 6 16 24, LED 17 27 22, D/C 9, backlight 13, TE 25, CS
  GPIO 7 (CE1, so /dev/spidev0.1) - all as the code has them. Nothing
  seen on it yet.

Delivery 67 (on top of 66): THE HAT'S FIRST START - GPIO 9. Files:
panel/uPanelHw.pas, panel/uPanelUi.pas (PANEL_VERSION 0.0.67),
panel/install.sh, panel/README.md, CLAUDE.md, common/uVersion.pas (67).
Server and admin/ unchanged.
- SEEN (the owner, 13:44, the second Zero 2 W with the Display HAT Mini,
  build 65 or 66's panel): "no Display HAT Mini: GPIO lines not had
  (error 22)" - the FIRST line request, D/C (9) and backlight (13).
- THE CAUSE (read, matched by others' reports, not yet seen fixed here):
  dtparam=spi=on gives GPIO 9 to SPI0 as its MISO; the HAT wires it as
  the display's D/C; today's kernels refuse a GPIO a pin mux holds, and
  pinctrl's pin_request answers EINVAL, not EBUSY (a Pi 5 user of the
  same HAT family: dmesg "pin gpio9 already requested by ...spi; cannot
  claim"). Pimoroni's own Python stack meets the same (gpiodevice). The
  fix used by others: dtoverlay=spi0-2cs,no_miso (SPI0 and both chip
  selects without the MISO). The owner was given the line to add by hand
  at 13:4x, with `pinctrl get 9` to check after the reboot.
- Changed: a GPIO request raises EGpioLines (with its errno); THat says
  EINVAL on the D/C line in words (the overlay, the reboot, install.sh
  adds it) - still "display not found", exit 3. install.sh, on the HAT's
  branch, appends "[all]" + dtoverlay=spi0-2cs,no_miso to config.txt
  when no spi0-2cs line has no_miso (a spi0-2cs line of the owner's own
  without it is left, and said) and asks for a reboot. The README's
  claim that the look takes GPIO 9 from SPI0 (64's review, "not changed,
  written down") was read from code, never seen, and is wrong on today's
  kernels: corrected.
- SEEN HERE (x86-64, FPC 3.2.2): the panel -B, hints and notes the same
  123 lines as 66's at -vewhn, made fresh from both; --sim runs; the
  installer's overlay step run on a stand-in config.txt (added once, not
  twice).
- NOT KNOWN UNTIL THE ZERO: that the overlay frees GPIO 9 there (kernel
  of trixie); everything after it on the HAT - the tearing look on GPIO
  25, the picture, the buttons, the LED (all as before: never run).

Delivery 68 (on top of 67): A PICTURE OF THE PANEL'S SCREEN. Files:
panel/bookpanel.lpr, panel/uPanelUi.pas (PANEL_VERSION 0.0.68),
panel/README.md, CLAUDE.md, common/uVersion.pas (68).
- SEEN (the owner, 14:04): delivery 67's overlay by hand - `pinctrl get
  9` "ip -- | lo // GPIO9 = input" after the reboot, and the panel
  "Working..." on the Display HAT Mini: ITS FIRST START. What he saw of
  the picture, buttons and LED: not said yet. He asked how to join the
  link site from the panel - told: Server, Link site, Join (build 59,
  there already); not yet tried on the real site.
- 14:14 "How do I grab panel?": SIGUSR1 (pkill -USR1 -x bookpanel)
  writes the screen, drawn afresh by Render (the HAT's ST7789 cannot be
  read back), to /tmp/bookpanel-screen.png and says so on stdout.
  TPanel.Loop(var AStop, AGrab). A panel before 68 ends on SIGUSR1 (its
  default) - said in the README. WHERE: changed by 69.
- SEEN HERE (x86-64, FPC 3.2.2): -B at -vewhn, the same lines as 67's but
  one hint fewer (OnSignal's parameter is used now); --sim, SIGUSR1: the
  panel went on, the PNG written (320 x 240, "Not paired").

Delivery 69 (on top of 68): THE GRAB WHERE fpcReader PUTS ITS GRABS (the
owner 14:19: "This is different from how HyperPixel did it - that put the
png in panel's folder"). Files: panel/uPanelUi.pas (PANEL_VERSION
0.0.69), panel/bookpanel.lpr (a comment), panel/README.md, .gitignore,
CLAUDE.md, common/uVersion.pas (69).
- fpcReader 0.0.23's grab (read in its repository): logs/screen-
  YYYYMMDD-HHNNSS.png beside the program, its uLog falling back to
  $XDG_STATE_HOME (else ~/.local/state)/fpcreader. bookpanel now the
  same: logs/ beside the program, else ~/.local/state/bookpanel/ (the
  service runs /usr/local/bin/bookpanel, not the user's to write in); a
  name a second, so grabs are kept; "bookpanel: grab: <file>" on stdout.
  panel/logs/ in .gitignore.
- SEEN HERE (x86-64, FPC 3.2.2): -B at -vewhn, the same lines as 68's;
  --sim, SIGUSR1 twice: two PNGs in panel/logs/, the panel went on; the
  program in a folder not the user's (as nobody): the PNG in
  ~/.local/state/bookpanel/.

Delivery 70 (on top of 69 - 609fe9e "HAT Grab" is 66 - 69, checked
file by file against GitHub at 14:26): THE LINK SITE FIRST. Files:
panel/uPanelUi.pas (PANEL_VERSION 0.0.70), panel/README.md,
server/uActivate.pas (its log line's words), CLAUDE.md,
common/uVersion.pas (70).
- SEEN (the owner, 14:24, a grab of 69 - THE GRAB WORKS on the HAT):
  the start of "ZeroHat", server 0.0.66, 2 books, 192.168.1.176:47821.
  14:26 "There's no Join"; told: Server, then Link site, then Join. 14:36:
  "That's an emmensly stupid place to put it - if bookmanagerd is running
  and unlinked then that screen should be the first thing the user sees".
- Now: OfferSite, at the first state of each run that has "site": in no
  account, the Link site screen is pushed over the start (a code waiting
  goes over it: CheckCode after), the start's choice set to its Link site
  row for Back. Once a run (FSiteOffered): Back is not undone by the next
  state; a Leave does not bring it back. The start has a row hkSite -
  FIRST, "Link site - join" / none (amber), while in no account; after
  Server, "joined" (green), once in one. A join done pops the Join screen
  AND the Link site screen under it: the start, with the toast. The
  server's "not activated" log line points at the panel's start, not
  "Server, Link site".
- SEEN HERE (x86-64, FPC 3.2.2): both -B, no new messages (the panel's
  as 69's); bookmanagerd --server with a fresh settings folder and
  bookpanel --sim on the same machine: the first screen the Link site
  (none, Join); Back: the start, "Link site - join" chosen; X, X: THE
  REAL link.epubunum.com GAVE A CODE (from this workspace - the server
  logged "a code was asked for ... good for 10 minutes"; the QR and the
  code shown); not typed here (a throwaway server).
- SEEN (the owner, 14:39, by 59's way - Server, Link site, Join - on the
  Zero with the HAT): "On the bright side it links without any issues" -
  59'S JOIN WORKS AGAINST THE REAL link.epubunum.com (the code, the claim
  on the site, the panel's checks, "Joined"). OpenSSL on that Zero: no
  trouble said (libssl-dev was in the bring-up's apt line).

Delivery 71 (on top of 70): A DOWNLOAD TIMED IN THE SERVER'S LOG (the
owner 14:42: "We want to time a download - will it get logged or do I
just time it manually?" - it was not logged). Files: server/uServer.pas,
CLAUDE.md, common/uVersion.pas (71). Panel and admin/ unchanged.
- A whole /book (no length - from an offset to the end) is a
  TWindowStream with TimeAs: when fphttpserver frees it (its last byte
  written to the socket, or the connection gone) one line: "book: <file>
  to <client> - N MB in S s, R MB/s (M Mbit/s)", or "- stopped after X of
  Y MB, S s, R MB/s". (from N MB) when it began at an offset. A block of
  a streamed book (with length) and /slice are NOT logged - many of them.
  The bytes counted are those read from the file: on a stop, up to the
  socket's buffers more than the reader got (seen: 26.9 MB "sent" to a
  curl that had about 20).
- SEEN HERE (x86-64, FPC 3.2.2): -B, no messages; a 200 MB test EPUB by
  curl with the command line's local token from 127.0.0.1: unlimited
  (0.1 s), limited to 20 MB/s from 100 MB (the log 4.6 s, curl 4.73 s),
  a curl killed after 2 s ("stopped after"), a 1 MB block (no line).
- NOT KNOWN: which readers download by a whole /book and which by blocks
  (a reader that fetches blocks leaves no line) - the first Zero timing
  will say.

Delivery 72 (on top of 71): THE ZERO 2 W TIMED - notes only. Files:
notes/download-while-playing.md, CLAUDE.md, common/uVersion.pas (72).
- SEEN (the owner, 14:45 - 14:53, timed by hand): an 842 MB book, a
  plain download, bookmanagerd 69 on the second Zero (the HAT's) to the
  SHIELD TV, "player 756": 14:43:02 - 14:48:43, 341 s, 2.47 MB/s (2.59
  if MiB), about 20 Mbit/s. In the note's section 1 table; its open
  question about the Zero's speed taken off. The server was 69: no log
  line (71's), so whether the SHIELD's reader fetches a whole /book or
  blocks is still not known. Whether the panel's screen was on: not said.
- He asked which player and server download-while-playing needs: told
  none yet - a proposal (66); bookmanagerd needs nothing new, every reader
  needs the work, in its own repository. "No rush - as you say it's a
  proposal."

Delivery 73 (on top of 72): BOOKS THAT ARE NOT WHOLE - notes only.
Files: notes/books-not-whole.md (new), notes/download-while-playing.md
(the books' bitrate), README.md, CLAUDE.md, common/uVersion.pas (73).
PANEL_VERSION stays 0.0.70; no code changed.
- The owner 2026-12-12 20:03: "Make notes in these discoveries for
  fpcBookManager"; 20:01: "that's an important consideration for uploads
  to a server". Written from the session that began ReaderWebOS (the LG
  TV's reader - its own repository and CLAUDE.md).
- WHAT WAS SEEN: he copied seven books to the second Zero (the HAT's,
  build 66) by SFTP (FileZilla Pro) from about 18:20; "a couple" failed
  and their parts stayed in the book folder under the books' names; the
  LG probe met one at 19:29, listed at 414 MB of about 1.17 GB, its end
  no ZIP's ("not a ZIP"). uLibrary lists every .epub by name at the
  size it has and never opens one: A BOOK STILL ARRIVING, AND ONE LEFT
  BY A FAILED COPY, ARE LISTED AND SERVED. The Delphi server the same
  (read: uLink's LinkIsBookFile).
- THE NOTE: what happened; what the server does (read at 72); what a
  reader meets; a table of the ways a book arrives and which are safe
  today (rsync is: its dot name while a file arrives - seen here,
  3.2.8; SFTP, scp, a share are not; a folder beside and `mv` is);
  PROPOSAL A - the library leaves out a file whose end is no ZIP end
  record (one 64 KiB read a new or changed file, kept by path + size +
  modified; MayGet the same; a log line, "M not whole" for the admin
  program and the panel); section 6 - serving while receiving, NOT
  KNOWN (the TV was very probably streaming from the Zero through the
  copy; nothing shows it broke it; how to find out); proposal B - what
  it adds to the upload receiver (kickstarter.md 5.2); the text for
  epubunum's Link-protocol 7; and section 9, what else that day showed
  of this server.
- SEEN THAT DAY, OF THIS SERVER (the note's 9; README's "Not yet known"
  has the first): 6a END TO END - a reader asked build 66 for a code,
  BOOKPANEL SHOWED IT on the Display HAT Mini, typed on the TV, paired,
  link 2 proved, /books, /book and /slice signed and played; a web
  reader on that LG TV needs NO CORS from bookmanagerd (builds 46, 50,
  66 as they are); times from the Zero.
- README: "Running the server" says a book is listed from its first
  byte and how to copy safely meanwhile; the notes' row; "Not yet
  known" gains why the copy failed.
- NOT KNOWN: why the transfers failed (FileZilla's words not sent, the
  card's space not looked at); the second copy's outcome (he began it
  19:59, with the leftovers still listed); what the other readers do
  with such a book.
- ASKED, not answered: proposal A as a delivery of its own (with or
  without the admin program's and the panel's count)? The same in the
  Delphi BookManager?
- SEEN HERE: the server -B on x86-64 Linux, no message; linktest "all
  right" (only the build number changed in code).

Delivery 74 (on top of 73): THE BOOKS AS ONE VOLUME A PC SEES - notes
only. Files: notes/kickstarter.md (5.5 new; a line each in 6, 12.6,
13.4; sources), CLAUDE.md, common/uVersion.pas (74). PANEL_VERSION
stays 0.0.70; no code changed.
- The owner 2026-12-12 20:23 - 20:34 (his words are in 5.5): the box's
  card with a read-only system and an exFAT partition as the books
  folder, loaded on any PC; in an image of our own the system hidden,
  only the exFAT seen, so that a user may even format what he sees; "It's
  only necessary to guard from newbie mistakes" - a whole-card formatter
  is for the instructions. 22:05 "OK" to writing it into this note.
- 5.5: why it is wanted (the Zero's 2.5 MB/s; a carried book is whole);
  the line drawn; the card's four kinds of partition (boot FAT - must
  not show; system; a small journaled STATE partition for the settings,
  whose tokens must never lie on a volume a PC reads; BOOKS exFAT, the
  one drive seen) - the books mounted read-only while only a PC writes
  them, made at the first start, found by partition number (a Format
  makes label and id anew), a volume the box cannot read said on the
  panel with an offer to make it exFAT; THE EXPERIMENT that must come
  first (does any layout hide the Zero's boot FAT from Windows and
  macOS and still boot: MBR hidden types, GPT with EFI System or
  Microsoft's hidden / no-drive-letter attributes, the books partition
  first); and if none does - the box as a USB drive (the Zero's port as
  a device, Linux's mass storage gadget: the PC sees the books volume
  and nothing else exists for it), a USB stick, the Pico model.
- READ for it (the note's Sources): Raspberry Pi's boot folder page and
  OTG paper, Microsoft's GPT attributes, the kernel's mass storage
  gadget page; a community report for the Zero 2 W's ROM. NOT KNOWN,
  each said so in 5.5: whether the Zero 2 W's ROM reads a GPT or minds
  a partition's type or place; what Windows 11 and macOS show of such a
  card and offer at Format; whether exFAT can be grown in place; the
  default view of a Mac's Disk Utility. Nothing was tried: there is no
  Zero, no card and no Windows or Mac here.
- OFFERED in the chat and in 5.5, not decided: the gadget way beside or
  instead of the carried card; where uploads (5.2) land.
- SEEN HERE: the server -B on x86-64 Linux, no message; linktest "all
  right" (only the build number changed in code).

Delivery 75 (on top of 74): THE PANEL'S POWER OFF - notes only:
notes/panel-power-off.md (new), CLAUDE.md, common/uVersion.pas (75).
PANEL_VERSION stays 0.0.70; no code changed.
- WHY (the owner 2026-12-14, in a ReaderWebOS session): 21:39 "Panel
  needs a Power Off option"; 21:51 the Presto comes tomorrow and "Can
  you add to fpcBookManager's repo a note about this so I can do that on
  another session instead".
- THE NOTE: a Power off row last on the home screen, a confirming screen
  (a local action - TConfirmScreen takes a server job), `sudo -n
  systemctl poweroff`, one sudoers line by install.sh; not in a desktop
  window; Restart asked, not answered. Also: "Pairing by the code" flips
  on one OK (one of his Pis had it off that evening); the 403's words when
  it is off ("has no screen and pairs through link.epubunum.com only")
  are wrong for a Pi with a panel.
- Nothing decided; no code.

Delivery 76 (on top of 75): A HANDOVER FROM READERWEBOS'S SESSION -
notes only: CLAUDE.md, common/uVersion.pas (76). PANEL_VERSION stays
0.0.70; no code changed.
- WHY: the owner 2026-12-15 08:48 (in a ReaderWebOS session): "write up
  handovers so I can change session and sync all git repos".
- THE LG TV READER 1.0.53 IS SUBMITTED TO LG's store (2026-12-15). It
  pairs with bookmanagerd by the six-digit code (link 2), lists, reads by
  /book and plays by /slice - NO SERVER CHANGE was needed for it. On the
  screen a server is a "Private Server", never "BookManager".
- FIRST HERE (delivery 75's notes/panel-power-off.md, all three from
  2026-12-14): the panel's POWER OFF; "Pairing by the code" flipping on
  ONE OK (a confirm, or a plainer "off"); the 403's words when code
  pairing is off (server/uServer.pas DoPair and the second refusal near
  line 1305 say "this BookManager has no screen and pairs through
  link.epubunum.com only" - wrong for a Pi with a panel; wanted: "pairing
  by code is switched off on this BookManager - turn on Pairing by the
  code on its panel, Offer a 6-digit code in the admin program, or
  bookmanagerd --code-pairing on"). The TV reader says it itself since
  its zip 41.
- ALSO OWED (from ReaderWebOS's notes, older): the Pi Zero once answered
  a signed /book with 401 "not paired" while books were being copied onto
  it, and was right a minute later (the settings read while being
  written?); a reader's /pair to a server of build 50 left a code that
  showed nowhere (the admin program refuses servers before 65 - it should
  SAY so where the code would be); the admin program's "Find" only hears
  announcements - it has no look by address, so the Windows machine never
  finds the Mac (Epubunum zip 671's finding) - to offer there.
- FOR A PRIVATE LIBRARY'S BOOKS (no server change): a book whose .m4b
  carries a picture track (chapter pictures as video) never plays on LG
  TVs (ReaderWebOS notes/webOS.md 9ae) - EpubBuilder's to strip
  (Epubunum zip 807); a book with very long chapter files starts slowly
  there (9af).
- SEEN HERE: nothing built - notes only.

Delivery 77 (on top of 76): THE RESTOUCH 3.5 ON THE PICO PLUS 2 W -
notes only: notes/kickstarter.md (14.8 new, 14.3's row, sources),
notes/panel-power-off.md (5: a second Pico with a card), CLAUDE.md,
common/uVersion.pas (77). PANEL_VERSION stays 0.0.70; no code changed.
- WHY (the owner 2026-12-15): 13:26 would Waveshare's
  Pico-ResTouch-LCD-3.5 do for a Pico panel + server; 13:30 he has one
  and a Pimoroni Pico Plus 2 W upstairs; 13:34 "yes" to noting it - two
  128 GB SD cards come this evening, the Presto any time now.
- IN SHORT: it fits the Plus 2 W (no pin shared with its PSRAM, radio or
  BOOT; 8 MB of PSRAM holds a whole frame). Its card is wired for SDIO
  on pins no SPI block can drive: a PIO driver. The SAME CHIP, RADIO and
  PSRAM as the Presto with a screen that keeps its own picture - so the
  two side by side say what the Presto's fed screen costs (14.7.5). The
  128 GB cards are exFAT as they come: FAT32 them on the Pi 5 for the
  spike. The order: Presto in MicroPython, the Plus 2 W alone (from
  PSRAM), the ResTouch by Waveshare's C demo, then the real spike in C.
- SAID, NOT CHECKED: Waveshare's "SPI0" against GPIO 10 - 12 (SPI1's);
  carlk3's driver on these pins; MicroPython's FAT without exFAT;
  exFAT's licence for a firmware.
- SEEN HERE: the server -B on x86-64 Linux and linktest (only the build
  number changed in code).

Delivery 78 (on top of 77): THE PICO FIRMWARE HAS A REPOSITORY -
notes only: notes/kickstarter.md (14.5, 14.8.5), CLAUDE.md,
common/uVersion.pas (78). PANEL_VERSION stays 0.0.70; no code changed.
- WHY (the owner 2026-12-15): 14:05 the Plus 2 W on the ResTouch lit
  (backlight), a 32 GB card in it; the Presto came, its demos running;
  14:09 "this should go in a new repo? Pascal (specifically fpc does
  support Pico) but C/C++ seems a better fit after Python tests"; 14:16
  WhisperBooks/PicoPanel made (empty).
- NOW: 14.5 says it is decided - C/C++ on the Pico SDK, PicoPanel - and
  why not Free Pascal (the WiFi stack and the boards' drivers are C/C++);
  "nothing solid found" for FPC is put right as the owner said it.
  14.8.5's order moved to PicoPanel's notes/spike.md.
- PICOPANEL'S DELIVERY 01 (a zip of its own, PicoPanel-01-spike.zip):
  README, CLAUDE.md, the timing tests (speedtest.py; speedtest_c, built
  here for both boards with SDK 2.3.1), notes/spike.md,
  notes/toolchain.md. Its CLAUDE.md is where the Pico work goes on.
- SEEN HERE: the server -B on x86-64 Linux and linktest (only the build
  number changed in code).

Delivery 79 (on top of 78): EXFAT'S LICENCE - notes only:
notes/kickstarter.md (5.5's BOOKS partition, 14.8.4), CLAUDE.md,
common/uVersion.pas (79). PANEL_VERSION stays 0.0.70; no code changed.
- WHY (the owner 2026-12-15 14:36): Wikipedia - Microsoft: "a license is
  required in order to implement exFAT and use it in a product or
  device", open source or not.
- CHECKED (Microsoft's licensing pages): exFAT is Microsoft-patented and
  licensed (over 100 companies; or through SEGGER, Paragon, Tuxera); the
  Linux kernel's driver (5.7 on) is "covered under the GPLv2 license".
- SO: the Zero box's exFAT books partition (5.5) stands on Linux's own
  driver and exfatprogs - never exFAT code of ours. The Pico firmware:
  FAT32 only (PicoPanel delivery 03).
- SEEN HERE: the server -B on x86-64 Linux and linktest (only the build
  number changed in code).

Delivery 80 (on top of 79): THE PICO'S FIRST NUMBERS - notes only:
notes/kickstarter.md (14.8: the board on the ResTouch has no WiFi; the
first numbers, pointed to PicoPanel), CLAUDE.md, common/uVersion.pas
(80). PANEL_VERSION stays 0.0.70; no code changed.
- WHY (the owner 2026-12-15): 16:32 the ResTouch's board was a Plus 2,
  not a Plus 2 W; 17:37 - 18:18 the Presto and a Plus 2 W timed
  (PicoPanel delivery 04, notes/spike.md 4).
- SEEN HERE: the server -B on x86-64 Linux and linktest (only the build
  number changed in code).

Delivery 81 (on top of 80): AUDIOBOOKS LISTED AND SERVED - .m4b, .m4a, .mp3
beside .epub. Files: server/uLibrary.pas, server/uServer.pas,
server/bookmanagerd.lpr, admin/uAdminMain.pas, panel/uPanelUi.pas
(PANEL_VERSION 0.0.81), common/uVersion.pas (81), README.md,
notes/Admin-protocol.md, notes/books-not-whole.md, CLAUDE.md.
- WHY (the owner 2026-12-19 15:29): "now needs to be aware of audiobooks as
  well as epub - check the new notes/ in Epubunum in particular". Built to
  epubunum's notes/Link-protocol.md 7 (its zip 817) and
  notes/ui-audio-only.md; its notes/audiobooks.md is the OLDER note that
  ui-audio-only.md replaced. The same as PicoPanel's 73 - 74.
- uLibrary.BookTypeOf IS THE ONE PLACE that says what is a book, and its
  type. /books has no field for the KIND (the reader goes by the name's
  end) and an entry for EVERY .mp3 file (the reader puts a folder's
  together). Every rule of before holds for them: no dot names, no links,
  inside a book folder only.
- uServer: a whole /book is sent as its own type (was application/epub+zip
  for all); /slice without type= is audio/mpeg for an .mp3.
- COUNTS: "books" is both kinds, the .mp3 files of one folder ONE book (a
  folder of 60 parts was not to say 60); "audiobooks", new in the state,
  how many of them. The log, --status, the admin program's Library tab and
  the panel's Library screen say it when there are any. A guess by the
  folder: the server reads no tags. Admin program and panel of before work
  with it, and these with a server of before.
- NOT DONE, WITH WHY: cover.jpg / folder.jpg beside an audiobook is 404.
  The Delphi reader ASKS for it (uReaderCovers.AudioPicture: nine names by
  /book when the files hold no picture), but no call of the link gives a
  file that is no book: the link's note says how first (PicoPanel's
  handoff-epubunum.md 11 says the same). ASK the owner.
- READERS THAT DO NOT KNOW THEM (a Delphi one before 0.0.816, ReaderTVOS,
  ReaderVega, ReaderWebOS) are given them too: books they cannot open.
- notes/books-not-whole.md: its proposal A must not be built for audio as
  written (no ZIP end) - said there.
- SEEN, NOT CHANGED: /admin/browse counts a link to a book, which is
  neither listed nor served (so before 81 too).
- SEEN HERE (x86-64 Linux, FPC 3.2.2): the server, linktest and the panel
  -B, the admin program by lazbuild (compiled, not run): no message that 80
  has not; macOS aarch64 and x86_64 by tools/check-macos.sh: exit 0. 64
  checks against the running server over link 2 (a reader paired by the
  code; signed /books, /book, /slice): the list, every file whole, a block
  and a Range byte for byte, the types, and 404 for a link, dot names, .aax,
  .txt, cover.jpg, a path out of the folders. epubunum's OWN uAudioBook.pas
  (0.0.819), built with FPC over /book blocks: an .m4b's three chapters by
  name, title, author and reader; "Dune 1, 2, 10.mp3" one book in that
  order; two single .mp3 files of one folder two books. The panel in --sim.
- NOT KNOWN UNTIL THE OWNER'S MACHINES: a real reader playing one from this
  server; a long .m4b from the Zero 2 W (its index is fetched whole before
  the first sound - 6 - 12 MB for 29 hours, PicoPanel's spike.md 39); the
  admin program's line; Windows.
- OWED TO epubunum's notes (its own zip): Link-protocol.md 5, "404 ...
  unless the path is an .epub" -> a book, .m4b / .m4a / .mp3 too;
  ui-audio-only.md 8's end and 9.4 ("no server of ours lists them"):
  bookmanagerd does since 81, the PicoPanel since 73; the Delphi
  BookManager (uLink's LinkIsBookFile) does not.

Last number used: 81
