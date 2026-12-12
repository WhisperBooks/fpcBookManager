# bookpanel - bookmanagerd on a Display HAT Mini, a HyperPixel 4 or a desktop

A Raspberry Pi (a Zero 2 W, a Pi 5) with one of Pimoroni's screens as the
server's own little screen and buttons - or a window on a desktop:

- the [Display HAT Mini](https://shop.pimoroni.com/products/display-hat-mini)
  (320 x 240, four buttons, an RGB LED), or
- the [HyperPixel 4](https://shop.pimoroni.com/products/hyperpixel-4)
  (800 x 480, touch - the one fpcReader runs on): the same screens twice
  the size, the four buttons drawn at its sides and touched; a row of a
  list, or a digit of a code, can be touched too; or
- a **window on a desktop** - a monitor's, VNC's, `ssh -X`'s: the
  HyperPixel's layout, clicked with the mouse, or worked by the keys.

**Which one it has is looked for at every start** (below); with none,
bookpanel says "display not found", with why, and ends (exit 3).

It does what the admin program's tabs do that a screen and four buttons
can:

- **A reader asks the server for a code** (the Vega reader, an Apple TV
  pairing by the code): the screen wakes and shows the code, big, with
  the seconds left; the LED blinks blue. Type it on the reader. **Hide**
  keeps it on the start screen; **Refuse** refuses it.
- **Paired devices** - who is paired, by what, when it last called;
  **End it** (asked first). The panel's own pairing is marked and is not
  ended from here.
- **Library** - the books, the folders and their free space; **Rescan**.
- **Pairing by the code** - on or off.
- **Link site** - the server in an account at link.epubunum.com or not.
  **While it is in none, this screen is the first one seen** (build 70):
  it comes up over the start at the first state of each run, and the
  start has it as its first row, "Link site - join", in amber (after
  Server, "joined", once it is in one; before build 70 it was only under
  Server). Back from it: the start, on that row. **Join** shows a code
  from the site, big, with its QR code and the minutes left: sign in at
  link.epubunum.com on a phone or computer and type it (or scan the QR
  code); the panel asks the site every few seconds and closes the code
  by itself when the server is in the account ("Joined the account", the
  start again). **Leave** (asked first) takes it out - pairings made
  stay. No key to type, and nothing on the server's command line. (Build
  59.)
- **Server** - its names, version, address, time up, the link site;
  **Link site** from there too.
- **Log** - the server's log, following as it grows.
- **Readers asking to pair** (last: seldom used) - the readers whose link
  panel ("Get books from BookManager") is open right now, NOT every
  reader on the network: **Pair** asks one, and the code it shows is
  typed here digit by digit. A reader that is paired and reading is not
  in it; Paired devices has it. (Build 58; it was "Readers nearby".)

It is Free Pascal (delivery 53; the Python panel of 49 - 50 and the C++
one of 52 are gone), built with the same `fpc` as bookmanagerd and
nothing beyond what comes with it. The link is the repository's own:
`common/uLinkCommon.pas` (every proof) and `admin/uAdminClient.pas` (the
admin program's client - link 2, adopting by the admin token; it has no
LCL in it). Text is FreeType through fcl-image's binding. The displays,
buttons and touch panel are driven through the kernel's own interfaces -
the GPIO character device, spidev, KMS/DRM and evdev - so nothing else is
installed. Nothing in the server changes.

| File | What it is |
|---|---|
| `bookpanel.lpr` | the program: its command line |
| `uPanelUi.pas` | the screens, the loop, the calls on a thread of their own |
| `uPanelLink.pas` | the panel's settings file; the server on this computer (local token) or on the network (`TAdminClient`) |
| `uPanelHw.pas` | the displays: looked for, driven; the simulation |
| `uPanelKernel.pas` | the kernel's structures and ioctls, copied from its C headers - and checked at every start against the sizes and places gcc gave for them (numbers written down from gcc, not read from the headers at run time) |
| `uPanelGfx.pas` | pictures: shapes, text by FreeType, PNG |
| `install.sh` | building and installing as a service |

## Which display

At every start, in this order:

1. **HyperPixel 4**: its overlay (`dtoverlay=vc4-kms-dpi-hyperpixel4`) is
   in the device tree AND its touch panel (Goodix) answered the kernel -
   which only the board itself does. The overlay without the touch panel:
   "display not found" (the board is off, or it is the one without touch,
   which bookpanel cannot be worked on). The Square one is not drawn for.
   **The HAT's pins are never driven while this overlay is set** - not
   even with `--display hat` (build 64; before, that setting skipped the
   look at the device tree): they are the HyperPixel's, and its picture
   would be broken until a restart.
2. **Display HAT Mini**: SPI is on, and its display answers. The HAT has
   no ID chip and its display cannot be read back, but the display's
   tearing signal is wired to GPIO 25 - turned on, it pulses 60 times a
   second. Pulses: the HAT is there. None: it is not, and every pin taken
   for the look is let go of. **The look itself drives GPIO 9 and 13** (the
   HAT's D/C and backlight) and sends the display's start to
   `/dev/spidev0.1`. **GPIO 9 is also SPI0's MISO**, and while SPI0 holds
   it the kernel refuses it (error 22 - seen on the Zero 2 W, build 67;
   bookpanel then says so): the HAT needs SPI0 without its MISO,
   `dtoverlay=spi0-2cs,no_miso` in `/boot/firmware/config.txt` (install.sh
   adds it; Building, below). So a board that reads over SPI0 cannot share
   the Pi with the HAT; and on a Pi without that line the look cannot take
   GPIO 9 from such a board either. (Before build 67 this README said the
   look took GPIO 9 from SPI0 - read from the code, never seen; today's
   kernels refuse it.) bookpanel is meant for a Pi of its own;
   `--display hyperpixel` or `--display desktop` skips the look.

3. **A desktop window**, when neither is here and there is a desktop to
   open it on (`DISPLAY` is set: a terminal on the desktop, VNC, `ssh
   -X`) - and also when the desktop itself runs on the HyperPixel and so
   has it. The service has no desktop, so it never opens a window.

`bookpanel --display hat` (or `hyperpixel`) takes that one without the
look - for when the look is wrong on your board; `--display auto` looks
again. Both are kept. (`hat` with a HyperPixel's overlay in the device
tree: "display not found", with why.)

**Just after the Pi has started** (up less than 2 minutes), a display not
found is looked for again for up to 20 s before bookpanel gives up - its
drivers (the touch panel, spidev, DRM) may come after the service, and
the service is not started again after "display not found" (build 64). `bookpanel --display desktop` opens the window this
once (it is not kept: the service, which has no desktop, would look for
one) - for a Pi that has a screen of Pimoroni's too.

## On a desktop

The window is 800 x 480: the HyperPixel's layout, the four buttons at
its sides. Click a button (held: held), click a row of a list to open
it, click a digit of a code to choose it. Or the keys:

| Key | Does |
|---|---|
| Up, `a` | Up |
| Down, `b` | Down |
| Enter, Right, Space, `x` | OK / Open |
| Esc, Backspace, Left, `y` | Back (held 1 s: the start) |

Closing the window ends bookpanel. It needs nothing installed beyond what
a desktop has: libX11 is loaded when the window is opened, never linked -
the same bookpanel still starts on Raspberry Pi OS Lite. Raspberry Pi
OS's own desktop (Wayland) runs it through XWayland. Its window goes dark
after 2 minutes untouched like the screens do (`--sleep 0`: never); a
click wakes it.

**The HyperPixel and fpcReader**: one screen, one program. While
fpcReader has it, bookpanel says the HyperPixel "is in use by another
program" and ends (exit 4); the service does not try again by itself.
Quit fpcReader, then `sudo systemctl start bookpanel`. On a Pi that is
mostly a reader, `sudo systemctl disable bookpanel` and start it when
wanted.

## The buttons

By where they are, not by their letters (the letters are drawn beside
each word on the screen):

| | left | right |
|---|---|---|
| top | **A** Up (held: repeats) | **X** OK / Open |
| bottom | **B** Down (held: repeats) | **Y** Back |

On the HyperPixel the four are drawn at the screen's sides, where the
HAT has them, with their words on them; a finger held on one is a button
held. A row of a list touched is chosen and opened; a digit of a code
touched is the one typed (touched again: one up). The status is at the
top.

A row chosen in a list stays chosen when rows come and go above it (the
start's "Code for ..." row, a reader that closes its link panel) - build
64; before, the choice stayed in its place and so moved onto another row,
and OK did that one.

Y held 1 s: back to the start. Y at the start: the screen off. The screen
goes off after 2 minutes untouched (`--sleep`), never while a code is
shown; any button wakes it, and that press does nothing else.

Typing a reader's code: Up and Down change the digit (0 to 9 round), OK
goes to the next and, on the sixth, sends; Back goes to the one before.

**The LED** (the HAT's; the HyperPixel has none): red - the server is not reached, or the panel is not paired
with it; blue, blinking - a code is waiting to be typed on a reader;
green, three seconds - a device was paired. `--led off` keeps it dark.

The HAT the other way round (the buttons' words then follow):
`bookpanel --flip on`. Buttons in another order:
`"buttons": "A B X Y"` in the panel's settings - top left, bottom left,
top right, bottom right.

The HyperPixel lies wide, its picture turned onto the upright panel:
`bookpanel --rotate 90` (the first start's) or `270` when it is upside
down - as fpcReader's `--rotate`. The touches are turned the same way;
when a touch lands elsewhere than the finger, `--touchrotate 0|90|180|270`
(`same` again: as --rotate).

## Two ways to the server

**The server on the same Pi** (bookmanagerd and the panel both on the
Zero 2 W): run the panel as the server's user. It reads the command
line's token from the server's settings file and talks to 127.0.0.1 only
after the server has proved it is the one of those settings - just as
`bookmanagerd --nick ...` does. Nothing to set up. Its calls are logged
as "the command line".

**The server on another computer** (the Pi 5, the Mac mini): pair the
panel once by the server's admin token, which is proved and never sent:

    bookmanagerd --admin-token            on the server: shows the token once
    bookpanel --adopt                     on the Pi, as the panel's user: asks for it

The panel finds the server by its announcements (or `bookpanel --adopt
192.168.1.20`, or `--server 192.168.1.20` for a server it cannot hear).
From then on it speaks link 2 as the admin program does: the server
proves the pairing, bound to the address called, before anything is
sent, and every call is signed. It is listed under Paired devices as
"Display HAT panel on <the Pi's name>", role admin; ending that pairing
in the admin program locks the panel out until `--adopt` again. The
admin token itself is not kept; `bookmanagerd --admin-token` may be run
again or the token taken away - the panel's pairing stays.

Needs bookmanagerd build 28 or later on the same Pi - and build 65 or
later for a server on another computer (delivery 65: over the network the
panel pins the address of each call and seals a reader's code on its way
out; the pairing code and the link site's join code come to it sealed -
notes/Admin-protocol.md. Panel and server go together there: 65 on both).

## Building

On the Pi (a Zero 2 W or a Pi 5; Raspberry Pi OS, 64-bit), with the `fpc`
that builds bookmanagerd (it needs fcl-image - Debian's `fp-units-fcl`,
part of the `fpc` package; fpcupdeluxe's has it):

    sudo apt install libfreetype-dev fonts-dejavu-core
    cd fpcBookManager/panel
    mkdir -p lib
    fpc -O2 -Fu../common -Fu../admin -FUlib bookpanel.lpr

That is `./bookpanel` (git ignores it and `lib/`). Then, as the user
bookmanagerd runs as:

    ./bookpanel --version
    ./bookpanel --check          the server found and asked - no display needed
    ./bookpanel                  its first line names the display found; Ctrl-C ends it

With bookmanagerd on the same Pi and the same user, `--check` says "on
this computer" and nothing more is needed. Run as another user, pair it
over the network instead: `./bookpanel --server 127.0.0.1 --adopt`.

For the display:
- **Display HAT Mini**: `sudo raspi-config nonint do_spi 0`, SPI0
  without its MISO (GPIO 9 is the HAT's D/C - Which display, above),
  `sudo usermod -aG spi,gpio $USER`, a reboot:

      printf '[all]\ndtoverlay=spi0-2cs,no_miso\n' | sudo tee -a /boot/firmware/config.txt

  After the reboot `pinctrl get 9` no longer says SPI0_MISO.
- **HyperPixel 4**: `dtoverlay=vc4-kms-dpi-hyperpixel4` in
  `/boot/firmware/config.txt` (fpcReader's notes/pi-zero2w.md),
  `sudo usermod -aG video,render,input $USER`, a reboot; for the
  backlight to go off, the udev rule of fpcReader's notes:

      echo 'SUBSYSTEM=="backlight", RUN+="/bin/chgrp video /sys%p/brightness", RUN+="/bin/chmod g+w /sys%p/brightness"' | sudo tee /etc/udev/rules.d/90-backlight.rules

## Installing as a service

    sudo sh install.sh                    as you; --user NAME for another user
    sudo FPC=/path/to/fpc sh install.sh   an fpc not on that user's PATH

It installs `libfreetype-dev` and the DejaVu fonts, builds `bookpanel`
with your `fpc` (as the folder's owner) and puts it in `/usr/local/bin`.
With the HyperPixel's overlay in config.txt it writes the backlight's udev
rule (not over a `90-backlight.rules` that holds something else - delivery
65) and leaves SPI alone; else it turns SPI on and adds
`dtoverlay=spi0-2cs,no_miso` to config.txt (build 67; a `spi0-2cs` line
of your own without `no_miso` is left, and said) - a reboot when either
was not there. It puts the user in the groups `spi`, `gpio`, `video`, `render` and
`input`, takes away what the Python panel left (`/opt/bookpanel` - when a
Python venv is in it), and makes the service `bookpanel` - started with the Pi, as that user,
started again when it fails (but not after "display not found" or "in
use" - "not found" only after the 20 s look at boot, above):

    systemctl status bookpanel
    journalctl -u bookpanel -f
    sudo sh install.sh                    after a newer panel: built and started again
    sudo sh install.sh --uninstall

With bookmanagerd on the same Pi, install the panel for the user the
server runs as (`sudo bookmanagerd --install-service` is as sudo's user
too).

## When the server does not answer

The panel asks the server how it is every 2 s. One answer missing (a
WiFi hiccup) does not take the screens away (build 64): the status line
says "no answer - asking again" in amber, and the panel asks again.
After three in a row - or at once while nothing has come since the start,
or when the panel is not paired - "Server not reached" (or "Not paired")
is shown OVER the screens, with why, and the LED turns red; when the
server answers again the panel is back where it was (before build 64 it
went back to the start). An answer that is an HTTP error (403, 500, not
JSON) counts as missing too, with its status said - before, the last good
state stayed up with nothing to say it was old. When the state is more
than 12 s old for any other reason (a call to the link site still on its
way), the status line says "no answer for N s".

A pairing code shown in a state that is not fresh no longer keeps the
screen awake. The join code's minutes (Link site, Join) are drawn
as they pass, not only when the state comes. Its checks give up after
8 s (the calls go one at a time, and the state waited behind a check of
a site that was slow - up to 30 s); after one that did not work the next
waits 15 s.

On the server's own Pi, a call that went out and got no answer is not
sent again (build 64): a code typed, a site code or a site check made
twice was possible before. A call that never got out (no connection: the
server started again on another port) is sent again once, as before.

SIGTERM, SIGINT, SIGHUP (an ssh session that drops) and SIGQUIT end the
panel the same way: the screen dark, the HyperPixel's mode and backlight
given back (build 64 added SIGHUP and SIGQUIT).

## Its settings

`~/.config/bookpanel/panel.json`, its owner's only (it holds the
pairing's token). It is written beside itself, flushed to the card, and
renamed over the old one: a power cut leaves the old file or the new, never
an empty one (build 64). A file that is there but is not JSON is never
written over: it is kept as `panel.json.broken` (its owner's only), said on
stderr, and the panel starts unpaired - `bookpanel --adopt` again, or the
token taken back from the `.broken` file by hand. Changed by the command line; the running panel takes
`--adopt`, `--server`, `--settings` and `--forget` at its next look at
the server, the others at its next start (`sudo systemctl restart
bookpanel`):

    bookpanel --server local|auto|ADDRESS   where the server is
    bookpanel --settings FILE               the server's settings (local; else ~/.config/bookmanagerd/bookmanagerd.json)
    bookpanel --display auto|hat|hyperpixel looked for, or taken as named
    bookpanel --display desktop             a desktop window, this time only (not kept)
    bookpanel --flip on|off                 the HAT the other way round
    bookpanel --rotate 90|270               the HyperPixel's picture turned
    bookpanel --touchrotate same|0|90|180|270   its touches
    bookpanel --sleep SECONDS               the screen off after that; 0 never
    bookpanel --led on|off
    bookpanel --forget                      forget the pairing (end it on the server too)
    bookpanel --check                       ask the server once and say how it is

## A picture of the screen

    pkill -USR1 -x bookpanel

writes what the panel shows as a PNG, as fpcReader's grab does: in
`logs/` beside the program (`./bookpanel` run in its folder: that
folder's `logs/screen-YYYYMMDD-HHNNSS.png`), else - the service runs
`/usr/local/bin/bookpanel`, which is not the user's to write in - in
`~/.local/state/bookpanel/`. Build 69. The line `bookpanel: grab: <the
file>` says where (`journalctl -u bookpanel` for the service). It is
drawn afresh, not read back (the HAT's display cannot be): with the
screen off, it is what would be shown. The HyperPixel's four buttons at
its sides are not in it. A bookpanel before build 68 ENDS on SIGUSR1
(build 68 itself wrote /tmp/bookpanel-screen.png; 69 put it here).

## Without a display

`./bookpanel --sim` runs the panel with no display: the screen is written
to `/tmp/bookpanel.png` at every change, the keys `a` `b` `x` `y` are the
buttons, `Y` is Y held, `q` quits. `--sim-display hyperpixel` draws the
HyperPixel's wide screen with its buttons. It builds and runs on any
Linux with fpc and FreeType - good for trying it on a computer that
reaches the server.

## How it talks to the server

notes/Admin-protocol.md: `GET /admin/status` every 2 s; `/admin/config`
(codePairing), `/admin/rescan`, `/admin/unpair`, `/admin/pair/refuse`,
`/admin/reader/pair`, `/admin/reader/confirm`, `/admin/log`. The proofs
are uLinkCommon's, checked at every start against the protocol's test
vectors (LinkSelfTest) - if that fails, nothing is sent. No token, admin
token or pairing code is ever logged or printed.

The HAT: its ST7789 by spidev (`/dev/spidev0.1`, Pimoroni's start
sequence), its buttons, LED, D/C and backlight lines by the GPIO
character device (v2). The HyperPixel: a KMS/DRM dumb buffer on its DPI
output (the mode it had is put back at the end), the Goodix touch panel
by evdev (multi-touch), its backlight by sysfs (else the screen is made
black). sysfs keeps the backlight's level after the panel ends, so the
panel turns it on when it starts and gives it back lit when it ends (the
console is shown again) - build 57; before, a stopped panel left the
HyperPixel dark, console and next run too. The kernel's structures are copied by hand into
uPanelKernel.pas; at every start their sizes and places are checked
against the kernel's C headers, and when one is wrong no display is
driven at all ("display not found", with which).
