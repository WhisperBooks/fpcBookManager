#!/usr/bin/env python3
"""bookpanel - bookmanagerd at your fingertips: a Raspberry Pi (a Zero 2 W)
with a screen of Pimoroni's manages the server - the readers that ask to
pair, the pairing code a reader asks the server for (shown here, as a
BookManager with a window shows it), the paired devices, the library,
pairing by the code on or off, the server's log.

THE DISPLAY is looked for at every start, and the program ends with
"display not found" (exit 3) when there is neither:
- a HyperPixel 4 (800 x 480, touch): its overlay in the device tree and
  its touch panel answering. The four buttons are drawn at its sides
  and touched; a row or a digit can be touched too.
- a Display HAT Mini (320 x 240, four buttons, an RGB LED): its display
  answering (its tearing signal pulses once turned on). Never looked for
  while the HyperPixel's overlay has its pins.

The buttons by where they are, not by their letters (--flip turns the
HAT's all round):

    A (top left)      Up            X (top right)     OK / Open
    B (bottom left)   Down          Y (bottom right)  Back
    Y held 1 s: back to the start.  Y at the start: the screen off.

The screen goes off when nobody pressed anything for a while (--sleep);
any button (or touch) wakes it, and does nothing else. A reader asking
for a code wakes it and shows the code.

The HAT's LED: red - the server is not reached or the panel is not
paired; blue, blinking - a code is waiting to be typed on a reader;
green, a moment - a device was paired.

    bookpanel.py                      run (as a service: install.sh)
    bookpanel.py --adopt [ADDRESS]    pair with a server on the network by its
                                      admin token (asked for, never shown)
    bookpanel.py --server local|auto|ADDRESS   where the server is (kept)
    bookpanel.py --check              ask the server once and say how it is
    bookpanel.py --sim                no display: the screen to a PNG, keys a b x y

The panel's own settings: ~/.config/bookpanel/panel.json (its owner's
only). See README.md beside this file.
"""

import argparse
import getpass
import os
import queue
import socket
import sys
import threading
import time

from PIL import Image, ImageDraw, ImageFont

import linkclient as lc

# The panel's version: the build of the repository it came with.
VERSION = "0.0.50"
# The screen.
WIDTH, HEIGHT = 320, 240
# How often the server is asked how it is, s.
POLL_SECONDS = 2.0
# ... while it is not reached or the panel is not paired, s.
RETRY_SECONDS = 5.0
# How long Y is held to go back to the start, s.
LONG_PRESS = 0.8
# Up and Down repeat when held: after, and every, s.
REPEAT_AFTER, REPEAT_EVERY = 0.45, 0.12
# How long a toast is shown, s.
TOAST_SECONDS = 3.0

# The colours.
BG = (14, 16, 22)
PANEL = (30, 34, 44)
SELECT = (40, 92, 160)
TEXT = (236, 238, 243)
DIM = (140, 146, 162)
ACCENT = (96, 172, 255)
GREEN = (84, 204, 124)
RED = (238, 92, 92)
AMBER = (244, 184, 64)

# The exit codes for no display, and for one another program has (the
# service is not started again for them).
EXIT_NO_DISPLAY, EXIT_DISPLAY_BUSY = 3, 4

# The four places of the buttons, and what each does.
ROLES = ("UP", "DOWN", "OK", "BACK")


def find_font(names, size):
    """A TrueType font of the first of names found, else Pillow's own."""
    folders = ["/usr/share/fonts/truetype/dejavu", "/usr/share/fonts/TTF", "/usr/share/fonts/dejavu",
               "/usr/share/fonts/truetype/freefont", "/usr/share/fonts"]
    for name in names:
        for folder in folders:
            path = os.path.join(folder, name)
            if os.path.exists(path):
                return ImageFont.truetype(path, size)
    try:
        return ImageFont.load_default(size)
    except TypeError:
        return ImageFont.load_default()


class Fonts:
    """The fonts the screens use, at the drawing's scale (their sizes are
    the screens' own, 320 x 240)."""

    def __init__(self, scale=1):
        """Loads them for drawing at scale."""
        sans = ["DejaVuSans.ttf", "FreeSans.ttf"]
        bold = ["DejaVuSans-Bold.ttf", "FreeSansBold.ttf"]
        mono = ["DejaVuSansMono.ttf", "FreeMono.ttf"]
        monob = ["DejaVuSansMono-Bold.ttf", "FreeMonoBold.ttf"]
        # Button hints and small print.
        self.small = find_font(sans, 13 * scale)
        # The letters in the button circles.
        self.key = find_font(bold, 12 * scale)
        # List rows and text.
        self.body = find_font(sans, 16 * scale)
        # A row's value.
        self.value = find_font(sans, 15 * scale)
        # Titles.
        self.title = find_font(bold, 19 * scale)
        # The log.
        self.mono = find_font(mono, 11 * scale)
        # A pairing code.
        self.code = find_font(monob, 52 * scale)
        # A digit being typed.
        self.digit = find_font(monob, 34 * scale)


class Canvas:
    """ImageDraw in the screens' own coordinates (320 x 240), drawn at
    scale: on the HyperPixel twice as many pixels each way, sharp - not a
    small picture blown up. Fonts come from Fonts(scale)."""

    def __init__(self, image, scale):
        """Draws on image (320 * scale x 240 * scale)."""
        # The real ImageDraw, and the scale.
        self._d = ImageDraw.Draw(image)
        self.s = scale

    def _box(self, box):
        """A box or a line's points, scaled."""
        return [v * self.s for v in box]

    def text(self, xy, text, font=None, fill=None):
        """Text at xy."""
        self._d.text((xy[0] * self.s, xy[1] * self.s), text, font=font, fill=fill)

    def textlength(self, text, font=None):
        """How wide text is, in the screens' coordinates."""
        return self._d.textlength(text, font=font) / self.s

    def rounded_rectangle(self, box, radius=0, fill=None, outline=None, width=1):
        """A rounded box."""
        self._d.rounded_rectangle(self._box(box), radius=radius * self.s, fill=fill, outline=outline,
                                  width=max(1, int(width * self.s)))

    def rectangle(self, box, fill=None):
        """A box."""
        self._d.rectangle(self._box(box), fill=fill)

    def line(self, xy, fill=None, width=1):
        """A line."""
        self._d.line(self._box(xy), fill=fill, width=max(1, int(width * self.s)))

    def ellipse(self, box, fill=None):
        """An ellipse."""
        self._d.ellipse(self._box(box), fill=fill)


# ----------------------------------------------------------------- hardware

class NoDisplay(Exception):
    """Neither display is on this Pi (or the one there cannot be used): the
    reasons, one a line."""


class DisplayBusy(Exception):
    """The display is there but another program has it (fpcReader on the
    HyperPixel)."""


# The letters the roles have where the buttons are drawn on the screen
# (the HyperPixel): top left, bottom left, top right, bottom right.
SCREEN_LETTERS = {"UP": "A", "DOWN": "B", "OK": "X", "BACK": "Y"}


class HatHardware:
    """Pimoroni's Display HAT Mini: the ST7789 by Pimoroni's st7789 module,
    the buttons and the LED by gpiod (lines, never RPi.GPIO's edge events,
    which recent kernels refuse).

    WHETHER IT IS THERE: the board has no ID EEPROM and the display cannot
    be read back (its D/C line is SPI's MISO), but the ST7789's tearing
    signal is wired to GPIO 25: turned on (TEON), the display pulses it at
    its frame rate (60 Hz). Pulses seen: the HAT is there; none: it is
    not - and it is let go of again."""

    # The screen's pixels; the screens' own are the same.
    scale = 1
    # The buttons' words are drawn in the screen's corners, beside them.
    hints_in_frame = True
    # The buttons' letters follow --flip and "buttons".
    fixed_buttons = False
    # What it is called.
    name = "Display HAT Mini"
    # The HAT's pins (BCM), as Pimoroni's displayhatmini module has them.
    BUTTONS = {"A": 5, "B": 6, "X": 16, "Y": 24}
    # The LED's (lit when low).
    LEDS = (17, 27, 22)
    # The display's: SPI 0, chip select 1, D/C 9, backlight 13; its tearing
    # signal (the schematic's LCD_TE).
    SPI_PORT, SPI_CS, DC, BACKLIGHT, TE = 0, 1, 9, 13, 25
    # The ST7789's commands to turn the tearing signal on and off.
    TEON, TEOFF = 0x35, 0x34

    def __init__(self, flip, probe=True):
        """Takes the HAT. flip: the image turned round (rotation 0, not
        Pimoroni's 180). probe: look for its tearing signal first (raises
        NoDisplay when there is none)."""
        import gpiod
        import gpiodevice
        import st7789
        from gpiod.line import Bias, Direction, Value
        # gpiod's values.
        self._value = Value
        # The display.
        self.display = st7789.ST7789(port=self.SPI_PORT, cs=self.SPI_CS, dc=self.DC, backlight=self.BACKLIGHT,
                                     width=WIDTH, height=HEIGHT, rotation=0 if flip else 180,
                                     spi_speed_hz=60 * 1000 * 1000)
        if probe and not self._answers(gpiod, gpiodevice):
            self.display.set_backlight(False)
            self._let_go()
            raise NoDisplay("no Display HAT Mini: its display does not answer (no tearing signal on GPIO %d)"
                            % self.TE)
        settings = gpiod.LineSettings(direction=Direction.INPUT, bias=Bias.PULL_UP, active_low=True)
        # letter -> (line request, offset)
        self._buttons = {k: gpiodevice.get_pin(p, "bookpanel-" + k, settings) for k, p in self.BUTTONS.items()}
        settings = gpiod.LineSettings(direction=Direction.OUTPUT, active_low=True, output_value=Value.INACTIVE)
        # (red, green, blue) -> (line request, offset)
        self._leds = [gpiodevice.get_pin(p, "bookpanel-led%d" % i, settings) for i, p in enumerate(self.LEDS)]

    def _answers(self, gpiod, gpiodevice):
        """Whether the display pulses its tearing signal once told to."""
        from gpiod.line import Bias, Direction, Edge
        self.display.command(self.TEON)
        self.display.data(0x00)
        settings = gpiod.LineSettings(direction=Direction.INPUT, edge_detection=Edge.RISING, bias=Bias.PULL_DOWN)
        lines, _ = gpiodevice.get_pin(self.TE, "bookpanel-te", settings)
        pulses = 0
        try:
            end = time.monotonic() + 0.3
            while pulses < 5:
                left = end - time.monotonic()
                if left <= 0:
                    break
                if lines.wait_edge_events(left):
                    pulses += len(lines.read_edge_events())
        finally:
            lines.release()
            self.display.command(self.TEOFF)
        return pulses >= 3

    def _let_go(self):
        """The display's lines and SPI given back (it was not the HAT)."""
        for name in ("_dc", "_bl", "_rst"):
            pin = getattr(self.display, name, None)
            if isinstance(pin, tuple):
                try:
                    pin[0].release()
                except Exception:
                    pass
        try:
            self.display._spi.close()
        except Exception:
            pass

    def pressed(self):
        """The letters of the buttons held now."""
        return {k for k, (lines, off) in self._buttons.items() if lines.get_value(off) == self._value.ACTIVE}

    def taps(self):
        """No touch screen."""
        return []

    def show(self, image, hints=None, held=None):
        """The image on the screen (the words are in it)."""
        self.display.display(image)

    def backlight(self, on):
        """The backlight on or off."""
        self.display.set_backlight(bool(on))

    def led(self, rgb):
        """The LED: three booleans."""
        for (lines, off), on in zip(self._leds, rgb):
            lines.set_value(off, self._value.ACTIVE if on else self._value.INACTIVE)

    def close(self):
        """Nothing more."""


