# A BookManager box for sale: Kickstarter

A DISCUSSION (the owner, 2026-12-11): a plug-in box - a Raspberry Pi
Zero 2 W, one of the two displays, a power supply and an SD card - for
people who do not want to build the project themselves. Its software
would be a ready-made Raspberry Pi OS Lite image with bookmanagerd and
bookpanel. It would be paid for by a Kickstarter campaign, and built with
a UK firm, SB Components (https://sb-components.co.uk/), who have run such
campaigns before.

Nothing here is decided and nothing is built. What exists today is said
to exist; everything else is "would". Nothing in it is legal advice:
the laws named in 8 need a proper reading before anything is sold.

## 1. The box as the owner described it

- In the box: a Pi Zero 2 W, a display (Pimoroni's Display HAT Mini with
  four buttons, or the HyperPixel 4 with touch), a power supply and an SD
  card.
- The software: an image made from Raspberry Pi OS Lite, with the server
  and the panel already in place and set up.
- The first start ("factory settings"): the owner of the box picks a WiFi
  network and types its password. Finding the networks by itself would
  help.
- After that, on every start: the server serves a Books folder made for
  it, and the panel shows on the display.
- It runs as an ordinary user, not as root.
- Books are put into it by a program made for sending books to a server,
  as the Delphi BookManager (epubunum) sends them to Creator today. Creator
  itself would gain the same: sending the books it made to the box.

## 2. What exists today

- bookmanagerd serves the EPUBs of its folders to every reader of the
  link (the Delphi readers, the Apple TV, the SHIELD, the Vega reader),
  advertises itself by UDP and Bonjour (Avahi), and pairs readers by a
  code or through the link site's account.
- bookpanel (deliveries 53 and 54) finds the HyperPixel 4, then the
  Display HAT Mini, then a desktop window, and exits 3 ("display not
  found") when there is none. It shows the library, the readers and their
  pairing, the 6-digit code of section 6a of the link, the log, and the
  server's state. It is a systemd service already (panel/install.sh).
- The admin program (Lazarus) manages the server from another computer.
- NOT THERE: any way to put a book into the server over the network.
  `/upload` and `/upload/check` answer 507 ("this bookmanagerd takes no
  files"), `/taken` says nothing was offered, and `/space` gives the
  first folder's free bytes with a reserve of 0 (notes/Admin-protocol.md;
  README's "Not built yet").
- NOT THERE: anything about WiFi, first starts, images or updates.
- NOT SEEN: the panel on the real HAT, the real HyperPixel, or a real
  desktop (delivery 54's notes).

## 3. Running with nobody logged in

Auto-login is not needed and would only be a weakness. The server and the
panel are both systemd services: they start at boot under the user named
in their unit, with nobody logged in, and the panel draws on the display
itself (SPI or DRM), not through a desktop.

- One user, say `bookbox`, with no password, no sudo and no SSH key; in
  the groups the panel needs (spi, gpio, video, render, input) and
  nothing else.
- Two units: bookmanagerd, then bookpanel (After= and Wants= the server).
  The panel's own exits 3 and 4 already stop its restarts
  (RestartPreventExitStatus).
- The one thing `bookbox` must also be allowed to do is change the WiFi:
  a NetworkManager polkit rule for that user, or a small root helper
  that takes a network name and a password and nothing else.
- SSH off in the shipped image. A support mode that turns it on (from the
  panel, with a password made for that box) is a choice to make, not a
  default.

## 4. The first start: WiFi

Choosing a network from a list works on both displays. Typing a password
does not: four buttons make it miserable. Three ways, which can be
combined:

1. THE PHONE (the usual answer, best for the HAT): with no WiFi known, the
   box makes its own hotspot; the phone joins it and a captive portal
   lists the networks the box can see and takes the password. Ready-made:
   balena's WiFi Connect (on NetworkManager; used by Anthias on Pi OS
   Lite), Comitup, sdm's captive portal; or `nmcli dev wifi hotspot` with
   a small page of our own. The panel would show the hotspot's name and
   password, and a QR code that joins it in one scan - the "auto-discovery"
   the owner asked for. The hotspot's password must be made for each box
   (8), not one for all.
2. THE HYPERPIXEL: an on-screen keyboard in the panel, over a list from
   `nmcli dev wifi list`. Needs a keyboard screen and the root helper of 3.
3. BEFORE THE FIRST START (for the technical buyer): Raspberry Pi OS has
   cloud-init (and Netplan): WiFi written into the boot partition before
   the card goes in.

Pitfalls:

- THE ZERO 2 W HAS 2.4 GHZ ONLY. A network that is 5 GHz only, or a mesh
  that steers devices to 5 GHz, will not be seen. This will be the first
  support question; say it on the box and in the campaign.
- WPA3-only networks, hidden networks, captive portals of hotels, and
  enterprise (802.1X) networks: either supported, or said not to be.
- The WiFi country must be set before the radio may send. From the
  buyer's choice, or from the country the box is sold to.
- A WAY BACK: a router changed or a box given away. "Forget WiFi" in the
  panel, and a reset that needs no network - two buttons held at power-on
  (the HAT), or a corner held (the HyperPixel) - back to the first start.
  Whether a reset also forgets pairings and books is a choice (likely:
  WiFi only; a second, longer hold for everything).
- No clock: the Zero has no real-time clock. The time comes from the
  network, and the link site's TLS needs it.

## 5. Putting books into the box

The owner's answer: a program "like the Delphi BookManager", made for
sending books to a server - and the same feature in Creator.

### 5.1 What already exists (epubunum)

- The Delphi BookManager's Creator tab sends books, audio and pictures to
  EpubBuilder (Creator): drop them on the window, and each goes to the
  Books, Audio or Covers folder. One file at a time, books first. Each is
  `POST /upload/check`, then `POST /upload` with the file as the body and
  the headers `X-Link-Upload`, `X-Link-Kind` (book), `X-Link-Name`,
  `X-Link-Dir`, `X-Link-Size` and `X-Link-Batch`. The receiver writes a
  `.part`, names it when whole, never writes past `X-Link-Size`, keeps a
  reserve free and answers 507 with why when it will not take a file. A
  file it has already (same name and size) is not sent again.
- BookManager sends books to Android readers the same way (epubunum's
  notes/Link-protocol.md, section 8).
- Link 2's rule for an upload: the body goes to the `.part` before the
  call is whole, so the session is looked at first and the proof is
  checked when the call has come; a refused upload is not kept.
- So the sending side exists. What is missing is a RECEIVER in
  bookmanagerd.

### 5.2 What bookmanagerd would need

- `/upload/check` and `/upload`, as the protocol has them, into the first
  Books folder (or one named for uploads), sub folders kept from
  `X-Link-Dir`, the `.part` deleted when a call does not end whole.
- WHO MAY SEND: today a reader's pairing may read only (`/books`,
  `/book`, `/slice`, `/space`, `/taken`, `/bye`). Uploads need a pairing
  that may write: the admin role, or a new role between the two ("library":
  may add books, may not manage the server). Which one is the owner's
  choice; a new role is a change to the link, so epubunum's
  notes/Link-protocol.md first (CLAUDE.md's rule).
- `/space` with a real reserve, so a full SD card does not stop the
  system (the logs, the settings).
- Removing and renaming books from the sending program - not in the
  protocol today.
- The panel showing it: "Receiving 2 of 5", and the library count
  changing when it ends.
- Audio: the Delphi BookManager sends audio and pictures too. bookmanagerd
  serves EPUBs only (an audiobook is in the EPUB, as Creator makes it).
  Either the box takes books only (507 for the rest, as an Apple TV does),
  or it gets Audio and Covers folders - a later choice.

### 5.3 The sending program

- The Delphi BookManager already has the transfer, the queue, the drag
  and drop, the space check and the pairing by code; for this it would
  need to find BookManager servers (it finds EpubBuilders today; the box
  advertises as a BookManager), pair with one, and send to it. A tab of
  its own ("To library") or a small program of its own made from the same
  units - the owner's call. It lives in epubunum, built by Delphi; nothing
  of it comes into this repository.
- Windows and macOS both matter for buyers. The Delphi BookManager is
  Windows today (Bonjour through Windows' own DNS-SD).
- Pairing it: the box shows a 6-digit code on its panel, typed in the
  program - the panel already shows section 6a's code. Or through the
  link site's account, as the admin program pairs.

### 5.4 Creator

- Creator makes read-along books; today the Delphi BookManager fetches
  them ("Books Made") into a folder on its own computer.
- The new feature: Creator sends a finished book to a BookManager server
  it is paired with - one by one when made, or a list ticked. The same
  calls as 5.1, with Creator as the sender. Creator is epubunum's (paid DLC
  on Steam, planned), so this is epubunum's work.
- Size: a read-along book carries its audio; hundreds of MB to over a GB
  each. 2.4 GHz WiFi on a Zero moves a few MB/s at best, so a book can
  take minutes. Resuming a broken upload is not in the protocol today.

### 5.5 Books carried in: one volume a PC sees (the owner, 2026-12-12)

The owner, 20:23: "One proposal was a read only file system with
partitions ... A partition could be e.g. exFat and that would be the
books folder. A user could then load their books on any pc." 20:28: "if
we roll-our-own image then the system volume could be hidden with only
the exFat visible. The user could then even format a drive without
issues seeing only the montable part". 20:34: "It's only necessary to
guard from newbie mistakes. If you know what SD Card Association's
Formatter is you should know what to expect (it can be mentioned in
instructions anyway) If thre user only sees what we want them to see
and they're safe to format it that's good anough"

WHY IT IS WANTED, beside 5.2's upload: the Zero's WiFi moves about 2.5
MB/s (download-while-playing.md 1) - a 1.2 GB book is 8 minutes, a
library of a hundred an afternoon and a night; and a book copied on a
PC and carried over is WHOLE when the server first sees it
(books-not-whole.md: the same day's failed SFTP).

THE LINE DRAWN (the owner's): the image guards against the ordinary
mistake - what a newcomer sees and may format is the books volume, and
formatting it harms nothing else. A tool that takes the whole card (the
SD Association's formatter, a disk utility with the DEVICE chosen, a
camera) wipes the box, and the instructions say so in one line: "use
the computer's own Format on the drive you see".

THE CARD, then:

| Partition | What | A PC |
|---|---|---|
| boot | FAT - the Zero has no boot EEPROM: its ROM wants bootcode.bin and the firmware on a FAT file system of the card | MUST NOT SHOW - the experiment below |
| system (two, with A/B updates - 8) | read-only (6) | not mounted: no PC reads its file system |
| state | small, writable, journaled: bookmanagerd's settings (the tokens - never on a volume a PC reads, and exFAT has no owners or modes), the panel's, the logs kept | not mounted |
| BOOKS | exFAT (files past 4 GB; Windows, macOS and Linux all write it), all the rest of the card | THE ONE DRIVE SEEN |

- THE LICENCE (2026-12-15, 14.8.4): exFAT on this box is the Linux
  kernel's driver (exfatprogs to make and check it), which Microsoft
  says is covered under the GPLv2 - the box's exFAT stands on that. Any
  exFAT code of our own, or in a firmware (the Pico model), would need
  Microsoft's licence: never.
- Mounted READ-ONLY by the box while only a PC writes it: exFAT has no
  journal, and what is never written here cannot be broken by the power
  being pulled here. If 5.2's uploads also land on it, it is mounted for
  writing while one runs and checked at the start (exfatprogs' fsck) -
  or uploads get a second, journaled book folder on the state side: to
  decide with 5.2.
- MADE AT THE FIRST START to fill whatever card is in the box (no tool
  is known to grow an exFAT volume in place - to check), not shipped in
  the image.
- FOUND BY ITS PLACE ON THE CARD (its partition number), never by its
  label or the file system's id: a Format on a PC makes both anew.
- What comes back after a Format may be another file system than exFAT
  (what Windows and macOS offer first for such a volume: to see in the
  experiment). One the box reads is served; one it does not: the panel
  says "The books drive cannot be read here" and offers to make it exFAT
  again (asked twice - it empties it).
- A card pulled before the PC has finished leaves part of a book:
  books-not-whole.md's proposal A is the net under this too.
- macOS leaves its dot files (`._Name.epub`, `.Spotlight-V100`,
  `.fseventsd`) and Windows a `System Volume Information` folder: the
  dot rule (build 29) passes the first, the second holds no .epub.

THE EXPERIMENT (a spare card, Raspberry Pi OS Lite, a Zero 2 W, a
Windows PC and a Mac - nothing here is to be trusted before it):

1. As Pi OS makes the card (an MBR: boot FAT, root ext4) with an exFAT
   partition added: what do Windows 11's Explorer and the Mac's Finder
   show - the boot volume, the exFAT, a question to format anything?
   This is the mistake to be designed away, seen once.
2. HIDING THE BOOT PARTITION - candidates, each tried for "the Zero
   still boots" AND "neither PC shows it":
   a. MBR, the boot FAT given a type a PC passes over (the "hidden FAT"
      types): does the ROM go by the type or by finding FAT?
   b. GPT, the boot FAT typed EFI System, or a basic data partition
      with Microsoft's attributes "hidden" (bit 62: "hidden and will
      not be mounted") and "no drive letter" (bit 63) - which Microsoft
      defines for the basic data type only; the books volume a plain
      basic data partition; the others Linux's own type. DOES THE ZERO
      2 W's ROM READ A GPT AT ALL? If not: a hybrid MBR for the ROM
      with the GPT for the PCs - only if both PCs then go by the GPT.
   c. The books volume as the card's FIRST partition (an older Windows
      mounts only the first of a removable card - as remembered, to
      check): does the ROM find a boot FAT that is not the first?
3. With the layout that passes: Format the one drive seen, on Windows
   and on the Mac, each with what it offers first - the Zero still
   boots, the box finds the volume by its place, serves from it or says
   it cannot read it.
4. What a Mac's Disk Utility shows a newcomer (its volumes-only view is
   the default, as remembered): can the DEVICE be erased by mistake
   from there?

IF NO LAYOUT HIDES THE BOOT PARTITION and still boots, the same end by
another way - the system card stays in the box:
- THE BOX AS A USB DRIVE: the Zero's USB port is its SoC's own
  controller and can be a device (Raspberry Pi's "Using OTG mode on
  Raspberry Pi SBCs"); Linux's mass storage gadget gives a PC ONE disk
  backed by a file or a partition. Plugged into a PC the box shows the
  books volume and nothing else exists for that PC - whatever it does,
  even to the whole "disk", stays inside it. Serving stops while it is
  plugged in (two writers of one volume is how it is destroyed): the
  panel says "Connected to a computer". The PC's port powers the Zero.
- A USB STICK as the books folder (6 has it): the user's own, exFAT as
  bought; the Zero's one port and an adapter.
- THE PICO MODEL (14) has it for nothing: its firmware is in flash, the
  whole card is the books.

## 6. Storage and power

What kills consumer Pi boxes most: SD cards corrupted by the power being
pulled, and worn out by writing.

- The system read-only (Raspberry Pi OS's overlay file system), logs in
  memory. bookmanagerd's and the panel's settings already go to a new
  file and are renamed (a pull at the wrong moment keeps the old file).
- Books and settings on a partition of their own, made to fill the card
  at the first start - or on a USB drive (the Zero has one USB port, OTG
  through an adapter). 5.5 (2026-12-12): books and settings APART - the
  books an exFAT volume a PC can take, the settings where no PC reads
  them.
- Cards made for endurance, and a size that holds a real library:
  read-along books are large (5.4).
- A power supply that is good and certified (micro USB on the Zero 2 W).
  Low voltage also corrupts cards.

## 7. The image

- rpi-image-gen (Raspberry Pi's, BSD-3) builds images for products from
  Pi OS / Debian packages, and writes a software bill of materials with
  each image - which 8 needs. pi-gen (stage 2 is Lite) is the older way.
- In it: bookmanagerd and bookpanel built for aarch64 (the Pi 5 built
  both, delivery 53), the units of 3, the WiFi setup of 4, the overlay of
  6, a Books folder, fonts-dejavu-core and libfreetype (the panel's two
  needs).
- MADE FOR EACH BOX at the first start, never in the image: bookmanagerd's
  install id and keys, the hotspot's password, any support password.
  Twenty thousand boxes from one image must not share a secret.
- GPL: Linux and much of Pi OS are GPL; selling them needs the source
  offered (a written offer, or the sources published with each image).
- The names: "Raspberry Pi" on the box or in the campaign only as
  Raspberry Pi allows - ask them.

## 8. Security, updates and the law

Two laws reach a box sold in the UK and the EU. In outline:

- UK - the PSTI Act and its 2023 Regulations, in force since 29 April
  2024: no universal default passwords (unique to each product, or set by
  its user); a published way to report security issues; a published
  minimum period of security updates, shown before the buyer pays. A
  statement of compliance goes with the product. The campaign page would
  need the support period too.
- EU - the Cyber Resilience Act: reporting of actively exploited
  vulnerabilities and severe incidents from 11 September 2026 (an early
  warning within 24 hours of knowing), the whole Act from 11 December
  2027 for products placed on the market from then: security by design,
  vulnerability handling for the support period, technical documentation
  kept for at least ten years, CE marking.
- Who is "the manufacturer" is the first question for SB Components (9):
  the one that markets the product under its name carries these duties.

What the box itself needs for them:

- No password the same on every box (7). The admin token is made by the
  box and shown once (`--admin-token`); a box has no command line for the
  buyer, so the panel would need "let the admin program take charge" -
  showing a code, as for readers - or the account route only.
- UPDATES THAT CANNOT BRICK A BOX: a read-only system does not take
  `apt upgrade`. Image updates with two system partitions (A/B), switched
  only when the new one has started and the panel has drawn, back to the
  old one otherwise. Debian's security updates come through it, as do
  bookmanagerd's and the panel's.
- A support period that can be kept: Raspberry Pi OS's own releases, the
  Zero 2 W's life (9), and the time to make and test each image.
- An address for reporting security issues, and a process behind it.
- Nothing encrypted on the network today (link 2 proves and signs, but
  does not encrypt: Link-protocol.md says so). Fine for books at home; to
  be said plainly, not discovered.

## 9. The hardware

- THE ZERO 2 W: in production until at least January 2030 (Raspberry Pi's
  product page; an older listing said January 2028). Its radio has modular
  certification, which saves most of a product's radio testing. Raspberry
  Pi runs an integrator programme (Global Market Access) for testing,
  certification and labelling.
- THE BOX STILL NEEDS ITS OWN WORK: EMC and safety tests, UKCA and CE
  marks, the power supply's own certificates, the box's labels.
- THE DISPLAYS are Pimoroni's, with no published production promise. For
  hundreds of boxes, ask Pimoroni about volume and lifetime - or let SB
  Components make a display board of their own (they make LCD HATs).
  bookpanel finds its display by what it sees (the HyperPixel's device
  tree and touch; the HAT's SPI and its tearing signal): a different
  display means a third driver in uPanelHw, and its own way to be found.
- ONE MODEL OR TWO: the HAT (cheap, small, four buttons) and the
  HyperPixel (touch, 800 x 480, room for a keyboard). Two models double
  the testing and the stock. The campaign could offer both as tiers, or
  choose one.
- A case that leaves room for the display's ribbon or header, the buttons,
  the power socket, and air for the Zero.

## 10. Kickstarter

- RULES: Kickstarter requires hardware and product design projects to
  show a working prototype, and does not allow photorealistic renderings.
  So: the box working, filmed - first start, WiFi chosen, a book sent from
  the Delphi BookManager, read on a phone and on the Apple TV. The panel
  must be seen working on real hardware first (2).
- A CAMPAIGN NEEDS: a goal that pays for the first run (parts, cases,
  tests and certificates of 9, packing, postage), the platform's and
  payment fees, VAT, and a margin for what goes wrong; tiers (the box with
  the HAT, with the HyperPixel; the image alone for builders, free or
  cheap); a delivery date with room in it; updates to backers; and the
  support afterwards.
- THE SOFTWARE STAYS USEFUL WITHOUT THE BOX: the image for people who
  build their own is the project's existing audience, and a reason to back
  it.
- WHAT THE BACKER GETS WITHOUT ANYTHING ELSE: a box with books needs
  books, and readers. The campaign must say which readers exist and on
  which devices (the Delphi readers, the Apple TV, Android TV, Vega), and
  that the sending program is Windows today.

## 11. SB Components

A UK company, founded in 2012, that began with cases for single board
computers and now offers hardware and PCB design, mould design, and
product development from the start. Raspberry Pi have named them an
approved design partner (Tom's Hardware, on the Pico 2G board).

Their Kickstarter record, as reported:

- LapPi (2018), a Raspberry Pi laptop kit, funded; LapPi 2.0 (December
  2022), funded.
- PiArm (2019), a six-axis robot arm, funded; PiMecha, a humanoid robot
  (goal 25,000 GBP).
- StackyPi (2022), an RP2040 board in the Zero's shape; the Pico 2G
  expansion, funded within 30 minutes; a UPS HAT; LoRa boards; a 1.28-inch
  touch LCD HAT (goal 3,000 GBP); PiPocket (a Compute Module 4 behind a
  screen).

Their campaigns are mostly their OWN products for makers. A box of ours,
for people who are not makers, is a different arrangement. To settle with
them:

1. Whose campaign: theirs (their account, their backers, their name), or
   ours with them as the maker. Which decides who is the manufacturer
   under 8 - and who answers the backers.
2. What they make: the case, the assembly, a display board of their own
   (9), the power supply, the SD cards written and tested.
3. Testing each box in the factory: a factory mode of bookpanel (the
   display found, every button or the touch, the WiFi seen, the server
   answering - `--check` is half of it), then back to factory settings.
4. The software: who owns and maintains the image and its updates, for the
   support period of 8. The repository has no licence file today - which
   licence the server and the panel are under needs deciding before a
   company builds on them.
5. Money: the price of each unit, the smallest run, lead times, a share of
   the campaign or a price per box, warranty and returns.
6. Support: who answers "it does not see my WiFi" (4).

## 12. Questions for the owner

1. One model or two (the HAT, the HyperPixel)?
2. WiFi at the first start: the phone's captive portal, the panel's own
   keyboard (HyperPixel), or both?
3. Who may upload: the admin role, or a new "library" role (a link change
   - epubunum first)?
4. Books only, or audio and covers too (5.2)?
5. The sending program: a tab of the Delphi BookManager, or a program of
   its own? macOS too?
6. Storage: the SD card only, or a USB drive? And (5.5) the books as
   the one volume a PC sees: by the card carried to the PC, by the box
   plugged into it as a USB drive, or both? Uploads (5.2) onto that same
   volume, or a second folder?
7. The licence of this repository's software.
8. Whose campaign: SB Components' or ours?
9. A Pico model (14): later or never; and if later, which display - the
   Display Pack 2.0 (the HAT's twin), a ResTouch board, or Presto (one
   ordered: 14.7)?

## 13. An order of work, if it goes ahead

1. The panel seen on the real HAT and HyperPixel (the open item of 53/54).
2. `/upload` in bookmanagerd, and the Delphi BookManager sending to it -
   the box is useless without books. epubunum's protocol note first.
3. The first start: the hotspot, the portal, the panel's QR code, the
   reset.
4. The image: rpi-image-gen, the overlay, the units, secrets made at the
   first start. Before it: 5.5's experiment (which card layout hides
   the boot partition and still boots) - an evening with a spare card.
5. Updates (A/B), and the published support period and reporting address.
6. A prototype in a case, filmed - then SB Components, then the campaign.

## 14. A Pico 2 W box (a later, cheaper model)

The owner's question (12:29): a Pico 2 W with an SD card and a display,
one core drawing and the other serving. Then (12:40): there are other
small displays for it.

### 14.1 The verdict

Possible for a box of the HAT's kind (a small screen and buttons, or a
small touch screen). Not for the HyperPixel. And it is a NEW PROGRAM, not
a port: there is no Linux, so nothing of bookmanagerd or bookpanel runs
on it. Best as a second, cheaper model after the Zero box (13).

### 14.2 The board

- Raspberry Pi Pico 2 W: RP2350, two Cortex-M33 (or Hazard3 RISC-V) cores
  at 150 MHz, 520 KB of SRAM, 4 MB of flash, 2.4 GHz WiFi 4 and Bluetooth
  5.2 (CYW43439). About $7. Its radio has modular certification in the
  US. The chip has a SHA-256 accelerator (link 2's proofs), secure boot,
  and flash partitions in its boot ROM (updates that fall back, as 8
  wants).
- Pimoroni Pico Plus 2 W: the same in the Pico's shape, but the RP2350B
  with 8 MB of PSRAM and 16 MB of flash (RM2 radio, USB-C). About GBP 17.
  The PSRAM removes most of 14.4's limits - the better board for this.
- Two cores: core 1 the display, the buttons or touch; core 0 the WiFi
  (cyw43 + lwIP), HTTP, the SD card. The RP2350 has two SPI buses, so the
  display and the SD card need not share one.

### 14.3 The displays

All plug onto the Pico's headers (or are the whole device). Sizes as the
makers give them.

| Display | Screen | Input | SD slot | Notes |
|---|---|---|---|---|
| Pimoroni Pico Display Pack 2.0 | 2.0", 320 x 240 IPS (ST7789) | 4 buttons, RGB LED | no | The Display HAT Mini's twin: the panel's HAT screens carry over as designs. A 2.8" pack exists too. |
| Waveshare Pico-LCD-2 | 2.0", 320 x 240 IPS (ST7789VW) | - | no | The same size of screen. |
| Waveshare Pico-LCD-1.3 | 1.3", 240 x 240 IPS (ST7789) | joystick + 4 buttons | no | Small; a joystick is easier than four buttons for lists. |
| Waveshare Pico-LCD-1.14 | 1.14", 240 x 135 IPS | - | no | Too small for a library list. |
| Waveshare Pico-ResTouch-LCD-2.8 | 2.8", 320 x 240 IPS | resistive touch (XPT2046) | yes | Display, touch and SD in one board. |
| Waveshare Pico-ResTouch-LCD-3.5 | 3.5", 480 x 320 IPS (ILI9488) | resistive touch (XPT2046) | yes (SDIO pins) | The biggest that plugs onto a Pico; about GBP 20. The owner has one, and a Pico Plus 2 W (14.8). |
| Pimoroni Presto (whole device) | 4", 480 x 480 IPS | capacitive touch | yes | RP2350B, 8 MB PSRAM, 16 MB flash, RM2 WiFi, in an aluminium stand, USB-C. A finished box already. |
| Waveshare RP2350-Touch-LCD-3.5 (whole device) | 3.5" IPS | capacitive touch (FT6336) | yes (TF) | Has an RTC chip. WiFi NOT seen in its listing - to check. |

What follows from them:

- A board WITH an SD slot (the ResTouch boards, Presto) means no SD
  breakout and no extra wiring: display + Pico + card is the whole box.
- 320 x 240 boards reuse the HAT's layout (as designs - the code is new).
  480 x 320 and 480 x 480 need a layout of their own: the HyperPixel's
  800 x 480 does not shrink to them well.
- Touch means WiFi set-up (4) could have an on-screen keyboard, as the
  HyperPixel could. Resistive touch (the ResTouch boards) needs a press,
  and calibrating; capacitive (Presto) is what buyers expect.
- PRESTO IS THE INTERESTING ONE: a finished, cased product with touch,
  SD, WiFi and PSRAM. For a prototype, and maybe for a first run, it
  needs no hardware made at all - only firmware. Selling it re-flashed
  under our name raises 8's and 9's questions (who is the manufacturer;
  Pimoroni's agreement; their certificates), so ask Pimoroni. ONE IS
  ORDERED (14.7) - and its screen is not like the others (14.7.1).

### 14.4 Where it gets tight

- RAM: 520 KB in all on the Pico 2 W. One 320 x 240 frame (RGB565) is
  150 KB; 480 x 320 is 300 KB; 480 x 480 is 450 KB. Without PSRAM, draw
  in strips. Add lwIP's buffers, TLS to the link site (tens of KB), and
  several readers at once. The library list kept on the card, not in RAM.
  With PSRAM (Pico Plus 2 W, Presto) most of this goes away.
- Speed: a Pico W's WiFi has been measured at about 10 Mbps (an Arduino
  test) - about 1 MB/s; SD by SPI is of the same order (SDIO, as the
  ResTouch 3.5 wires it, faster). Streaming a book's audio (/slice) is
  fine; copying a read-along book of several hundred MB takes minutes, and
  an upload from Creator (5.4) as long.
- No HyperPixel: an 800 x 480 frame is about 750 KB, and the HyperPixel
  is a DPI display for a Pi's header, not a Pico's.
- FAT on the card: an upload written when the power is pulled can damage
  the file system (FatFs keeps no journal). Write to a .part, rename, and
  check the card at start.
- Same WiFi limits as the Zero: 2.4 GHz only (4). The first start would
  be the phone's captive portal: the Pico SDK can be a hotspot with a
  DHCP server.

### 14.5 The software

- DECIDED (the owner 2026-12-15 14:09 - 14:16): C/C++ on Raspberry Pi's
  Pico SDK, in a repository of its own - WhisperBooks/PicoPanel (its
  delivery 01: the spike's timing tests, notes/spike.md,
  notes/toolchain.md). MicroPython for throwaway measurements only.
- Free Pascal: the owner says it does support the Pico (written here
  before: "experimental, nothing solid found for the RP2350" - that was
  wrong to leave as it stood). Not chosen all the same: the WiFi's stack
  (cyw43 + lwIP with its mDNS responder + mbedTLS) and FatFs are the
  Pico SDK's, in C, and the boards' drivers (Pimoroni's Presto, the
  ResTouch's demo, the PIO SD drivers) are C and C++ - in Pascal each
  wants bindings or a port. A second code base, in another language, to
  keep in step with the link; fpcBookManager's linktest vectors are the
  check that both agree. This repository's rule ("nothing beyond what
  comes with FPC"; no C++ for the panel) is for this repository.
- To write anew: the HTTP server (/info, /books, /book, /slice, /space,
  /pair, /pair/confirm, /pair/ticket, /upload, the /admin/ calls), link 2
  (proofs, signed calls, sessions), the pairing store in flash, the UDP
  announcements and mDNS, the link site's calls over TLS, the book list
  (EPUBs on the card), the screens, WiFi set-up, updates.
- What it gains as a product: firmware in flash and only books on the
  card - nothing to corrupt but the books, a start in about a second, low
  power, a tiny attack surface, and one image to update and keep patched.
  8's duties are much lighter than with a whole Raspberry Pi OS.

### 14.6 A spike before deciding

A day or two, on a Pico Plus 2 W (or Presto) with a card: serve `/info`,
`/books` and `/book` (link 1 is enough to measure), announce by UDP, and
time a large book to a real reader. That answers the two real questions -
speed, and memory with several readers - before anything else. On the
Presto there is a third (14.7.1): whether its screen stays smooth while a
book goes out.

### 14.7 The Presto (ordered by the owner, 2026-12-11)

The owner has ordered a Pimoroni Presto, so the spike of 14.6 will be on
it.

#### 14.7.1 Its screen is fed all the time

- The other displays of 14.3 are SPI panels with their own memory (as the
  Display HAT Mini): written when something changes, then left alone.
  The Presto's is an ST7701 RGB panel: the RP2350 itself must send it
  every pixel of every frame, all the time, by PIO and DMA - as a Pi
  feeds the HyperPixel, but with no GPU to do it.
- Pimoroni's driver keeps a whole frame in the chip's own RAM (480 x 480
  x 2 bytes is 450 KB of its 520 KB). A community driver (ST7701Cached,
  Andrew Capon's) keeps the frame in PSRAM and only 2,880 bytes of it in
  the chip's RAM.
- Either way the screen takes memory bandwidth and DMA without a pause,
  and WiFi (the RM2 module by SPI and PIO) and the SD card share them.
  The split of 14.2 still holds (core 1 the screen and touch, core 0 the
  network and the card), but the cores are not all that is shared.
- So the screen must not be redrawn needlessly: the panel's screens
  change seldom, and a book being sent changes nothing on them but a
  count.

#### 14.7.2 What the spike must answer on it

1. SPEED: a large book from the card to a reader over WiFi, timed - with
   the screen running, not only with it off. Compare with the Zero 2 W
   sending the same book.
2. MEMORY: several readers at once (a list, a book, audio slices), the
   frame in PSRAM, lwIP's buffers in the chip's RAM - what is left.
3. THE SCREEN: smooth (no tearing, no stalls) while a book goes out; and
   touch still answered.
4. DOWNLOADING WHILE PLAYING (notes/download-while-playing.md, the
   owner 2026-12-12): a /slice playing while 1 MB blocks of the same book
   (`/book` with offset and length) go out on a second connection - does
   the audio stall? The firmware must interleave the two, not send one
   after the other (that note's section 8).

#### 14.7.3 How

- FIRST, ON THE DAY IT COMES (an hour): it arrives with MicroPython and
  Pimoroni's examples. A few lines - WiFi up, the card mounted, a socket
  serving one file - timed with `curl` from the Pi 5, the screen off and
  then drawing. A throwaway measurement only, not product code: it
  answers question 1 roughly before any toolchain is installed.
- THEN, THE REAL SPIKE: the Pico SDK, from Pimoroni's Presto boilerplate
  (C++); the board's drivers (the ST7701, the touch, the card) are in
  their pimoroni-pico library, not in the boilerplate itself. Serve
  `/info`, `/books` and `/book` (link 1), announce by UDP, and let a real
  reader (the Boox) list and fetch a book - questions 1 to 3 properly.
- Its language is the firmware's own choice (14.5): this repository's
  rules (Free Pascal only; no Python or C++ for the panel) are for this
  repository, and the firmware would be a repository of its own.

#### 14.7.4 Its WiFi: the CYW43439 (in Raspberry Pi's RM2 module)

THE RADIO - entry level:

- 2.4 GHz only, 802.11b/g/n: no 5 GHz (the Zero's limit too - 4).
- One stream (1 x 1), 20 MHz channels. The family is rated up to 96 Mbps
  of PHY rate, but that top rate is Infineon's 256-QAM ("TurboQAM"),
  which most routers do not speak; plain 802.11n gives less.
- One antenna, shared with Bluetooth: Bluetooth off while books are
  served.

THE REAL LIMIT - the wire between it and the RP2350:

- The chip can do 4-bit SDIO (200 Mbps raw), but Pico-style boards
  (Pico W, Pico 2 W, Pico Plus 2 W, Presto) wire it as gSPI: HALF-DUPLEX,
  ONE DATA LINE (both ways in turn, and the chip's interrupt on it too),
  driven by a PIO state machine.
- The chip's gSPI clock is at most 50 MHz. The Pico SDK runs it at about
  37.5 MHz on an RP2350; the RM2 module needs slower - one driver
  (embassy's cyw43-pio) uses 25 MHz for the RM2 on an RP2350.
- So about 25 Mbit/s raw at best, before the chip's own commands and the
  packets' overhead - and the RP2350 runs the network stack (lwIP)
  itself. The Pico W's measured ~10 Mbps (14.4) fits: EXPECT ABOUT 1 - 2
  MB/s.
- The Zero 2 W's radio is also 2.4 GHz, one stream - but on SDIO, with
  Linux behind it: several times faster for the same book.

WHAT IT MEANS FOR BOOKS (at 1 - 2 MB/s):

| What | Size | Time |
|---|---|---|
| An ordinary EPUB | a few MB | seconds |
| A read-along book (audio in it) | 300 MB | about 3 - 5 minutes |
| An upload from Creator (5.4) | the same | the same |
| A book's audio streamed (/slice) | - | no trouble: a small part of it |

WHAT THE SPIKE MUST ALSO TRY:

- Range in its stand: the antenna is on the board, in an aluminium
  stand. The signal measured where the box will sit, not on the desk
  beside the router.
- Speed with the screen running: the screen's DMA (14.7.1) and the gSPI's
  PIO share the chip - the copy timed with the screen still and while it
  draws.
- Whether the RM2 takes a faster clock than 25 MHz on this board (an
  overclock: tried, never shipped unless it holds for hours).

#### 14.7.5 "Turbo Mode" (the owner's idea, 17:00)

THE IDEA: when heavy traffic is due (a book being downloaded), the screen
says it is entering "Turbo Mode" and switches off, freeing the second
core to help; when it is done, back to "Display Mode".

WHAT HOLDS AND WHAT DOES NOT:

- TWO CORES CANNOT SHARE ONE DOWNLOAD. The limit is the one half-duplex
  wire to the WiFi chip (14.7.4): one transfer on it at a time, whichever
  core starts it. lwIP is made to run on one core (the Pico SDK keeps it
  on one), and a TCP stream to a reader is one ordered sequence. Two cores
  "downloading" would queue for the same wire.
- THE SCREEN OFF FREES THE BUS - likely the real gain. The panel is fed
  every pixel of every frame (14.7.1); that DMA and PSRAM traffic
  competes with the gSPI's PIO and with the SD card. Stopped, they have
  the chip to themselves. And core 1, if it drove the screen, is free.
- THE SECOND CORE PAYS OFF BY OVERLAPPING THE CARD AND THE NETWORK. Alone,
  one core alternates: read a piece from the card, send it, read the next
  - card and WiFi each idle half the time. With core 1 reading the next
  piece into a second buffer while core 0 sends the one before, both run
  at once: the speed of the slower of the two, not their alternation. If
  both are about 1.5 MB/s, that is near twice as fast.
- So Turbo Mode, made: the screen off, core 1 reading ahead from the
  card, core 0 sending.

MAKING IT FRIENDLY:

- A few seconds' notice before the screen goes dark - "Sending <title> -
  screen resting" - so dark is not taken for broken.
- The Presto's seven RGB LEDs (on its back, for ambient light) show
  progress while the screen is off: a slow sweep, or filling.
- A touch wakes the screen (some speed given back); the end of the
  transfer returns it to Display Mode by itself.
- A middle way, if the driver allows: a lower refresh rate, or half the
  resolution with pixels doubled, while a book goes out - less bus taken,
  and a small book never darkens the screen at all.
- Only for large transfers (a read-along book), not for an EPUB of a few
  MB that is gone in seconds.

THE SPIKE DECIDES (with 14.7.2): one large book timed four ways -

1. the screen on;
2. the screen on, slower refresh (or half resolution);
3. the screen off;
4. the screen off, core 1 reading ahead.

If 3 and 4 are not clearly faster than 1, Turbo Mode is not worth its
dark screen.

#### 14.7.6 What it would mean for the product

- If the numbers are good, the Presto is a whole Pico model with nothing
  made: a cased box with touch, SD, WiFi and a USB-C supply. Its 480 x
  480 square screen wants a layout of its own (the HyperPixel's 800 x 480
  does not fit; the HAT's 320 x 240 at 1.5 times nearly does).
- Selling Prestos with our firmware is still Pimoroni's to agree to
  (14.3), and 8's manufacturer question goes with it.

### 14.8 The ResTouch 3.5 on the Pico Plus 2 W (the owner has both)

The owner, 2026-12-15: 13:26 would the Waveshare Pico-ResTouch-LCD-3.5
do for a Pico panel + server; 13:30 "I have a Pimoroni Pico Plus 2 W as
well as one of these upstairs"; 13:34 two 128 GB SD cards come this
evening, and the Presto any time now. So the spike has two boards, not
one.

CORRECTED 2026-12-15 16:32: the board on the ResTouch was a Pico Plus 2
WITHOUT WiFi ("it's not a W") - what follows of "the Plus 2 W on the
ResTouch" holds for a W board put on it (a Pico 2 WH comes 12-16; a Plus
2 W, without headers, was timed on USB alone). THE FIRST NUMBERS, the same
day (PicoPanel notes/spike.md 4): a Pico in C 1.5 - 1.6 MB/s by the
router (the Presto 1.60, the Plus 2 W 1.45) - two-thirds of the Zero 2
W's 2.47 in the same spot; MicroPython a third of C; a desk by a laptop
and two monitors cut the bare board to a sixth. The spike goes on in
PicoPanel.

#### 14.8.1 The board (Waveshare's wiki page)

| What | Pico GPIO |
|---|---|
| LCD | DC 8, CS 9, CLK 10, backlight 13, RST 15 |
| Touch (XPT2046) | CS 16, IRQ 17 |
| SD card (wired for SDIO) | CLK 5, CMD 18, D0 - D3 19 - 22 (D3 is CS in SPI mode) |

- The LCD is an ILI9488 behind a "parallel port to serial chip": written
  over SPI, RGB565, 60 MHz the fastest Waveshare tested. NO READING BACK
  (no MISO for the LCD is listed) - fine for a firmware that knows its
  board (the HAT's tearing-signal look of bookpanel is not needed).
- LCD and touch share one SPI bus. Waveshare's page says SPI0; GPIO 10 -
  12 are SPI1's pins on the RP2350 - to see in their demo. The XPT2046
  wants about 2 MHz, the LCD up to 60: the clock changes for every look
  at the touch.
- THE CARD NEEDS PIO. The RP2350 has no SDIO block, and GPIO 5 is no
  hardware SPI clock pin, so neither the chip's SPI nor an SDIO peripheral
  can drive it: a PIO SDIO driver (e.g. carlk3's
  no-OS-FatFS-SD-SDIO-SPI-RPi-Pico, whose pins are set by the program -
  to check it takes these). 4-bit SDIO at the cards' default 25 MHz is
  12.5 MB/s - many times the WiFi (14.7.4). In MicroPython the card is
  SoftSPI only, and slow.
- 5 V in. The Pico plugs into a female header on its back: the Plus 2 W
  needs male pins soldered on, its USB end where the board's outline
  says.
- Waveshare's FAQ: "the Pico W can't run this display" - its MicroPython
  firmware leaves too little memory. Not this board's case (14.8.2).

#### 14.8.2 Why it fits the Pico Plus 2 W

- The Plus 2 W's edge pins are the Pico's; the RP2350B's extra pins are
  on pads inside the headers. Its PSRAM (chip select GPIO 47), the radio's
  power (GPIO 23) and the BOOT button (GPIO 45) are none of the edge pins
  the ResTouch takes (5, 8 - 22). No clash.
- 8 MB of PSRAM: a whole 480 x 320 frame (300 KB) kept there, drawn in
  it, and only what changed sent to the screen. 14.4's tight RAM does
  not apply.
- Current Plus 2 W stock is A2 silicon with erratum RP2350-E9 (Pimoroni:
  inputs pulled low may want external pull-downs). The touch IRQ (GPIO
  17) is driven low by the XPT2046 itself - expected fine; if touches
  stick, poll the XPT2046 instead of the IRQ.

#### 14.8.3 Against the Presto: the same chip, another screen

- The Plus 2 W and the Presto have the same RP2350B, the same RM2 radio,
  the same 8 MB of PSRAM and 16 MB of flash. THE ONE DIFFERENCE IS THE
  SCREEN: the Presto's ST7701 is fed every pixel of every frame
  (14.7.1); the ResTouch's keeps its own picture and is written only
  when something changes.
- So the same book from the same card, timed on both, says what the
  Presto's screen costs - 14.7.5's question answered without darkening
  a screen. ResTouch about as fast as the Presto with its screen off:
  the Presto's screen is the cost, and Turbo Mode (or a slower refresh)
  is worth it there.
- Range: the Plus 2 W sits behind a board much bigger than itself, its
  RM2 at one end. Measured where the box would sit, as the Presto in its
  stand (14.7.4).
- What the ResTouch lacks beside the Presto: a case, capacitive touch
  (resistive wants a press and calibrating - Waveshare's demo calibrates
  each of four directions), the Presto's LEDs. What it has: about GBP 20
  + the Plus 2 W's about GBP 17, parts anyone can buy, and a screen that
  takes nothing from the network.
- 480 x 320 wants a layout of its own (14.3): the HAT's screens at 4/3
  are 427 x 320, too little left at the sides for the drawn buttons -
  touched rows and a drawn Back instead.

#### 14.8.4 The two 128 GB cards (come 2026-12-15 evening)

- 128 GB is SDXC, which comes formatted exFAT. Waveshare's demo wants FAT.
  FatFs can do exFAT (FF_FS_EXFAT, with long names); MicroPython's FAT
  driver is believed built without it - to check. FOR THE SPIKE: FAT32
  the whole card, on the Pi 5 (`sudo mkfs.vfat -F 32 -n BOOKS
  /dev/sdX1` - the card's partition, checked with lsblk first); Windows's
  own Format will not make FAT32 above 32 GB. FAT32's 4 GB file limit is
  no limit for books (the largest seen: 842 MB, download-while-playing.md
  1).
- ANSWERED (the owner 2026-12-15 14:36, from Wikipedia: Microsoft says
  "a license is required in order to implement exFAT and use it in a
  product or device"): Microsoft's licensing pages agree - exFAT is
  "Microsoft-patented", licensed to over 100 companies (or through
  SEGGER, Paragon, Tuxera); the free way is the Linux kernel's own
  driver (kernel 5.7 on, "covered under the GPLv2 license"). A Pico
  firmware is not Linux: NO exFAT IN IT - FAT32 only (PicoPanel's
  CLAUDE.md). FAT32 takes a 128 GB card (FatFs formats it; Windows's own
  Format does not above 32 GB); its 4 GB file limit is no limit for
  books.
- SDXC cards take SPI mode as well as SDIO.
- One card each (ResTouch and Presto), the same books copied onto both
  from the Pi 5 (rsync - books-not-whole.md); or one card moved between
  them, for the fairest timing.

#### 14.8.5 The order

MOVED: PicoPanel's notes/spike.md 3 is the order now, and its results
are kept there. As it was given here:

1. THE PRESTO, the day it comes: MicroPython, as 14.7.3 - a large file
   served from PSRAM (not the card), timed with curl from the Pi 5,
   screen still, then drawing.
2. THE PLUS 2 W ALONE (no ResTouch): Pimoroni's MicroPython, the same
   file from PSRAM - the WiFi with no screen at all, the baseline. From
   PSRAM because a card by SoftSPI would time SoftSPI, not the WiFi.
3. THE PLUS 2 W ON THE RESTOUCH: Waveshare's C demo (written for an
   RP2040 Pico) built with `PICO_BOARD=pimoroni_pico_plus2_w_rp2350` -
   screen, touch and the card seen working; small fixes expected.
4. THE REAL SPIKE in C (14.6, 14.7.3): the card by PIO SDIO, /info,
   /books, /book (link 1), announced by UDP, a real reader (the Boox) -
   the same book from the same card on both boards.

## Sources

- The card's partitions (5.5): Raspberry Pi's boot folder page (the boot
  files on the card's first partition, FAT, "can be read on Windows,
  macOS, and Linux devices") - https://github.com/naushir/documentation/blob/master/configuration/boot_folder.md
  (a copy of Raspberry Pi's documentation); the Zero 2 W has no boot
  EEPROM and its ROM looks for a FAT file system (a community report,
  NOT Raspberry Pi's): https://pi-a-day.pages.dev/site/pizero2-report.md;
  Microsoft's GPT attributes (hidden, no drive letter - "used only with
  the basic data partition type"):
  https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-vds/559ba138-03c0-4d1d-8650-e531a78ea17c
  and https://learn.microsoft.com/windows-hardware/manufacture/desktop/windows-and-gpt-faq;
  Raspberry Pi's "Using OTG mode on Raspberry Pi SBCs" (the Zeros "the
  most OTG-friendly"):
  https://pip-assets.raspberrypi.com/categories/685-app-notes-guides-whitepapers/documents/RP-009276-WP-1-Using%20OTG%20mode%20on%20Raspberry%20Pi%20SBCs.pdf;
  Linux's mass storage gadget: https://www.kernel.org/doc/html/latest/usb/mass-storage.html

- Raspberry Pi Zero 2 W (production until at least January 2030):
  https://www.raspberrypi.com/products/raspberry-pi-zero-2-w/
- rpi-image-gen: https://github.com/raspberrypi/rpi-image-gen
- balena WiFi Connect: https://github.com/balena-os/wifi-connect
- Comitup: https://github.com/davesteele/comitup
- UK PSTI regime: https://www.gov.uk/guidance/regulations-consumer-connectable-product-security
  and https://www.gov.uk/government/publications/the-uk-product-security-and-telecommunications-infrastructure-product-security-regime
- The 2023 Regulations, Schedule 1:
  https://www.legislation.gov.uk/uksi/2023/1007/schedule/1/made
- EU Cyber Resilience Act: https://digital-strategy.ec.europa.eu/en/policies/cyber-resilience-act
  and the Commission's news of 11 September 2026:
  https://commission.europa.eu/news-and-media/news/safer-and-more-secure-digital-products-2026-09-11_en
- CRA reporting (24 hours):
  https://www.steptoe.com/en/news-publications/international-compliance-blog/eu-cyber-resilience-acts-new-vulnerability-and-incident-reporting-requirements-for-products-with-digital-elements-entered-into-force.html
- Kickstarter's hardware rules:
  https://help.kickstarter.com/en-us/articles/16236428-what-are-the-rules-for-hardware-and-product-design-projects
- SB Components: https://sb-components.co.uk/
- Their campaigns: https://www.engineering.com/?p=25870 (LapPi),
  https://www.engineering.com/piarm-gives-six-axis-functionality-to-diy-robotic-arm/,
  https://www.recantha.co.uk/blog/?p=18795 (PiMecha),
  https://www.cnx-software.com/2022/01/25/raspberry-pi-rp2040-board-with-raspberry-pi-zero-form-factor/ (StackyPi),
  https://www.tomshardware.com/news/raspberry-pi-pico-2g-expansion,
  https://liliputing.com/lappi-2-0-raspberry-pi-based-laptop-hits-kickstarter-crowdfunding/,
  https://www.electronics-lab.com/news/sb-components-launches-a-1-28-inch-touch-lcd-hat-for-your-raspberry-pi/,
  https://www.tomshardware.com/news/pipocket-crowdfunder-hides-raspberry-pi-behind-your-screen
- Raspberry Pi Pico 2 W: https://www.raspberrypi.com/products/raspberry-pi-pico-2/?variant=pico-2-w
  and https://www.tomshardware.com/raspberry-pi/raspberry-pi-pico-2-w-review
- Pimoroni Pico Plus 2 W: https://shop.pimoroni.com/products/pimoroni-pico-plus-2-w
- Pimoroni Pico Display Pack 2.0: https://shop.pimoroni.com/products/pico-display-pack-2-0
- Waveshare's Pico displays (the selection table on each page):
  https://www.waveshare.com/pico-lcd-1.3.htm,
  https://www.waveshare.com/wiki/Pico-ResTouch-LCD-2.8,
  https://www.waveshare.com/wiki/Pico-ResTouch-LCD-3.5
- The ResTouch 3.5's pins, its LCD's "parallel port to serial chip", 60 MHz,
  the Pico W FAQ: https://www.waveshare.com/wiki/Pico-ResTouch-LCD-3.5
  (14.8); its price, $19.99: https://www.waveshare.com/pico-restouch-lcd-3.5.htm
- The Pico Plus 2 W's pins (PSRAM CS 47, radio power 23, BOOT 45):
  https://nuttx.apache.org/docs/latest/platforms/arm/rp23xx/boards/pimoroni-pico-plus-2-w/index.html;
  erratum RP2350-E9 on its A2 stock: https://shop.pimoroni.com/products/pimoroni-pico-plus-2-w
- Waveshare RP2350-Touch-LCD-3.5: https://www.waveshare.com/product/rp2350-touch-lcd-3.5.htm
- Pimoroni Presto: https://shop.pimoroni.com/products/presto and
  https://www.cnx-software.com/2025/04/14/pimoroni-presto-raspberry-pi-rp2350-4-inch-wireless-desktop-touch-display/
- Pico W throughput (about 10 Mbps, Arduino): https://nexp.tistory.com/3901
- The Presto's ST7701 drivers (a whole frame in RAM; the cached one, 2,880
  bytes): https://github.com/AndrewCapon/presto-cached-examples
- Presto for C++: https://github.com/pimoroni/presto-boilerplate and
  https://github.com/pimoroni/pimoroni-pico (its drivers); MicroPython
  pre-loaded: https://shop.pimoroni.com/products/presto
- Where the Presto's C/C++ support is (a user's find):
  https://forums.pimoroni.com/t/presto-c-c-libraries/28487
- The Presto's seven RGB LEDs (ambient lighting): the CNX Software article
  above.
- CYW43439 (2.4 GHz b/g/n, one antenna shared with Bluetooth, SDIO and
  gSPI): https://www.farnell.com/datasheets/3758304.pdf; its family's
  96 Mbps PHY figure: https://www.infineon.com/cms/en/product/wireless-connectivity/airoc-wi-fi-plus-bluetooth-combos/cyw43438/
- gSPI by PIO on the RP2350 boards:
  https://nuttx.apache.org/docs/latest/platforms/arm/rp23xx/boards/pimoroni-pico-plus-2-w/index.html;
  its 50 MHz limit: https://github.com/adafruit/circuitpython/pull/9826;
  the clocks (37.5 MHz; the RM2's 25 MHz): https://docs.embassy.dev/cyw43-pio
- epubunum (the Delphi BookManager, Creator, the link):
  https://github.com/WhisperBooks/Epubunum - demos/BookManager/README.md,
  notes/Link-protocol.md sections 5, 8 and 12.
