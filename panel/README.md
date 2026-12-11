# bookpanel - bookmanagerd on a Display HAT Mini or a HyperPixel 4

A Raspberry Pi Zero 2 W with one of Pimoroni's screens as the server's
own little screen and buttons:

- the [Display HAT Mini](https://shop.pimoroni.com/products/display-hat-mini)
  (320 x 240, four buttons, an RGB LED), or
- the [HyperPixel 4](https://shop.pimoroni.com/products/hyperpixel-4)
  (800 x 480, touch - the one fpcReader runs on): the same screens twice
  the size, the four buttons drawn at its sides and touched; a row of a
  list, or a digit of a code, can be touched too.

**Which one it has is looked for at every start** (below); with neither,
bookpanel says "display not found", with why, and ends (exit 3).

It does what the admin program's tabs do that a screen and four buttons
can:

- **A reader asks the server for a code** (the Vega reader, an Apple TV
  pairing by the code): the screen wakes and shows the code, big, with
  the seconds left; the LED blinks blue. Type it on the reader. **Hide**
  keeps it on the start screen; **Refuse** refuses it.
- **Readers nearby** - the readers whose link panel is open: **Pair**
  asks one, and the code it shows is typed here digit by digit.
- **Paired devices** - who is paired, by what, when it last called;
  **End it** (asked first). The panel's own pairing is marked and is not
  ended from here.
- **Library** - the books, the folders and their free space; **Rescan**.
- **Pairing by the code** - on or off.
- **Server** - its names, version, address, time up, the link site.
- **Log** - the server's log, following as it grows.

It is Python (Pimoroni's driver for the HAT's display is), one program
and one module: `bookpanel.py`, `linkclient.py`. Nothing in the server
changes.

## Which display

At every start, in this order:

1. **HyperPixel 4**: its overlay (`dtoverlay=vc4-kms-dpi-hyperpixel4`) is
   in the device tree AND its touch panel (Goodix) answered the kernel -
   which only the board itself does. The overlay without the touch panel:
   "display not found" (the board is off, or it is the one without touch,
   which bookpanel cannot be worked on). The Square one is not drawn for.
   **The HAT's pins are never driven while this overlay is set**: they are
   the HyperPixel's, and its picture would be broken until a restart.
2. **Display HAT Mini**: SPI is on, and its display answers. The HAT has
   no ID chip and its display cannot be read back, but the display's
   tearing signal is wired to GPIO 25 - turned on, it pulses 60 times a
   second. Pulses: the HAT is there. None: it is not, and every pin taken
   for the look is let go of.

`bookpanel --display hat` (or `hyperpixel`) takes that one without the
look - for when the look is wrong on your board; `--display auto` looks
again. Both are kept.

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

Needs bookmanagerd build 28 or later.

## Installing (Raspberry Pi OS Lite, 64-bit)

The display on the Pi - the HyperPixel set up as fpcReader's
notes/pi-zero2w.md says (`dtoverlay=vc4-kms-dpi-hyperpixel4`, I2C off) -
the repository (or this folder) on it, then:

    cd fpcBookManager/panel
    sudo sh install.sh                    as you; --user NAME for another user

It installs what both displays need (Python's venv, a compiler for
`spidev`, the DejaVu fonts, pygame - Debian's, whose SDL draws by KMS/DRM
as fpcReader's does). With the HyperPixel's overlay in config.txt it
gives the backlight to the `video` group (the udev rule of fpcReader's
notes) and leaves SPI alone; else it turns SPI on (a reboot when it was
off). It puts the user in the groups `spi`, `gpio`, `video`, `render` and
`input`, the program in `/opt/bookpanel` with Pimoroni's `st7789` driver
and Pillow in a venv there, makes the command `bookpanel`, and the
service `bookpanel` - started with the Pi, as that user, started again
when it fails (but not after "display not found" or "in use"):

    systemctl status bookpanel
    journalctl -u bookpanel -f
    sudo systemctl restart bookpanel      after installing a newer panel
    sudo sh install.sh --uninstall

With bookmanagerd on the same Pi, install the panel for the user the
server runs as (`sudo bookmanagerd --install-service` is as sudo's user
too).

## Its settings

`~/.config/bookpanel/panel.json`, its owner's only (it holds the
pairing's token). Changed by the command line; the running panel takes
`--adopt`, `--server`, `--settings` and `--forget` at its next look at
the server, the others at its next start (`sudo systemctl restart
bookpanel`):

    bookpanel --server local|auto|ADDRESS   where the server is
    bookpanel --settings FILE               the server's settings (local; else ~/.config/bookmanagerd/bookmanagerd.json)
    bookpanel --display auto|hat|hyperpixel looked for, or taken as named
    bookpanel --flip on|off                 the HAT the other way round
    bookpanel --rotate 90|270               the HyperPixel's picture turned
    bookpanel --touchrotate same|0|90|180|270   its touches
    bookpanel --sleep SECONDS               the screen off after that; 0 never
    bookpanel --led on|off
    bookpanel --forget                      forget the pairing (end it on the server too)
    bookpanel --check                       ask the server once and say how it is

## Without the HAT

`python3 bookpanel.py --sim` runs the panel with no display (Pillow
only): the screen is written to `/tmp/bookpanel.png` at every change, the
keys `a` `b` `x` `y` are the buttons, `Y` is Y held, `q` quits.
`--sim-display hyperpixel` draws the HyperPixel's wide screen with its
buttons. Good for trying it on any computer that reaches the server.

## How it talks to the server

notes/Admin-protocol.md: `GET /admin/status` every 2 s; `/admin/config`
(codePairing), `/admin/rescan`, `/admin/unpair`, `/admin/pair/refuse`,
`/admin/reader/pair`, `/admin/reader/confirm`, `/admin/log`. Link 2's
proofs are linkclient.py's own and are checked at every start against
the protocol's test vectors - if that fails, nothing is sent. No token,
admin token or pairing code is ever logged or printed.

The HAT's buttons and LED are read and set through gpiod's lines, never
through RPi.GPIO's edge events (which the kernels of recent Raspberry Pi
OS refuse). The HyperPixel is drawn and touched through SDL (pygame, its
KMS/DRM driver - no desktop), its backlight put out through sysfs (else
the screen is made black).