# The HyperPixel's screen turned to lie wide, its parts: the buttons' columns
# at the sides, the screens' own picture (twice 320 x 240) between them.
HP_WIDTH, HP_HEIGHT = 800, 480
# The width of a column of buttons.
HP_SIDE = (HP_WIDTH - 2 * WIDTH) // 2
# Where each role's button is: (left, top, right, bottom).
HP_BUTTONS = {"UP": (0, 0, HP_SIDE, HP_HEIGHT // 2),
              "DOWN": (0, HP_HEIGHT // 2, HP_SIDE, HP_HEIGHT),
              "OK": (HP_WIDTH - HP_SIDE, 0, HP_WIDTH, HP_HEIGHT // 2),
              "BACK": (HP_WIDTH - HP_SIDE, HP_HEIGHT // 2, HP_WIDTH, HP_HEIGHT)}


def hp_hit(x, y):
    """What a touch at x, y of the wide screen is on: ("button", role) or
    ("tap", x, y) in the screens' own coordinates."""
    for role, (l, t, r, b) in HP_BUTTONS.items():
        if l <= x < r and t <= y < b:
            return ("button", role)
    return ("tap", (x - HP_SIDE) / 2.0, y / 2.0)


class HpFonts:
    """The fonts of the HyperPixel's buttons."""

    def __init__(self):
        """Loads them: the words at a few sizes, the largest that fits."""
        bold = ["DejaVuSans-Bold.ttf", "FreeSansBold.ttf"]
        # Largest first.
        self.words = [find_font(bold, n) for n in (28, 24, 20, 17, 14)]


def hp_compose(frame, hints, held, fonts):
    """The HyperPixel's whole screen, wide: frame (640 x 480) between the
    four buttons, each with its words (none: not drawn), a held one lit."""
    img = Image.new("RGB", (HP_WIDTH, HP_HEIGHT), BG)
    img.paste(frame, (HP_SIDE, 0))
    d = ImageDraw.Draw(img)
    for role, (l, t, r, b) in HP_BUTTONS.items():
        words = (hints or {}).get(role, "")
        if not words:
            continue
        lit = role in (held or ())
        d.rounded_rectangle((l + 6, t + 6, r - 6, b - 6), radius=14, fill=SELECT if lit else PANEL,
                            outline=ACCENT, width=2)
        cx, cy = (l + r) // 2, (t + b) // 2
        if role in ("UP", "DOWN"):
            # an arrow above the words
            tip = -1 if role == "UP" else 1
            d.polygon([(cx - 18, cy - 22 - 9 * tip), (cx + 18, cy - 22 - 9 * tip), (cx, cy - 22 + 13 * tip)],
                      fill=ACCENT)
            cy += 22
        font = fonts.words[-1]
        for f in fonts.words:
            if d.textlength(words, font=f) <= r - l - 16:
                font = f
                break
        tw = d.textlength(words, font=font)
        d.text((cx - tw / 2, cy - font.size * 0.6), words, font=font, fill=TEXT)
    return img


class HyperPixelHardware:
    """Pimoroni's HyperPixel 4 (800 x 480, touch): drawn through SDL's
    KMS/DRM driver (pygame) as fpcReader draws, no desktop; turned to lie
    wide; the four buttons drawn at its sides and touched, a row or a digit
    touched directly. No LED; the backlight by sysfs (/sys/class/backlight,
    writable by the video group through a udev rule - else the screen is
    made black)."""

    # The screens' own pixels, doubled.
    scale = 2
    # The buttons' words are on the buttons at the sides.
    hints_in_frame = False
    # The buttons are where they are drawn: --flip and "buttons" do not apply.
    fixed_buttons = True
    # What it is called.
    name = "HyperPixel 4"

    def __init__(self, rotate=90, touchrotate="same"):
        """Takes the screen. rotate: how the wide picture is turned onto the
        upright panel (90 or 270); touchrotate: how the touches are ("same"
        or 0, 90, 180, 270). Raises DisplayBusy when another program has
        it, NoDisplay when SDL finds no screen."""
        os.environ.setdefault("SDL_VIDEODRIVER", "kmsdrm")
        os.environ.setdefault("PYGAME_HIDE_SUPPORT_PROMPT", "1")
        import pygame
        # pygame.
        self.pg = pygame
        try:
            pygame.display.init()
        except pygame.error as e:
            raise NoDisplay("the HyperPixel 4 cannot be opened: %s (the user in the groups video, render "
                            "and input?)" % e)
        info = pygame.display.Info()
        try:
            self.screen = pygame.display.set_mode((info.current_w, info.current_h), pygame.FULLSCREEN)
        except pygame.error as e:
            raise DisplayBusy("the HyperPixel 4 is in use by another program (fpcReader?): %s" % e)
        pygame.mouse.set_visible(False)
        # The panel's own size (480 x 800 upright).
        self.native = self.screen.get_size()
        wide = sorted(self.native, reverse=True)
        if tuple(wide) != (HP_WIDTH, HP_HEIGHT):
            pygame.display.quit()
            raise NoDisplay("the screen found is %d x %d, not a HyperPixel 4's 800 x 480" % self.native)
        rotate = int(rotate) % 360
        upright = self.native[0] < self.native[1]
        if upright and rotate in (0, 180):
            rotate = 90
        if not upright and rotate in (90, 270):
            rotate = 0
        # How the wide picture is turned (counter-clockwise, as Pillow turns).
        self.rotate = rotate
        # ... and the touches.
        self.touch_rotate = rotate if str(touchrotate) == "same" else int(touchrotate) % 360
        # The fonts of the buttons.
        self._fonts = HpFonts()
        # Fingers down: id -> [x, y, x0, y0] on the wide screen.
        self._fingers = {}
        # Touches between the buttons, in the screens' coordinates.
        self._taps = []
        # The backlight's folder ('' = none writable), and whether it is out.
        self._light = self._find_backlight()
        self._dark = False

    @staticmethod
    def _find_backlight():
        """The first backlight whose brightness can be written ('' = none)."""
        base = "/sys/class/backlight"
        try:
            names = sorted(os.listdir(base))
        except OSError:
            return ""
        for n in names:
            path = os.path.join(base, n)
            if os.access(os.path.join(path, "brightness"), os.W_OK):
                return path
        if names:
            print("bookpanel: the backlight cannot be switched (%s is root's) - the screen is made black "
                  "instead; panel/README.md has the udev rule" % os.path.join(base, names[0]), file=sys.stderr)
        return ""

    def _wide(self, fx, fy):
        """A touch at fx, fy (0..1 of the panel) on the wide screen."""
        u, v = fx * self.native[0], fy * self.native[1]
        r = self.touch_rotate
        if r == 90:
            return HP_WIDTH - 1 - v, u
        if r == 180:
            return HP_WIDTH - 1 - u, HP_HEIGHT - 1 - v
        if r == 270:
            return v, HP_HEIGHT - 1 - u
        return u, v

    def _events(self):
        """SDL's events taken in: fingers down, moved, up (a mouse too,
        for trying it on a desktop)."""
        pg = self.pg
        for e in pg.event.get():
            if e.type in (pg.FINGERDOWN, pg.FINGERMOTION, pg.FINGERUP):
                key, (x, y) = ("f", e.touch_id, e.finger_id), self._wide(e.x, e.y)
            elif e.type in (pg.MOUSEBUTTONDOWN, pg.MOUSEMOTION, pg.MOUSEBUTTONUP) and not getattr(e, "touch", False):
                if e.type == pg.MOUSEMOTION and "m" not in self._fingers:
                    continue
                key = "m"
                x, y = self._wide(e.pos[0] / float(self.native[0]), e.pos[1] / float(self.native[1]))
            elif e.type == pg.QUIT:
                raise KeyboardInterrupt
            else:
                continue
            if e.type in (pg.FINGERDOWN, pg.MOUSEBUTTONDOWN):
                self._fingers[key] = [x, y, x, y]
            elif e.type in (pg.FINGERMOTION, pg.MOUSEMOTION):
                if key in self._fingers:
                    self._fingers[key][0:2] = [x, y]
            else:
                f = self._fingers.pop(key, None)
                if f and hp_hit(f[2], f[3])[0] == "tap" and abs(x - f[2]) < 24 and abs(y - f[3]) < 24:
                    hit = hp_hit(f[2], f[3])
                    self._taps.append((hit[1], hit[2]))

    def pressed(self):
        """The buttons a finger is on now (by the letters drawn for them)."""
        self._events()
        out = set()
        for x, y, x0, y0 in self._fingers.values():
            hit = hp_hit(x, y)
            # a finger that came down between the buttons is a tap, not a press
            if hit[0] == "button" and hp_hit(x0, y0)[0] == "button":
                out.add(SCREEN_LETTERS[hit[1]])
        return out

    def taps(self):
        """The touches between the buttons since the last look."""
        out, self._taps = self._taps, []
        return out

    def show(self, frame, hints=None, held=None):
        """The frame between the buttons, turned onto the panel."""
        if self._dark:
            return
        img = hp_compose(frame, hints, held, self._fonts)
        if self.rotate:
            img = img.rotate(self.rotate, expand=True)
        surf = self.pg.image.frombuffer(img.tobytes(), img.size, "RGB")
        try:
            self.screen.blit(surf, (0, 0))
            self.pg.display.flip()
        except self.pg.error as e:
            raise DisplayBusy("the HyperPixel 4 was taken by another program: %s" % e)

    def backlight(self, on):
        """The backlight on or off - by sysfs, else the screen black."""
        if self._light:
            try:
                path = os.path.join(self._light, "brightness")
                if on:
                    with open(os.path.join(self._light, "max_brightness")) as f:
                        level = f.read().strip() or "1"
                else:
                    level = "0"
                with open(path, "w") as f:
                    f.write(level + "\n")
                return
            except OSError:
                self._light = ""
        if on:
            self._dark = False
        else:
            self.screen.fill((0, 0, 0))
            self.pg.display.flip()
            self._dark = True

    def led(self, rgb):
        """No LED."""

    def close(self):
        """The screen given back."""
        try:
            self.pg.display.quit()
        except Exception:
            pass


def device_tree_compatibles():
    """The "compatible" names of the device tree's nodes that are not
    disabled (an overlay's panel among them)."""
    found = set()
    for base in ("/sys/firmware/devicetree/base", "/proc/device-tree"):
        if os.path.isdir(base):
            break
    else:
        return found
    for folder, _, files in os.walk(base):
        if "compatible" not in files:
            continue
        try:
            with open(os.path.join(folder, "status"), "rb") as f:
                if f.read().strip(b"\0 ").lower() in (b"disabled", b"fail"):
                    continue
        except OSError:
            pass
        try:
            with open(os.path.join(folder, "compatible"), "rb") as f:
                for c in f.read().split(b"\0"):
                    if c:
                        found.add(c.decode("ascii", "replace"))
        except OSError:
            pass
    return found


def input_device_names():
    """The names of the input devices the kernel has."""
    try:
        with open("/proc/bus/input/devices", encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        return []
    return [line.split("=", 1)[1].strip().strip('"') for line in text.splitlines() if line.startswith("N: Name=")]


def find_display(opts):
    """The display on this Pi, looked for: a HyperPixel 4 (its overlay in
    the device tree, and its touch panel answering - without touch it
    cannot be worked), else a Display HAT Mini (its display answering).
    Never the HAT's pins while the HyperPixel's overlay has them: driving
    them would break its picture until the next start. Raises NoDisplay
    with every reason, or DisplayBusy."""
    want = opts.get("display") or "auto"
    why = []
    compat = device_tree_compatibles()
    if want in ("auto", "hyperpixel"):
        if "pimoroni,hyperpixel4" in compat or want == "hyperpixel":
            touch = [n for n in input_device_names() if "goodix" in n.lower()]
            if touch or want == "hyperpixel":
                return HyperPixelHardware(opts.get("rotate", 90), opts.get("touchrotate", "same"))
            raise NoDisplay("a HyperPixel 4 is set up (dtoverlay=vc4-kms-dpi-hyperpixel4) but its touch panel "
                            "does not answer: the board is not on, or it is the one without touch")
        if "pimoroni,hyperpixel4square" in compat:
            raise NoDisplay("a HyperPixel 4 Square is set up: bookpanel draws for the 800 x 480 one only")
        why.append("no HyperPixel 4: its overlay is not in the device tree (dtoverlay=vc4-kms-dpi-hyperpixel4 "
                   "in /boot/firmware/config.txt)")
    if want in ("auto", "hat"):
        if not os.path.exists("/dev/spidev0.1"):
            why.append("no Display HAT Mini: SPI is off (/dev/spidev0.1 is not there - sudo raspi-config "
                       "nonint do_spi 0, then a reboot)")
        else:
            try:
                return HatHardware(opts.get("flip", False), probe=(want == "auto"))
            except NoDisplay as e:
                why.append(str(e))
            except ImportError as e:
                why.append("no Display HAT Mini driver here (%s) - panel/install.sh installs it" % e)
            except Exception as e:
                why.append("no Display HAT Mini: %s" % e)
    raise NoDisplay("\n".join(why))


class SimHardware:
    """No display: each new frame written to a PNG, the buttons from the
    keyboard (a b x y; Y = Y held) or from a script (tests). kind "hat" or
    "hyperpixel" - the latter draws the wide screen with its buttons, and
    the script can touch it (tap:X:Y on the wide screen)."""

    def __init__(self, png, script=None, frames=None, kind="hat"):
        """Frames to png; script: keys and 'wait:S' / 'shot:NAME' / 'tap:X:Y'
        steps, None = the keyboard; frames: a folder for every shot."""
        # Which display it stands for.
        self.kind = kind
        self.scale = 2 if kind == "hyperpixel" else 1
        self.hints_in_frame = kind != "hyperpixel"
        self.fixed_buttons = kind == "hyperpixel"
        self.name = "HyperPixel 4 (simulated)" if kind == "hyperpixel" else "Display HAT Mini (simulated)"
        # The HyperPixel's button fonts.
        self._fonts = HpFonts() if kind == "hyperpixel" else None
        # Where the screen is written.
        self.png = png
        # The script's steps left (None: the keyboard).
        self.script = list(script) if script is not None else None
        # Where shots go.
        self.frames = frames
        # The last image shown.
        self.image = None
        # Letters to report held, and until when; touches between the buttons.
        self._held = set()
        self._until = 0.0
        self._taps = []
        # The next script step's time.
        self._next = time.monotonic() + 1.0
        # The LED and backlight, as told.
        self.led_rgb = (False, False, False)
        self.light = True
        # The terminal's settings to give back.
        self._term = None
        if self.script is None and sys.stdin.isatty():
            import termios
            import tty
            self._term = termios.tcgetattr(sys.stdin)
            tty.setcbreak(sys.stdin.fileno())

    def close(self):
        """The terminal as it was."""
        if self._term is not None:
            import termios
            termios.tcsetattr(sys.stdin, termios.TCSADRAIN, self._term)

    def _press(self, key, seconds=0.06):
        """key held for seconds."""
        self._held = {key}
        self._until = time.monotonic() + seconds

    def pressed(self):
        """The letters held now."""
        now = time.monotonic()
        if self._held and now >= self._until:
            self._held = set()
            return set()
        if self._held:
            return set(self._held)
        if self.script is not None:
            if not self.script or now < self._next:
                return set()
            step = self.script.pop(0)
            self._next = now + 0.25
            if step.startswith("wait:"):
                self._next = now + float(step[5:])
            elif step.startswith("shot:"):
                self.shot(step[5:])
            elif step.startswith("tap:"):
                _, x, y = step.split(":")
                hit = hp_hit(float(x), float(y))
                if hit[0] == "button":
                    self._press(SCREEN_LETTERS[hit[1]])
                else:
                    self._taps.append((hit[1], hit[2]))
            elif step == "Y!":
                self._press("Y", LONG_PRESS + 0.3)
                self._next = now + LONG_PRESS + 0.6
            elif step in ("A", "B", "X", "Y"):
                self._press(step)
            elif step == "quit":
                raise KeyboardInterrupt
            return set()
        import select
        if select.select([sys.stdin], [], [], 0)[0]:
            ch = sys.stdin.read(1)
            if ch in "abxy":
                self._press(ch.upper())
            elif ch == "Y":
                self._press("Y", LONG_PRESS + 0.3)
            elif ch == "q":
                raise KeyboardInterrupt
        return set()

    def taps(self):
        """The script's touches between the buttons."""
        out, self._taps = self._taps, []
        return out

    def shot(self, name):
        """The screen as it is now, to frames/NAME.png."""
        if self.frames and self.image is not None:
            os.makedirs(self.frames, exist_ok=True)
            self.image.save(os.path.join(self.frames, name + ".png"))

    def show(self, image, hints=None, held=None):
        """The frame to the PNG (the HyperPixel's: the whole wide screen)."""
        if self.kind == "hyperpixel":
            image = hp_compose(image, hints, held, self._fonts)
        self.image = image.copy()
        image.save(self.png + ".tmp.png")
        os.replace(self.png + ".tmp.png", self.png)

    def backlight(self, on):
        """Kept."""
        self.light = bool(on)

    def led(self, rgb):
        """Kept."""
        self.led_rgb = tuple(bool(c) for c in rgb)


# ------------------------------------------------------------------ helpers

def human_bytes(n):
    """1234567 -> '1.2 MB'."""
    try:
        n = float(n)
    except (TypeError, ValueError):
        return "?"
    if n < 0:
        return "?"
    for unit in ("bytes", "kB", "MB", "GB", "TB"):
        if n < 1000 or unit == "TB":
            return ("%d %s" % (n, unit)) if unit == "bytes" else ("%.1f %s" % (n, unit))
        n /= 1000.0
    return "?"


def human_seconds(s):
    """A span, short: '12 s', '5 min', '3 h 4 min', '2 d 3 h'."""
    try:
        s = int(s)
    except (TypeError, ValueError):
        return "?"
    if s < 0:
        return "never"
    if s < 60:
        return "%d s" % s
    if s < 3600:
        return "%d min" % (s // 60)
    if s < 86400:
        return "%d h %d min" % (s // 3600, s % 3600 // 60)
    return "%d d %d h" % (s // 86400, s % 86400 // 3600)


def fit_text(draw, text, font, width, from_left=False):
    """text cut to width with '...' (from the left for a path)."""
    text = str(text)
    if draw.textlength(text, font=font) <= width:
        return text
    while text and draw.textlength("..." + text if from_left else text + "...", font=font) > width:
        text = text[1:] if from_left else text[:-1]
    return ("..." + text) if from_left else (text + "...")


def wrap_text(draw, text, font, width):
    """text broken into lines that fit width (a word longer than width is
    broken too)."""
    lines = []
    for para in str(text).split("\n"):
        line = ""
        for word in para.split(" "):
            cand = word if not line else line + " " + word
            if draw.textlength(cand, font=font) <= width:
                line = cand
                continue
            if line:
                lines.append(line)
            while draw.textlength(word, font=font) > width:
                cut = len(word)
                while cut > 1 and draw.textlength(word[:cut], font=font) > width:
                    cut -= 1
                lines.append(word[:cut])
                word = word[cut:]
            line = word
        lines.append(line)
    return lines


def name_of(status):
    """The server's name as readers show it."""
    if not status:
        return "bookmanagerd"
    return status.get("nick") or status.get("name") or "bookmanagerd"


# ------------------------------------------------------------------ screens

class Screen:
    """One screen: a title, what the four buttons do, a body."""

    # The title ('' = the server's name).
    title = ""

    def hints(self, app):
        """The buttons' words by role ('' = the button does nothing)."""
        return {"UP": "Up", "DOWN": "Down", "OK": "Open", "BACK": "Back"}

    def draw(self, app, d, top, bottom):
        """The body between top and bottom."""

    def press(self, app, role):
        """A button by its role. Back pops by default."""
        if role == "BACK":
            app.pop()

    def update(self, app):
        """The server's state changed."""

    def tap(self, app, x, y):
        """A touch at x, y (the HyperPixel), in the screens' coordinates."""

    def get_title(self, app):
        """The title shown."""
        return self.title or name_of(app.status)


class ListScreen(Screen):
    """A list of rows (label, value, colour); Up and Down move, OK opens."""

    # Rows shown at once, and their height.
    ROW = 26

    def __init__(self):
        """At the top."""
        # The row chosen, and the first shown.
        self.sel = 0
        self.first = 0

    def rows(self, app):
        """The rows: (label, value, value's colour)."""
        return []

    def empty_text(self, app):
        """Shown when there are no rows."""
        return "Nothing here."

    def open(self, app, index):
        """OK on row index."""

    def tap(self, app, x, y):
        """A row touched: chosen and opened."""
        top = getattr(self, "_top", None)
        if top is None or y < top:
            return
        i = self.first + int((y - top) // self.ROW)
        if self.first <= i < min(len(self.rows(app)), self.first + self._shown):
            self.sel = i
            self.open(app, i)

    def hints(self, app):
        """Up, Down, Open, Back - none of the first three without rows."""
        n = len(self.rows(app))
        return {"UP": "Up" if n > 1 else "", "DOWN": "Down" if n > 1 else "", "OK": "Open" if n else "",
                "BACK": "Back"}

    def press(self, app, role):
        """Moves, opens, goes back."""
        n = len(self.rows(app))
        if role == "UP" and n:
            self.sel = (self.sel - 1) % n
        elif role == "DOWN" and n:
            self.sel = (self.sel + 1) % n
        elif role == "OK" and n:
            self.open(app, self.sel)
        else:
            Screen.press(self, app, role)

    def draw(self, app, d, top, bottom):
        """The rows, the chosen one marked, scrolled to it."""
        rows = self.rows(app)
        if not rows:
            y = top + 8
            for line in wrap_text(d, self.empty_text(app), app.fonts.body, WIDTH - 24):
                d.text((12, y), line, font=app.fonts.body, fill=DIM)
                y += 21
            return
        self.sel = min(self.sel, len(rows) - 1)
        shown = max(1, (bottom - top) // self.ROW)
        if self.sel < self.first:
            self.first = self.sel
        if self.sel >= self.first + shown:
            self.first = self.sel - shown + 1
        self.first = max(0, min(self.first, max(0, len(rows) - shown)))
        # where the rows were drawn, for a touch
        self._top, self._shown = top, shown
        y = top
        for i in range(self.first, min(len(rows), self.first + shown)):
            label, value, colour = rows[i]
            if i == self.sel:
                d.rounded_rectangle((4, y, WIDTH - 9, y + self.ROW - 3), radius=6, fill=SELECT)
            vw = d.textlength(str(value), font=app.fonts.value) if value != "" else 0
            d.text((12, y + 3), fit_text(d, label, app.fonts.body, WIDTH - 36 - vw), font=app.fonts.body, fill=TEXT)
            if value != "":
                d.text((WIDTH - 16 - vw, y + 4), str(value), font=app.fonts.value,
                       fill=TEXT if i == self.sel and colour == DIM else colour)
            y += self.ROW
        # a scroll bar when there is more than is shown
        if len(rows) > shown:
            h = bottom - top - 4
            bar = max(12, h * shown // len(rows))
            pos = top + 2 + (h - bar) * self.first // max(1, len(rows) - shown)
            d.rounded_rectangle((WIDTH - 5, pos, WIDTH - 2, pos + bar), radius=2, fill=DIM)


class TextScreen(Screen):
    """Lines of text (label, value) to read; Up and Down scroll."""

    def __init__(self):
        """At the top."""
        # The first line shown.
        self.first = 0
        # How many lines there were last time, and how many fit.
        self._count = 0
        self._shown = 1

    def lines(self, app):
        """(label, value, colour) - label '' = value over the whole width."""
        return []

    def hints(self, app):
        """Up and Down when there is more than fits."""
        more = self._count > self._shown
        return {"UP": "Up" if more else "", "DOWN": "Down" if more else "", "OK": "", "BACK": "Back"}

    def press(self, app, role):
        """Scrolls, goes back."""
        if role == "UP":
            self.first = max(0, self.first - 1)
        elif role == "DOWN":
            self.first = min(max(0, self._count - self._shown), self.first + 1)
        else:
            Screen.press(self, app, role)

    def draw(self, app, d, top, bottom):
        """The lines, label left, value after it, wrapped."""
        out = []
        for label, value, colour in self.lines(app):
            if label:
                width = WIDTH - 24 - 104
                parts = wrap_text(d, value, app.fonts.value, width) or [""]
                out.append((label, parts[0], colour))
                out.extend(("", p, colour, True) for p in parts[1:])
            else:
                out.extend(("", p, colour) for p in wrap_text(d, value, app.fonts.value, WIDTH - 24))
        self._count = len(out)
        self._shown = max(1, (bottom - top) // 21)
        self.first = max(0, min(self.first, self._count - self._shown))
        y = top + 2
        for row in out[self.first:self.first + self._shown]:
            label, value, colour = row[0], row[1], row[2]
            if label or len(row) == 4:
                d.text((12, y), label, font=app.fonts.small, fill=DIM)
                d.text((116, y), value, font=app.fonts.value, fill=colour)
            else:
                d.text((12, y), value, font=app.fonts.value, fill=colour)
            y += 21


class HomeScreen(ListScreen):
    """The start: what there is, with its count."""

    def items(self, app):
        """(key, label, value, colour) of the rows."""
        st = app.status or {}
        out = []
        code = st.get("pairing")
        if code:
            out.append(("code", "Code for %s" % (code.get("name") or "a reader"), "show", AMBER))
        readers = st.get("readers") or []
        out.append(("readers", "Readers nearby", str(len(readers)), ACCENT if readers else DIM))
        out.append(("paired", "Paired devices", str(len(st.get("paired") or [])), DIM))
        out.append(("library", "Library", "%s books" % st.get("books", "?"), DIM))
        cp = st.get("codePairing")
        out.append(("codepairing", "Pairing by the code", "on" if cp else "off" if cp is not None else "?",
                    GREEN if cp else AMBER))
        out.append(("server", "Server", st.get("version", ""), DIM))
        out.append(("log", "Log", "", DIM))
        return out

    def rows(self, app):
        """The items as rows."""
        return [(i[1], i[2], i[3]) for i in self.items(app)]

    def hints(self, app):
        """Y puts the screen off here."""
        h = ListScreen.hints(self, app)
        h["OK"] = "Change" if self._key(app) == "codepairing" else "Open"
        h["BACK"] = "Sleep"
        return h

    def _key(self, app):
        """The key of the row chosen."""
        items = self.items(app)
        return items[min(self.sel, len(items) - 1)][0] if items else ""

    def press(self, app, role):
        """Back: the screen off."""
        if role == "BACK":
            app.sleep()
            return
        ListScreen.press(self, app, role)

    def open(self, app, index):
        """Opens the row's screen, or changes pairing by the code."""
        key = self.items(app)[index][0]
        if key == "code":
            app.show_code(force=True)
        elif key == "readers":
            app.push(ReadersScreen())
        elif key == "paired":
            app.push(PairedScreen())
        elif key == "library":
            app.push(LibraryScreen())
        elif key == "server":
            app.push(ServerScreen())
        elif key == "log":
            app.push(LogScreen())
        elif key == "codepairing":
            on = not (app.status or {}).get("codePairing")
            app.run("Pairing by the code %s..." % ("on" if on else "off"),
                    lambda c: c.call("POST", "/admin/config", {"codePairing": on}),
                    lambda st: app.toast("Code pairing: %s" % ("on" if st.get("codePairing") else "off")))


class ReadersScreen(ListScreen):
    """The readers whose link panel is open now: they show a code."""

    title = "Readers nearby"

    def rows(self, app):
        """Each reader: its name, whether it is paired."""
        return [(r.get("name") or r.get("id", "?"), "paired" if r.get("paired") else "", GREEN)
                for r in (app.status or {}).get("readers") or []]

    def empty_text(self, app):
        """How a reader is made to appear."""
        return ("No reader is heard. Open a reader's link panel (\"Get books from BookManager\") "
                "and it appears here.")

    def hints(self, app):
        """OK asks the reader."""
        h = ListScreen.hints(self, app)
        if h["OK"]:
            h["OK"] = "Pair"
        return h

    def open(self, app, index):
        """Asks the reader to pair; then its code is typed."""
        reader = ((app.status or {}).get("readers") or [])[index]
        rid = str(reader.get("id", ""))
        name = reader.get("name") or rid
        app.run("Asking %s to pair..." % name,
                lambda c: c.call("POST", "/admin/reader/pair?id=" + lc.url_encode(rid), timeout=lc.TIMEOUT_READER),
                lambda st: app.push(CodeEntryScreen(rid, name)))


class CodeEntryScreen(Screen):
    """The six digits a reader shows, typed with Up and Down."""

    title = "Type the reader's code"

    def __init__(self, rid, name):
        """For the reader rid, called name."""
        # The reader.
        self.rid, self.name = rid, name
        # The digits, and the one being typed.
        self.digits = [0] * 6
        self.pos = 0

    def hints(self, app):
        """Up and Down change the digit, OK the next, Back the one before."""
        return {"UP": "+1", "DOWN": "-1", "OK": "Send" if self.pos == 5 else "Next",
                "BACK": "Cancel" if self.pos == 0 else "Prev"}

    def press(self, app, role):
        """Types."""
        if role == "UP":
            self.digits[self.pos] = (self.digits[self.pos] + 1) % 10
        elif role == "DOWN":
            self.digits[self.pos] = (self.digits[self.pos] - 1) % 10
        elif role == "OK":
            if self.pos < 5:
                self.pos += 1
                return
            code = "".join(str(n) for n in self.digits)
            app.run("Sending the code to %s..." % self.name,
                    lambda c: c.call("POST", "/admin/reader/confirm?id=%s&code=%s" % (lc.url_encode(self.rid), code),
                                     timeout=lc.TIMEOUT_READER),
                    lambda st: self._done(app),
                    lambda e: app.message("Not paired", str(e)))
        elif role == "BACK":
            if self.pos > 0:
                self.pos -= 1
            else:
                app.pop()

    def tap(self, app, x, y):
        """A digit touched: typed next; touched again: one up."""
        box, gap = 40, 8
        x0 = (WIDTH - (6 * box + 5 * gap + 10)) // 2
        if not 100 <= y <= 156:
            return
        for i in range(6):
            left = x0 + i * (box + gap) + (10 if i >= 3 else 0)
            if left <= x <= left + box:
                if i == self.pos:
                    self.digits[i] = (self.digits[i] + 1) % 10
                else:
                    self.pos = i
                return

    def _done(self, app):
        """Paired: back to the readers."""
        app.pop()
        app.toast("%s is paired" % self.name, GREEN)
        app.flash_green()

    def draw(self, app, d, top, bottom):
        """The six boxes, the one being typed marked."""
        d.text((12, top + 2), fit_text(d, "The code %s shows:" % self.name, app.fonts.body, WIDTH - 24),
               font=app.fonts.body, fill=DIM)
        box, gap = 40, 8
        x0 = (WIDTH - (6 * box + 5 * gap + 10)) // 2
        y = top + 44
        for i, n in enumerate(self.digits):
            x = x0 + i * (box + gap) + (10 if i >= 3 else 0)
            current = i == self.pos
            d.rounded_rectangle((x, y, x + box, y + 56), radius=7, fill=SELECT if current else PANEL,
                                outline=ACCENT if current else None, width=2)
            t = str(n)
            tw = d.textlength(t, font=app.fonts.digit)
            d.text((x + (box - tw) / 2, y + 8), t, font=app.fonts.digit, fill=TEXT if i <= self.pos else DIM)
        d.text((12, y + 72), "Digit %d of 6" % (self.pos + 1), font=app.fonts.small, fill=DIM)


class PairedScreen(ListScreen):
    """Who is paired with the server."""

    title = "Paired devices"

    def rows(self, app):
        """Each pairing: its name and role."""
        out = []
        for p in (app.status or {}).get("paired") or []:
            mine = app.own_id and lc.clean_id(p.get("id", "")) == app.own_id
            out.append((p.get("name") or p.get("id", "?"), "this panel" if mine else p.get("role", ""),
                        ACCENT if p.get("role") == "admin" else DIM))
        return out

    def empty_text(self, app):
        """Nobody yet."""
        return "Nothing is paired yet. Readers nearby asks a reader to pair."

    def open(self, app, index):
        """The pairing's details."""
        p = ((app.status or {}).get("paired") or [])[index]
        app.push(PairingScreen(lc.clean_id(p.get("id", ""))))


class PairingScreen(TextScreen):
    """One pairing, and ending it."""

    title = "Paired device"

    def __init__(self, pid):
        """The pairing of the id pid."""
        TextScreen.__init__(self)
        # Its id.
        self.pid = pid

    def pairing(self, app):
        """Its entry in the state (None: gone)."""
        for p in (app.status or {}).get("paired") or []:
            if lc.clean_id(p.get("id", "")) == self.pid:
                return p
        return None

    def mine(self, app):
        """Whether it is this panel's own pairing."""
        return bool(app.own_id) and self.pid == app.own_id

    def lines(self, app):
        """Its name, role, how and when."""
        p = self.pairing(app)
        if p is None:
            return [("", "It is no longer paired.", DIM)]
        idle = p.get("idle", -1)
        return [("Name", p.get("name", ""), TEXT),
                ("Role", p.get("role", "") + (" (this panel)" if self.mine(app) else ""), TEXT),
                ("Paired by", p.get("how", ""), TEXT),
                ("Since", str(p.get("since", "")).replace("T", " ").rstrip("Z")[:16], TEXT),
                ("Last call", "none since the start" if idle is None or idle < 0 else human_seconds(idle) + " ago",
                 TEXT),
                ("From", p.get("from", "") or "-", TEXT)]

    def hints(self, app):
        """OK ends it - never this panel's own."""
        h = TextScreen.hints(self, app)
        h["OK"] = "End it" if self.pairing(app) and not self.mine(app) else ""
        return h

    def press(self, app, role):
        """OK: asks first."""
        p = self.pairing(app)
        if role == "OK" and p and not self.mine(app):
            name = p.get("name") or self.pid
            app.push(ConfirmScreen("End the pairing?",
                                   "%s will have to pair again to read books from the server." % name,
                                   lambda: app.run("Ending the pairing...",
                                                   lambda c: c.call("POST", "/admin/unpair?id=" + lc.url_encode(self.pid)),
                                                   lambda st: (app.pop(), app.toast("%s is no longer paired" % name)))))
            return
        TextScreen.press(self, app, role)


class LibraryScreen(TextScreen):
    """The book folders, and looking through them again."""

    title = "Library"

    def lines(self, app):
        """The count, then each folder."""
        st = app.status or {}
        out = [("Books", "%s (%s)" % (st.get("books", "?"), human_bytes(st.get("bytes", -1))), TEXT)]
        folders = st.get("folders") or []
        if not folders:
            out.append(("", "No book folder yet: bookmanagerd --add-folder, or the admin program.", AMBER))
        for f in folders:
            out.append(("", f.get("path", ""), TEXT))
            if not f.get("exists"):
                out.append(("", "    not there", RED))
            elif f.get("free", -1) is not None and f.get("free", -1) >= 0:
                out.append(("", "    %s free" % human_bytes(f.get("free")), DIM))
        return out

    def hints(self, app):
        """OK looks again."""
        h = TextScreen.hints(self, app)
        h["OK"] = "Rescan"
        return h

    def press(self, app, role):
        """OK: the folders looked through again."""
        if role == "OK":
            app.run("Looking through the folders...", lambda c: c.call("POST", "/admin/rescan"),
                    lambda st: app.toast("%s books" % st.get("books", "?")))
            return
        TextScreen.press(self, app, role)


class ServerScreen(TextScreen):
    """The server itself."""

    title = "Server"

    def lines(self, app):
        """Its names, version, address, time up, account."""
        st = app.status or {}
        site = st.get("site") or {}
        if site.get("claimed"):
            account = "in your account"
        elif site.get("registered"):
            account = "registered, in no account"
        else:
            account = "not activated"
        return [("Name", st.get("name", ""), TEXT),
                ("Shown as", st.get("nick") or "(its name)", TEXT),
                ("Version", st.get("version", ""), TEXT),
                ("Address", "%s:%s" % (st.get("address", "?"), st.get("port", "?")), TEXT),
                ("Up for", human_seconds(st.get("uptime", 0)), TEXT),
                ("System", st.get("os", ""), TEXT),
                ("Link site", account, TEXT if site.get("claimed") else AMBER),
                ("Readers", "heard" if st.get("hearing") else "NOT heard (UDP 47820)",
                 TEXT if st.get("hearing") else RED),
                ("Panel", "%s, %s" % (VERSION, app.client_kind), DIM)]


class LogScreen(Screen):
    """The server's log, newest at the bottom; it follows while shown."""

    title = "Log"
    # The lines kept here.
    KEEP = 300

    def __init__(self):
        """Empty: asked for at once."""
        # The log's lines, and the next one to ask for.
        self.lines = []
        self.next = 0
        # Lines up from the bottom (0 = following the end).
        self.back = 0
        # When it was last asked for.
        self.asked = 0.0
        # Wrapped lines last drawn, and how many fit.
        self._count = 0
        self._shown = 1

    def hints(self, app):
        """Up and Down scroll, OK goes to the end."""
        return {"UP": "Up", "DOWN": "Down", "OK": "End" if self.back else "", "BACK": "Back"}

    def press(self, app, role):
        """Scrolls."""
        if role == "UP":
            self.back = min(max(0, self._count - self._shown), self.back + 3)
        elif role == "DOWN":
            self.back = max(0, self.back - 3)
        elif role == "OK":
            self.back = 0
        else:
            Screen.press(self, app, role)

    def update(self, app):
        """Asks for new lines with every look at the server."""
        if app.busy or time.monotonic() - self.asked < POLL_SECONDS:
            return
        self.asked = time.monotonic()
        start = self.next

        def got(ans):
            """New lines in."""
            new = [str(x) for x in ans.get("lines") or []]
            self.lines = (self.lines + new)[-self.KEEP:]
            try:
                self.next = int(ans.get("next", self.next))
            except (TypeError, ValueError):
                pass
            app.dirty = True
        app.background(lambda c: c.call("GET", "/admin/log?from=%d" % start), got)

    def draw(self, app, d, top, bottom):
        """The lines, without their date, wrapped."""
        wrapped = []
        for line in self.lines:
            # "2026-12-11 02:34:00  admin: ..." -> "02:34:00 admin: ..."
            if len(line) > 20 and line[4] == "-" and line[10] == " ":
                line = line[11:19] + " " + line[19:].strip()
            wrapped.extend(wrap_text(d, line, app.fonts.mono, WIDTH - 16))
        self._count = len(wrapped)
        self._shown = max(1, (bottom - top) // 13)
        end = len(wrapped) - self.back
        y = top
        if not wrapped:
            d.text((8, y), "(asking...)", font=app.fonts.mono, fill=DIM)
        for line in wrapped[max(0, end - self._shown):end]:
            d.text((8, y), line, font=app.fonts.mono, fill=TEXT)
            y += 13


class CodeScreen(Screen):
    """The code a reader asked the server for (the protocol's 6a), as a
    BookManager with a window shows it: typed on the reader."""

    title = "Pairing code"

    def __init__(self, pairing):
        """The state's "pairing"."""
        # Who asked, and the code.
        self.client = lc.clean_id(pairing.get("client", ""))
        self.name = pairing.get("name") or "A reader"
        self.code = str(pairing.get("code", ""))

    def hints(self, app):
        """Hide or refuse."""
        return {"UP": "", "DOWN": "", "OK": "Hide", "BACK": "Refuse"}

    def press(self, app, role):
        """OK hides it (Home shows it again); Back refuses, asked first."""
        if role == "OK":
            app.hidden_code = (self.client, self.code)
            app.pop()
        elif role == "BACK":
            app.push(ConfirmScreen("Refuse the code?", "%s will not be paired by this code." % self.name,
                                   lambda: app.run("Refusing...", lambda c: c.call("POST", "/admin/pair/refuse"),
                                                   lambda st: app.toast("Refused"))))

    def draw(self, app, d, top, bottom):
        """Who asks, the code big, the time left."""
        d.text((12, top), fit_text(d, "%s asks to pair." % self.name, app.fonts.body, WIDTH - 24),
               font=app.fonts.body, fill=TEXT)
        d.text((12, top + 22), "Type this code on it:", font=app.fonts.body, fill=DIM)
        code = self.code[:3] + " " + self.code[3:] if len(self.code) == 6 else self.code
        cw = d.textlength(code, font=app.fonts.code)
        d.rounded_rectangle((16, top + 50, WIDTH - 16, top + 120), radius=10, fill=PANEL)
        d.text(((WIDTH - cw) / 2, top + 54), code, font=app.fonts.code, fill=AMBER)
        p = (app.status or {}).get("pairing") or {}
        try:
            left = int(p.get("seconds", 0)) - int(time.monotonic() - app.status_at)
        except (TypeError, ValueError):
            left = 0
        if left > 0:
            d.text((12, top + 128), "%d s left" % left, font=app.fonts.small, fill=DIM)


class ConfirmScreen(Screen):
    """A question: OK yes, Back no."""

    def __init__(self, question, text, yes):
        """question as the title, text beneath, yes() when OK."""
        # What is asked.
        self.title = question
        self.text = text
        # What OK does.
        self.yes = yes

    def hints(self, app):
        """Yes or no."""
        return {"UP": "", "DOWN": "", "OK": "Yes", "BACK": "No"}

    def press(self, app, role):
        """OK: done; Back: not."""
        if role == "OK":
            app.pop()
            self.yes()
        elif role == "BACK":
            app.pop()

    def draw(self, app, d, top, bottom):
        """The text."""
        y = top + 6
        for line in wrap_text(d, self.text, app.fonts.body, WIDTH - 24):
            d.text((12, y), line, font=app.fonts.body, fill=TEXT)
            y += 21


class MessageScreen(Screen):
    """Something to read: OK or Back closes it."""

    def __init__(self, title, text, colour=TEXT):
        """title, then text."""
        # What is said.
        self.title = title
        self.text = text
        self.colour = colour

    def hints(self, app):
        """OK."""
        return {"UP": "", "DOWN": "", "OK": "OK", "BACK": ""}

    def press(self, app, role):
        """Closes."""
        if role in ("OK", "BACK"):
            app.pop()

    def draw(self, app, d, top, bottom):
        """The text."""
        y = top + 4
        for line in wrap_text(d, self.text, app.fonts.body, WIDTH - 24)[:(bottom - top) // 21]:
            d.text((12, y), line, font=app.fonts.body, fill=self.colour)
            y += 21


class OfflineScreen(Screen):
    """The server is not reached, or the panel is not paired with it."""

    title = "bookpanel"

    def hints(self, app):
        """OK tries at once."""
        return {"UP": "", "DOWN": "", "OK": "Retry", "BACK": "Sleep"}

    def press(self, app, role):
        """Retry or sleep."""
        if role == "OK":
            app.next_poll = 0
        elif role == "BACK":
            app.sleep()

    def get_title(self, app):
        """What is wrong."""
        return "Not paired" if app.not_paired else "Server not reached"

    def draw(self, app, d, top, bottom):
        """Why, and what to do."""
        if app.not_paired:
            text = ("This panel is not paired with the server. On the server run:\n"
                    "  bookmanagerd --admin-token\n"
                    "then on this Pi:\n"
                    "  bookpanel --adopt")
        else:
            text = app.error or "Looking for the server..."
            text += "\n\nWhere: %s" % app.where()
        y = top + 4
        for line in wrap_text(d, text, app.fonts.value, WIDTH - 24)[:(bottom - top) // 20]:
            d.text((12, y), line, font=app.fonts.value, fill=TEXT if app.not_paired else AMBER)
            y += 20


# ---------------------------------------------------------------------- app

class Panel:
    """The panel: the screens, the buttons, the LED, the calls to the server
    (on a thread of their own, one at a time)."""

    def __init__(self, hw, state, opts):
        """On hardware hw, with the panel's state and the options."""
        # The HAT (or its simulation).
        self.hw = hw
        # The panel's state file.
        self.state = state
        # The options: flip, sleep, settings, buttons.
        self.opts = opts
        # The drawing's scale (2 on the HyperPixel), and its fonts.
        self.scale = getattr(hw, "scale", 1)
        self.fonts = Fonts(self.scale)
        # The client (LocalClient or RemoteClient), and what it is.
        self.client = None
        self.client_kind = ""
        # This panel's own pairing id (remote only: the local token is no pairing).
        self.own_id = ""
        # The state file's time, to see --adopt or --server change it.
        self._state_mtime = 0.0
        self.make_client()
        # The server's last state, and when it came (monotonic).
        self.status = None
        self.status_at = 0.0
        # What is wrong ('' = nothing); whether the panel is not paired.
        self.error = ""
        self.not_paired = False
        # The screens, the start at the bottom.
        self.stack = [HomeScreen()]
        # A call the user waits for: its words ('' = none).
        self.busy = ""
        # A short note over the bottom: (text, colour, until).
        self.toast_note = None
        # The pairing code hidden by the user: (client, code).
        self.hidden_code = None
        # The code shown last, to tell when it was used.
        self._shown_code = None
        # Until when the LED is green.
        self.green_until = 0.0
        # When the next look at the server is due (monotonic).
        self.next_poll = 0.0
        # Whether a look is under way.
        self._polling = False
        # Whether the screen is to be drawn again.
        self.dirty = True
        # The screen on; the last press.
        self.screen_on = True
        self.last_input = time.monotonic()
        # The calls, and their answers back to this thread.
        self._jobs = queue.Queue()
        self._done = queue.Queue()
        threading.Thread(target=self._worker, daemon=True).start()
        # Buttons held, since when, and their last repeat.
        self._held = {}
        self._repeat = {}
        self._long_done = set()
        # The image last sent to the screen.
        self._last_image = None
        # letter -> role, by where the buttons are
        order = (opts.get("buttons") or "A B X Y").split()
        if len(order) != 4 or set(order) != {"A", "B", "X", "Y"}:
            order = ["A", "B", "X", "Y"]
        if getattr(hw, "fixed_buttons", False):
            # drawn on the screen: where they are drawn
            order = ["A", "B", "X", "Y"]
        elif opts.get("flip"):
            # turned round: top left is bottom right
            order = [order[3], order[2], order[1], order[0]]
        # role -> letter shown beside it
        self.letter = dict(zip(ROLES, order))
        self.role = {v: k for k, v in self.letter.items()}

    # ------------------------------------------------------------- the client

    def make_client(self):
        """The client for the state's "server": local, auto or an address."""
        try:
            self._state_mtime = os.path.getmtime(self.state.path)
        except OSError:
            self._state_mtime = 0.0
        self.client, self.client_kind, self.own_id = make_client(self.state, self.opts)

    def where(self):
        """Where the server is looked for."""
        return self.client.where if self.client else "?"

    def _reload_state(self):
        """The state file read again when another bookpanel (--adopt,
        --server) changed it."""
        try:
            m = os.path.getmtime(self.state.path)
        except OSError:
            return
        if m != self._state_mtime:
            self.state = lc.PanelState(self.state.path)
            self.make_client()
            self.not_paired = False

    def _worker(self):
        """Runs the calls one after another."""
        while True:
            fn, ok, err, client = self._jobs.get()
            try:
                result = fn(client)
                self._done.put((ok, result, None))
            except Exception as e:  # every failure goes back to the screen
                self._done.put((err, None, e))

    def background(self, fn, ok=None, err=None):
        """fn(client) on the worker; ok(result) or err(error) back here."""
        self._jobs.put((fn, ok, err, self.client))

    def run(self, words, fn, ok=None, err=None):
        """A call the user waits for, words shown meanwhile; its answer (a
        state) taken in; an error shown unless err takes it."""
        self.busy = words
        self.dirty = True

        def done(result):
            """Answered."""
            self.busy = ""
            self.take_status(result)
            if ok:
                ok(result)

        def failed(e):
            """Not."""
            self.busy = ""
            self.dirty = True
            if isinstance(e, lc.NotPaired):
                # (not reached: the next look at the server says so)
                self.note_error(e)
            elif err:
                err(e)
            else:
                self.message("Did not work", str(e))
        self.background(fn, done, failed)

    def poll(self):
        """Asks the server how it is."""
        if self._polling:
            return
        self._polling = True
        self._reload_state()

        def got(st):
            """Its state."""
            self._polling = False
            self.next_poll = time.monotonic() + POLL_SECONDS
            self.take_status(st)

        def failed(e):
            """Not reached, or not paired."""
            self._polling = False
            self.next_poll = time.monotonic() + RETRY_SECONDS
            self.note_error(e)
        self.background(lambda c: c.call("GET", "/admin/status"), got, failed)

    def take_status(self, st):
        """A state answered: kept, the screens told."""
        if not isinstance(st, dict) or "paired" not in st:
            return
        self.status = st
        self.status_at = time.monotonic()
        if self.error or self.not_paired:
            self.error = ""
            self.not_paired = False
            if isinstance(self.stack[-1], OfflineScreen):
                self.stack = [HomeScreen()]
        self.check_code()
        for s in self.stack:
            s.update(self)
        self.dirty = True

    def note_error(self, e):
        """A call failed: not reached or not paired is shown at once."""
        if isinstance(e, lc.NotPaired):
            self.not_paired = True
            self.error = str(e)
        elif isinstance(e, lc.AdminError) and e.status == 0:
            self.error = str(e)
        else:
            return
        if not isinstance(self.stack[-1], OfflineScreen):
            self.stack = [HomeScreen(), OfflineScreen()]
        self.dirty = True

    # ------------------------------------------------------------- the screens

    def push(self, screen):
        """screen on top."""
        self.stack.append(screen)
        self.dirty = True

    def pop(self):
        """Back one screen (never past the start)."""
        if len(self.stack) > 1:
            self.stack.pop()
        self.dirty = True

    def home(self):
        """Back to the start."""
        self.stack = [self.stack[0]] if not isinstance(self.stack[-1], OfflineScreen) else self.stack
        self.dirty = True

    def message(self, title, text):
        """A message to read."""
        self.push(MessageScreen(title, text))

    def toast(self, text, colour=TEXT):
        """A short note over the bottom."""
        self.toast_note = (text, colour, time.monotonic() + TOAST_SECONDS)
        self.dirty = True

    def flash_green(self):
        """The LED green a moment."""
        self.green_until = time.monotonic() + 3.0

    def sleep(self):
        """The screen off (any button wakes it)."""
        self.screen_on = False
        self.hw.backlight(False)

    def wake(self):
        """The screen on."""
        self.last_input = time.monotonic()
        if not self.screen_on:
            self.screen_on = True
            self.dirty = True
            self._last_image = None
            self.hw.backlight(True)

    def check_code(self):
        """A reader asked for a code: shown (waking the screen) unless
        hidden; when it is no longer offered, said what became of it."""
        p = (self.status or {}).get("pairing")
        key = (lc.clean_id(p.get("client", "")), str(p.get("code", ""))) if p else None
        name = (p.get("name") or "The reader") if p else ""
        on_top = self.stack[-1]
        if key is None:
            if self._shown_code:
                client, _, who = self._shown_code
                paired = any(lc.clean_id(x.get("id", "")) == client for x in self.status.get("paired") or [])
                self.stack = [s for s in self.stack if not isinstance(s, CodeScreen)] or [HomeScreen()]
                if paired:
                    self.toast("%s is paired" % who, GREEN)
                    self.flash_green()
                else:
                    self.toast("The code is no longer offered")
                self._shown_code = None
            return
        if self._shown_code and self._shown_code[:2] != key:
            self.stack = [s for s in self.stack if not isinstance(s, CodeScreen)] or [HomeScreen()]
        self._shown_code = key + (name,)
        if key != self.hidden_code and not any(isinstance(s, CodeScreen) for s in self.stack):
            self.wake()
            if not isinstance(on_top, ConfirmScreen):
                self.push(CodeScreen(p))

    def show_code(self, force=False):
        """The code screen again (from the start)."""
        p = (self.status or {}).get("pairing")
        if p:
            self.hidden_code = None
            self.push(CodeScreen(p))

    # ------------------------------------------------------------- buttons

    def read_buttons(self):
        """The buttons looked at: presses, holds, repeats."""
        now = time.monotonic()
        held = self.hw.pressed()
        if held != set(self._held):
            # (the HyperPixel lights the button held)
            self.dirty = True
        for x, y in self.hw.taps():
            if not self.screen_on:
                self.wake()
            elif not self.busy:
                self.wake()
                self.stack[-1].tap(self, x, y)
                self.dirty = True
        for letter in held - set(self._held):
            self._held[letter] = now
            self._repeat[letter] = now
            if not self.screen_on:
                # the press that wakes does nothing else
                self._long_done.add(letter)
                self.wake()
                continue
            self.wake()
            role = self.role.get(letter)
            if role in ("UP", "DOWN", "OK"):
                self.do(role)
        for letter in list(self._held):
            role = self.role.get(letter)
            if letter not in held:
                began = self._held.pop(letter)
                if role == "BACK" and letter not in self._long_done and now - began < LONG_PRESS:
                    self.do("BACK")
                self._long_done.discard(letter)
                continue
            if letter in self._long_done:
                continue
            if role == "BACK" and now - self._held[letter] >= LONG_PRESS:
                self._long_done.add(letter)
                if not self.busy:
                    self.home()
            elif role in ("UP", "DOWN") and now - self._held[letter] >= REPEAT_AFTER and \
                    now - self._repeat[letter] >= REPEAT_EVERY:
                self._repeat[letter] = now
                self.do(role)

    def do(self, role):
        """A button's role, to the screen on top (nothing while busy)."""
        if self.busy:
            return
        if self.hints_of(self.stack[-1]).get(role, "") == "":
            return
        self.stack[-1].press(self, role)
        self.dirty = True

    def hints_of(self, screen):
        """What the buttons do on screen."""
        return screen.hints(self)

    # ------------------------------------------------------------- drawing

    def led_now(self):
        """The LED's colour now."""
        now = time.monotonic()
        if (self.status or {}).get("pairing") and not self.error:
            return (False, False, int(now * 2) % 2 == 0)
        if self.error or self.not_paired:
            return (True, False, False)
        if now < self.green_until:
            return (False, True, False)
        return (False, False, False)

    def render(self):
        """The screen on top: (its picture, what the buttons do). On the HAT
        the buttons' words are drawn in the corners beside them; on the
        HyperPixel on the buttons themselves, and the status at the top."""
        s = self.scale
        img = Image.new("RGB", (WIDTH * s, HEIGHT * s), BG)
        d = Canvas(img, s)
        screen = self.stack[-1]
        hints = self.hints_of(screen)
        if self.busy:
            hints = {"UP": "", "DOWN": "", "OK": "", "BACK": ""}
        corners = getattr(self.hw, "hints_in_frame", True)
        if corners:
            # the top row: Up (top left) and OK (top right)
            self.hint(d, "UP", hints.get("UP", ""), 3, False)
            self.hint(d, "OK", hints.get("OK", ""), 3, True)
        # the title
        title = fit_text(d, screen.get_title(self), self.fonts.title, WIDTH - 20)
        d.text((10, 25), title, font=self.fonts.title, fill=TEXT)
        d.line((10, 50, WIDTH - 10, 50), fill=PANEL, width=1)
        # the body
        screen.draw(self, d, 56, HEIGHT - 28 if corners else HEIGHT - 6)
        if corners:
            # the bottom row: Down (bottom left), Back (bottom right), and between
            d.rectangle((0, HEIGHT - 26, WIDTH, HEIGHT), fill=BG)
            left = self.hint(d, "DOWN", hints.get("DOWN", ""), HEIGHT - 23, False)
            right = self.hint(d, "BACK", hints.get("BACK", ""), HEIGHT - 23, True)
            self.status_line(d, left, right, HEIGHT - 21)
        else:
            self.status_line(d, 0, WIDTH, 5)
        if self.busy:
            self.draw_busy(d)
        return img, hints

    def hint(self, d, role, words, y, right):
        """A button's letter in a circle and its words, at its corner."""
        if not words:
            return WIDTH if right else 0
        letter = self.letter[role]
        tw = d.textlength(words, font=self.fonts.small)
        if right:
            cx = WIDTH - 13
            tx = cx - 13 - tw
        else:
            cx = 13
            tx = cx + 13
        d.ellipse((cx - 10, y, cx + 10, y + 20), fill=ACCENT)
        lw = d.textlength(letter, font=self.fonts.key)
        d.text((cx - lw / 2, y + 3), letter, font=self.fonts.key, fill=BG)
        d.text((tx, y + 2), words, font=self.fonts.small, fill=TEXT)
        return tx if right else tx + tw

    def status_line(self, d, left, right, y):
        """Between Down and Back (left and right: where their words end; at
        the top on the HyperPixel, at y): a toast, a code waiting, or how
        the server is."""
        now = time.monotonic()
        text, colour = "", DIM
        if self.toast_note and now < self.toast_note[2]:
            text, colour = self.toast_note[0], self.toast_note[1]
        elif self.error or self.not_paired:
            text, colour = ("not paired" if self.not_paired else "not reached"), RED
        elif (self.status or {}).get("pairing") and not isinstance(self.stack[-1], CodeScreen):
            text, colour = "a code is waiting", AMBER
        elif self.status:
            text = "%s:%s" % (self.status.get("address", "?"), self.status.get("port", "?"))
        if not text:
            return
        # centred when it fits there, else in the room between the two
        room = right - left - 16
        text = fit_text(d, text, self.fonts.small, room)
        tw = d.textlength(text, font=self.fonts.small)
        x = (WIDTH - tw) / 2
        if x < left + 8 or x + tw > right - 8:
            x = left + 8 + (room - tw) / 2
        d.text((x, y), text, font=self.fonts.small, fill=colour)

    def draw_busy(self, d):
        """A call under way: its words and a turning mark over the body."""
        d.rounded_rectangle((20, 80, WIDTH - 20, 170), radius=10, fill=PANEL, outline=ACCENT, width=2)
        lines = wrap_text(d, self.busy, self.fonts.body, WIDTH - 60)[:2]
        y = 92
        for line in lines:
            tw = d.textlength(line, font=self.fonts.body)
            d.text(((WIDTH - tw) / 2, y), line, font=self.fonts.body, fill=TEXT)
            y += 22
        n = int(time.monotonic() * 6) % 8
        for i in range(8):
            x = WIDTH // 2 - 42 + i * 12
            d.ellipse((x, 148, x + 7, 155), fill=ACCENT if i == n else DIM)

    # ------------------------------------------------------------- the loop

    def loop(self):
        """Until stopped: buttons every 20 ms, the server every 2 s, the
        screen when something changed."""
        last_led = None
        last_tick = 0
        while True:
            now = time.monotonic()
            self.read_buttons()
            while True:
                try:
                    fn, value, err = self._done.get_nowait()
                except queue.Empty:
                    break
                if fn:
                    fn(value if err is None else err)
                self.dirty = True
            if now >= self.next_poll and not self.busy:
                self.poll()
            sleep_after = self.opts.get("sleep", 0)
            if self.screen_on and sleep_after and now - self.last_input > sleep_after and \
                    not (self.status or {}).get("pairing"):
                self.sleep()
            # what changes with time: the code's seconds, the busy mark, a toast
            tick = int(now * 4)
            if tick != last_tick:
                last_tick = tick
                if self.busy or isinstance(self.stack[-1], CodeScreen) or self.toast_note:
                    self.dirty = True
                if self.toast_note and now >= self.toast_note[2]:
                    self.toast_note = None
            if self.dirty and self.screen_on:
                self.dirty = False
                img, hints = self.render()
                held = {self.role[k] for k in self._held if k in self.role}
                raw = (img.tobytes(), sorted(hints.items()), sorted(held))
                if raw != self._last_image:
                    self._last_image = raw
                    self.hw.show(img, hints, held)
            led = self.led_now() if self.opts.get("led", True) else (False, False, False)
            if led != last_led:
                last_led = led
                self.hw.led(led)
            time.sleep(0.02)

    def close(self):
        """The screen dark, the LED off, the display given back."""
        try:
            self.hw.show(Image.new("RGB", (WIDTH * self.scale, HEIGHT * self.scale), (0, 0, 0)), {}, set())
            self.hw.backlight(False)
            self.hw.led((False, False, False))
        except Exception:
            pass
        try:
            self.hw.close()
        except Exception:
            pass


# ---------------------------------------------------------------------- main

def make_client(state, opts):
    """(client, what it is, this panel's own pairing id) for the state's
    "server": local, auto or an address - local when nothing is said and
    the server's settings are readable here."""
    where = state.get("server") or ""
    settings = opts.get("settings")
    if where == "local" or (not where and settings and os.path.exists(settings)):
        # (the command line's token is no pairing: nothing of it is listed)
        return lc.LocalClient(settings, client_name()), "on this computer", ""
    return lc.RemoteClient(state, client_name()), "over the network", state.client_id


def client_name():
    """The name the server shows this panel by."""
    return "Display HAT panel on %s" % socket.gethostname().split(".")[0]


def default_state_path():
    """~/.config/bookpanel/panel.json."""
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "bookpanel", "panel.json")


def default_settings_path():
    """The server's settings for this user, where bookmanagerd keeps them
    (Free Pascal's GetAppConfigDir: ~/.config/bookmanagerd/)."""
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "bookmanagerd", "bookmanagerd.json")


def main():
    """The command line."""
    ap = argparse.ArgumentParser(description="bookmanagerd on a Pimoroni Display HAT Mini.")
    ap.add_argument("--adopt", nargs="?", const="", metavar="ADDRESS",
                    help="pair with a server on the network by its admin token (asked for); "
                         "ADDRESS: its address, else the one heard")
    ap.add_argument("--server", metavar="WHERE", help="local, auto (heard on the network) or an address (kept)")
    ap.add_argument("--settings", metavar="FILE", help="the server's settings file (local; kept)")
    ap.add_argument("--display", choices=["auto", "hat", "hyperpixel"],
                    help="auto (looked for - the default), or the one named, not looked for (kept)")
    ap.add_argument("--flip", choices=["on", "off"], help="the HAT turned the other way round (kept)")
    ap.add_argument("--rotate", type=int, choices=[90, 270], help="the HyperPixel's picture turned (kept; at "
                                                                   "first 90 - upside down: 270)")
    ap.add_argument("--touchrotate", choices=["same", "0", "90", "180", "270"],
                    help="the HyperPixel's touches turned (kept; same as --rotate at first)")
    ap.add_argument("--sleep", type=int, metavar="SECONDS", help="the screen off after that long untouched, "
                                                                 "0 never (kept; at first 120)")
    ap.add_argument("--led", choices=["on", "off"], help="the LED used (kept)")
    ap.add_argument("--forget", action="store_true", help="forget the pairing with the server")
    ap.add_argument("--check", action="store_true", help="ask the server once and say how it is")
    ap.add_argument("--state", metavar="FILE", help="the panel's own settings (default %s)" % default_state_path())
    ap.add_argument("--sim", nargs="?", const="/tmp/bookpanel.png", metavar="PNG",
                    help="no HAT: the screen to PNG, the keys a b x y (Y: Y held), q to quit")
    ap.add_argument("--sim-display", choices=["hat", "hyperpixel"], default="hat",
                    help="which display --sim stands for")
    ap.add_argument("--sim-script", metavar="STEPS", help=argparse.SUPPRESS)
    ap.add_argument("--sim-frames", metavar="FOLDER", help=argparse.SUPPRESS)
    ap.add_argument("--version", action="version", version="bookpanel " + VERSION)
    args = ap.parse_args()

    why = lc.self_test()
    if why:
        print("bookpanel: the link's hashes are wrong here (%s) - nothing is sent" % why, file=sys.stderr)
        return 2

    state = lc.PanelState(args.state or default_state_path())
    changed = False
    for name, value in (("server", args.server), ("settings", args.settings),
                        ("flip", None if args.flip is None else args.flip == "on"),
                        ("display", args.display), ("rotate", args.rotate),
                        ("touchrotate", args.touchrotate),
                        ("sleep", args.sleep), ("led", None if args.led is None else args.led == "on")):
        if value is not None:
            state.set(name, value)
            changed = True
    if args.forget:
        state.set("token", None)
        state.set("serverId", None)
        changed = True
        print("the pairing is forgotten here (the server keeps it until it is ended there)")
    if changed:
        state.save()
    opts = {"flip": bool(state.get("flip", False)), "sleep": int(state.get("sleep", 120)),
            "display": state.get("display") or "auto", "rotate": int(state.get("rotate", 90)),
            "touchrotate": state.get("touchrotate") or "same",
            "led": bool(state.get("led", True)), "buttons": state.get("buttons"),
            "settings": state.get("settings") or default_settings_path()}

    if args.adopt is not None:
        token = getpass.getpass("The server's admin token (bookmanagerd --admin-token shows it): ").strip()
        if not lc.is_nonce(token):
            print("that is not an admin token (32 hex digits)", file=sys.stderr)
            return 1
        if state.get("server") == "local" or not args.adopt and not state.get("server"):
            state.set("server", "auto")
        client = lc.RemoteClient(state, client_name())
        try:
            name = client.adopt(token, args.adopt or None)
        except lc.AdminError as e:
            print("not paired: %s" % e, file=sys.stderr)
            return 1
        print("paired with %s (%s) - the panel manages it now" % (name, client.where))
        return 0

    if args.check:
        client, kind, _ = make_client(state, opts)
        try:
            st = client.call("GET", "/admin/status")
        except lc.AdminError as e:
            print("%s: %s" % ("not paired" if isinstance(e, lc.NotPaired) else "not reached", e))
            return 1
        print("%s (%s) at %s, %s - %s books, %d paired, %d readers heard, pairing by the code %s" % (
            name_of(st), st.get("version"), client.where, kind, st.get("books"),
            len(st.get("paired") or []), len(st.get("readers") or []), "on" if st.get("codePairing") else "off"))
        return 0

    if args.sim is not None:
        script = args.sim_script.split(",") if args.sim_script else None
        hw = SimHardware(args.sim, script, args.sim_frames, args.sim_display)
        if script is None:
            print("bookpanel: the screen is in %s; keys a b x y (Y: Y held), q quits" % args.sim)
    else:
        try:
            hw = find_display(opts)
        except NoDisplay as e:
            print("bookpanel: display not found - neither a Display HAT Mini nor a HyperPixel 4 can be used "
                  "here:\n  " + str(e).replace("\n", "\n  "), file=sys.stderr)
            return EXIT_NO_DISPLAY
        except DisplayBusy as e:
            print("bookpanel: %s" % e, file=sys.stderr)
            return EXIT_DISPLAY_BUSY
        print("bookpanel %s: %s, the server %s" % (VERSION, hw.name, "on this computer" if make_client(
            state, opts)[1] == "on this computer" else "over the network"))
    panel = Panel(hw, state, opts)
    try:
        panel.loop()
    except KeyboardInterrupt:
        pass
    except DisplayBusy as e:
        print("bookpanel: %s" % e, file=sys.stderr)
        return EXIT_DISPLAY_BUSY
    finally:
        panel.close()
        if isinstance(hw, SimHardware):
            hw.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
