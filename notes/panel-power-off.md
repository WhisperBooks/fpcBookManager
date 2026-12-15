# The panel: Power off (and the one-press "Pairing by the code")

Written 2026-12-14 (delivery 75) from a ReaderWebOS session, for a later
session on this repository: nothing here is built. The owner 21:39:
"Panel needs a Power Off option"; 21:51: "There's be a whole lot of
Panel stuff tomorrow as the Pimoroni Presto arrives then ... Can you add
to fpcBookManager's repo a note about this so I can do that on another
session instead".

## 1. Why

A Pi with a panel (his Zero 2 W on the HyperPixel, the
Display HAT Mini) has no way to be shut down cleanly from the box
itself: pulling the plug is the only way, and a card written to at
that moment (the settings, the panel's own files - uPanelLink's
write-then-rename guards one file, not the card) can be left damaged.
Power off from the panel: the Pi stops cleanly, then the plug is pulled.

## 2. What was proposed (not yet agreed - the owner did not answer)

- A **Power off** row, LAST on the home screen (panel/uPanelUi.pas:
  THomeScreen - a new hk* key in THomeKeys and its row in the rows'
  case, beside hkLog).
- OK on it: a CONFIRMING screen - "Power off <the Pi's name>?", the text
  "Wait for the green light to stop before unplugging." - OK: power off,
  Back: cancel. TConfirmScreen takes a TPanelJob (a call to the server);
  power off is local, so it needs a local action - a variant of
  TConfirmScreen, or a job kind the panel runs itself.
- Confirmed: the screen says "Powering off - wait for the green light to
  stop before unplugging", then `sudo -n /usr/bin/systemctl poweroff`
  (logged first; its failure shown, as "the panel may not power off this
  Pi: run sudo sh install.sh again").
- PERMISSION: the panel runs as $RUNAS (install.sh's unit: User=$RUNAS),
  an ordinary user with no login session, so logind will not let it
  power off by itself. install.sh adds ONE sudoers file -
  /etc/sudoers.d/bookpanel, mode 0440, checked with `visudo -cf` before
  it is put in place:
  `$RUNAS ALL=(root) NOPASSWD: /usr/bin/systemctl poweroff`
  - nothing else. Each Pi: `sudo sh install.sh` again once. (A polkit
  rule for org.freedesktop.login1.power-off is the other way; sudoers is
  simpler and the same on every Raspberry Pi OS.)
- WHERE IT IS NOT: a panel in a WINDOW on a desktop (README "On a
  desktop") - that is somebody's computer, not the box; and a panel
  talking to a server on ANOTHER machine (README "Two ways to the
  server") powers off ITS OWN Pi only - the row says so if both can be.
- ASKED: a **Restart** row too (the same work again, `systemctl
  reboot`)? Not answered.

## 3. The one-press "Pairing by the code" (found the same evening)

The home screen's "Pairing by the code" row (hkCodePairing) flips
on / off with ONE OK - no confirming. One of the owner's Pis had it OFF on
2026-12-14 (21:18): his TV reader could not pair and showed the
server's 403. A stray press is the likely way. Wanted: a confirming
screen for turning it off ("Turn off pairing by the code? Readers then
pair through link.epubunum.com only"), or at least "off" shown
unmistakably (it is amber now).

## 4. The 403's words (owed already - ReaderWebOS's owed list)

server/uServer.pas DoPair and DoPairConfirm send, when
FSettings.CodePairing is off: "this BookManager has no screen and pairs
through link.epubunum.com only" - not so of a Pi with a panel, and a TV
reader cannot pair through the link site yet. Wanted: "pairing by the
code is switched off on this BookManager - turn on Pairing by the code
on its panel, Offer a 6-digit code in the admin program, or
bookmanagerd --code-pairing on". (ReaderWebOS zip 41 recognises the old
words and says this itself; a reader of before shows them as they are.)

## 5. Tomorrow: the Presto

The Pimoroni Presto comes 2026-12-15 (notes/kickstarter.md 14.7 - the
spike of 14.6 on it). The owner THINKS it is the only Pico he has with
an SD card slot ("I'd better go check upstairs"). (He had another, 2026-12-15
13:30: a Waveshare Pico-ResTouch-LCD-3.5 and a Pico Plus 2 W -
notes/kickstarter.md 14.8.) The Presto is not a
Pi: none of the above applies to it as written (no systemd, no sudo) -
a Presto box would power down by its own firmware, if at all.
