# bookpanel - code review, 2026-12-11

A review of `panel/` (bookpanel) as it stood at 3f800d5 "Presto handover"
(repository build 63, PANEL_VERSION 0.0.59), and what delivery 64 changed
because of it. The owner asked for the review (17:16) and then "fix +
document" (17:58).

How it was done: all of `panel/` read (about 8,000 lines), with the server
calls it makes read in `server/uServer.pas`, `server/uActivate.pas` and
`common/uLinkSite.pas`. Built with FPC 3.2.2 (x86-64 Linux) and run in
`--sim` against a real bookmanagerd on the same machine, started by hand;
the join code against a stand-in link site (a short Python script kept
outside the repository, as in delivery 59). Where a test was run against
build 63 and build 64 side by side, it says so.

**What still wants the Pi** (nothing here has a GPIO chip, SPI, DRM or a
touch panel): the HAT and HyperPixel paths themselves, the boot-time
retry on a real start, the 32-bit build (`KernelCheck`'s new
`input_event` number for 32-bit is 16 - read from the kernel's header,
not compiled for 32-bit here).

## Summary

| # | Finding | Weight | Delivery 64 |
|---|---|---|---|
| 1 | `--display hat` drove the HyperPixel's pins | worth fixing | fixed |
| 2 | An HTTP error from the server left old data up, unsaid | worth fixing | fixed |
| 3 | One failed look at the server threw the screens away | worth fixing | fixed |
| 4 | A join-code check could hold the panel still for up to 30 s | worth fixing | fixed |
| 5 | The row chosen moved when rows came and went above it | worth fixing | fixed |
| 6 | A power cut could lose the panel's pairing | lower | fixed |
| 7 | At boot, a display that came late was never looked for again | lower | fixed |
| 8 | After a pairing or an unpairing, `Pop` could take off the wrong screen | lower | fixed |
| 9 | SIGHUP (an ssh session dropping) killed the panel without its ending | lower | fixed |
| 10 | The HAT's look takes GPIO 9 (SPI0's MISO) on any Pi with SPI on | lower | documented |
| 11 | Found while testing 4: the local client sent a POST twice after a timeout | worth fixing | fixed |
| - | Nits (below) | nit | most fixed |

The design held up: each call is a `TPanelJob` whose answer the panel
handles, never a screen; one `Busy` guard keeps buttons out while a call
the user waits for is on its way; the local token goes nowhere before the
server's proof; the state file is renamed into place; the kernel's
structures are checked; the QR code's tables agree with the standard
(level M, versions 1 - 10). The findings are almost all about failure:
what the panel does when something does not answer.

## 1. `--display hat` drove the HyperPixel's pins

**Was:** in `FindDisplay` (uPanelHw.pas) `DpiPins` was set only inside the
`auto` / `hyperpixel` branch. With `--display hat` - which is KEPT in
panel.json - the device tree was never looked at, and `THat.Create` took
GPIO 9 and 13 as outputs even with the HyperPixel's overlay set. An SD
card or a panel.json moved from a HAT box to a HyperPixel box would break
the HyperPixel's picture until a restart. README promised "never driven
while this overlay is set".

**Now:** the overlay (and the Square's) is looked for whatever was asked.
`hat` with an overlay there is "display not found" (exit 3), with why:
"--display hat is set, but a HyperPixel 4's overlay is in the device tree
and has the HAT's pins ...".

**Seen here** (a fake device tree on tmpfs over /sys/firmware, a fake
/dev/spidev0.1, `unshare -m`): build 63 went on to the HAT ("no GPIO chip
of the 40-pin header" - on a Pi it would have taken the pins); build 64
refused with the reason above.

## 2. An HTTP error from the server left old data up

**Was:** `TPanel.NoteError` returned at once for any failure whose status
was not 0. A poll answered 403, 500, a second 401 (local), or with
something that is not JSON changed nothing: the last good state stayed on
the screen indefinitely, no "not reached", the LED not red. With a
pairing code showing, its screen stayed, the LED blinked blue and the
screen never slept.

**Now:** every failed poll counts (`PollFailed`), with its status in the
reason ("the server answered 500: ..."). A state not fresh is said in the
status line (`StaleText`: "no answer - asking again", or "no answer for N
s" once it is more than 12 s old with no call of the user's on its way).
A code in a state not fresh no longer keeps the screen awake.

**Seen here:** the status-0 path (server stopped). The HTTP-error path
goes the same way through `PollFailed`; no server here answered
/admin/status with an error, so its wording was not seen on the screen.
"no answer for N s" was not seen either: a frozen server (SIGSTOP) ended
in refused calls here, which take the three-failures path.

## 3. One failed look threw the screens away

**Was:** any status-0 failure of a poll (or a log call) replaced the whole
stack with the start and "Server not reached". A half-typed reader code or
a join code shown was gone. In remote mode it took one timeout: `Call`
dropped its client, so the next poll looked for the server again (3 s of
UDP) and proved again. WiFi on a Zero 2 W stalls often enough for that.

**Now:** the offline screen comes after `FAILS_OFFLINE` (3) failed polls
in a row - at once while nothing has come since the start, and at once
when the panel is not paired. It is pushed OVER the screens there
(`GoOffline`); when the server answers it is taken off (`DropOffline`) and
the panel is where it was. A log call that fails no longer says anything
about the server (the poll does).

**Seen here** (side by side, the server killed while Library was shown,
started again 9 s later): build 63 - "Server not reached" at the first
failure, then back to the START. Build 64 - "no answer - asking again" in
the status line, "Server not reached" after the third, then back to
LIBRARY.

## 4. A join-code check could hold the panel still

**Was:** `/admin/site/check` went into the same one-at-a-time queue as the
2 s poll, with `ADMIN_TIMEOUT_SITE` (60 s). When the link site was slow or
not reached, the server's own call took up to 15 + 15 s, and the poll and
every call of the user's waited behind it. The join screen was drawn only
when a state came, so its time left stood still.

**Now:** a check gives up after `CHECK_TIMEOUT` (8 s); after one that did
not work the next waits `CHECK_AFTER_FAIL` (15 s) from its answer, not
from its asking; the screen says "site slow - retrying" (the line
moved up 6 px with the code's second half: it was cut by the HAT's bottom
row). The join screen is drawn as time passes (the loop's tick,
like the pairing code's). Asking for a code (Join, New code) and Leave
keep the long timeout: the user waits for those on purpose.

**Seen here** (side by side, the stand-in site's status.php made to take
25 s, codes of 55 s): build 63 - "51 s left" for 15 s, the panel standing
still. Build 64 - 49, 43, 39, 36, 33 s left, one check given up and
asked again; both joined at the same moment when the site said claimed.

## 5. The row chosen moved under the user

**Was:** lists kept the chosen row by its place (`Sel`). The start's
"Code for ..." row comes and goes at the top, so the choice moved onto
another row. One way it bites: Hide a code, move down to Library; the
reader uses the code, the row goes, and the choice is now on "Pairing by
the code" - OK turns it off, with no question. The readers list did the
same as readers opened and closed their link panels: OK could ask the
wrong one.

**Now:** a row has a `Key` (start: `code`, `paired`, `library`, ...;
readers: their id; pairings: their id), and `TListScreen` keeps the key
chosen (`Follow`, `Remember`). When the chosen row goes, the one in its
place is chosen.

**Seen here** (side by side, a test reader asking for a code with
`POST /pair`, the code hidden, Down once, then the code used up by five
wrong codes): build 63 - the choice jumped onto the code row when it came,
and when it went the choice was on Library though the user was on Paired
devices. Build 64 - the choice stayed on what the user chose throughout.

## 6. A power cut could lose the pairing

**Was:** `TPanelState.Save` renamed without `fsync`; a power cut at the
wrong moment could leave an empty file. The constructor then quietly made
a new state with a new client id and wrote it over the old file: the
token gone, and the server seeing a new device. That matters for the box
in notes/kickstarter.md, which is unplugged rather than shut down.

**Now:** the new file is flushed before the rename and the folder after
it. A file that is there but is not JSON is never written over: it is
kept as `panel.json.broken` (mode 600 - it may hold the token), said on
stderr, and the panel starts unpaired. A file that cannot be READ (its
permissions) is left alone, as before. `ReloadState` reads another
bookpanel's changes read-only and ignores a file that is not JSON.

**Seen here:** a cut-off file and an empty one each moved to `.broken`
with the message; strace of a save: fsync, rename, fsync.

## 7. At boot, a display that came late was never looked for again

**Was:** the display was looked for once; the service has
`RestartPreventExitStatus=3`, so if the touch panel, spidev or DRM came
after bookpanel started, it stayed off until someone restarted it.

**Now:** when the system has been up less than 2 minutes, "display not
found" is looked for again every 2 s for up to 20 s (`BOOT_WAIT_MS`), with
one line saying so; at any other time it gives up at once, as before.
"In use" (exit 4) is not waited for.

**Seen here:** /proc/uptime bound to "30.00" - 20 s, then exit 3; the
real uptime - at once.

## 8. `Pop` after an answer

**Was:** `jaReaderPaired` and `jaUnpaired` popped the top screen. The
state in the same answer had just gone through `CheckCode`, which may
push a code screen - then that was popped instead.

**Now:** `DropTop(TCodeEntryScreen)` and `DropTop(TPairingScreen)` take
off the topmost of that kind. **Seen here:** a pairing ended from the
panel - back on Paired devices with its toast.

## 9. SIGHUP

**Was:** only SIGTERM and SIGINT were caught, and only after the display
was set up. An ssh session that dropped (the owner runs the panel by
hand over ssh) killed it without `Close` and the display's own ending - the
HyperPixel's mode and backlight not given back.

**Now:** SIGTERM, SIGINT, SIGHUP and SIGQUIT, set before the display is
looked for. **Seen here:** SIGHUP to a running sim - exit 0, last frame
black.

## 10. The HAT's look takes GPIO 9

Not changed - written down in panel/README.md. To ask the ST7789 for its
tearing signal the panel must drive D/C (GPIO 9) and send its start to
`/dev/spidev0.1`. GPIO 9 is also SPI0's MISO. Let go of, a GPIO line stays
a GPIO input, so on a Pi whose SPI is on for another board that reads over
SPI0, that board stops reading until a restart. bookpanel is meant for a
Pi of its own; `--display hyperpixel` or `desktop` skips the look.

## 11. Found while testing 4: a POST sent twice

**Was:** `TLocalClient.Call` (the server on the same Pi) caught ANY
failure, found and proved the server again, and sent the call again. A
call that timed out after it reached the server was made twice: the site
check above took 8 + 8 s and made two calls to the site; a reader's code
(`/admin/reader/confirm`) or a site code (`/admin/site/code`) could be
too.

**Now:** sent again only when nothing went out (`ESocketError`:
seHostNotFound, seCreationFailed, seConnectFailed, seConnectTimeOut - the
server started again on another port) or when the call only asks (GET). A
401 is still answered by proving again and sending again (the server
refused it, so nothing was done). **Seen here:** the test of 4 again -
one call to the site per check.

## Nits

- **Fixed** - the log screen wrapped all 300 lines at every picture; now
  only when lines come (`TLogScreen.Changed`, `FWrapped`).
- **Fixed** - `TPanelFont.Glyph` looked down a list for every character;
  the first 256 code points now go straight to theirs (`FLow`).
- **Fixed** - `KernelCheck`'s `input_event` size was worked out from the
  record itself (`2 * SizeOf(PtrInt) + 8`) and so could never be wrong;
  now the kernel's own number for each CPU (24 / 16). README no longer
  says the structures are checked "against the headers" at run time: they
  are checked against numbers written down from gcc.
- **Fixed** - `ReloadState` noticed another bookpanel's change by `FileAge`
  (whole seconds): two changes in one second could be missed. Now
  `FileStamp`: inode, time to the nanosecond, size.
- **Fixed** - `--check` would crash on a status without `paired` or
  `readers` (`Get(..., TJSONArray(nil)).Count`); now `ArrCount`.
- **Not changed** - `PanelClientName` says "Display HAT panel on ..." on
  the HyperPixel and the desktop too. It is the name a pairing is made
  under, shown in the admin program: the owner's to choose (ask).
- **Not changed** - the worker thread is not waited for at the end (`Halt`
  while it may be inside a socket call). Harmless so far; a crash at exit
  is possible in principle.
- **Not changed** - the busy box (a call the user waits for) has no way
  out: up to 12 s for a reader, 60 s for the first Join or Leave.
- **Not changed** - the HyperPixel is drawn straight into the buffer on
  screen (no second buffer, no page flip): a change can tear. Not seen
  as a problem on the Zero.

## Files of delivery 64

panel/bookpanel.lpr, panel/uPanelUi.pas (PANEL_VERSION 0.0.64),
panel/uPanelLink.pas, panel/uPanelHw.pas, panel/uPanelKernel.pas,
panel/uPanelGfx.pas, panel/README.md, README.md, CLAUDE.md,
common/uVersion.pas (64), and this note. The server, admin/ and
install.sh are unchanged.
