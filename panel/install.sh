#!/bin/sh
# install.sh - bookpanel on a Raspberry Pi with Pimoroni's Display HAT Mini
# or HyperPixel 4 (touch). Built here, with Free Pascal, from this folder.
#
#   sudo sh install.sh                 as you (sudo's user)
#   sudo sh install.sh --user NAME     as NAME - the server's user, when
#                                      bookmanagerd runs on this Pi too
#   sudo sh install.sh --uninstall
#   sudo FPC=/path/to/fpc sh install.sh   an fpc that is not on the PATH
#                                      (fpcupdeluxe's)
#
# What it does (for both displays: bookpanel looks for the one there at
# every start):
#   - apt: libfreetype-dev (fcl-image's FreeType links to it),
#     fonts-dejavu-core. Free Pascal itself is yours: the fpc that builds
#     bookmanagerd (with fcl-image - Debian's fp-units-fcl has it)
#   - fpc: ./bookpanel, built as the folder's owner, put in /usr/local/bin
#   - the HyperPixel 4's overlay in config.txt: its backlight made the
#     video group's (a udev rule), SPI left alone (the HyperPixel has its
#     pins); else SPI on (raspi-config) and dtoverlay=spi0-2cs,no_miso in
#     config.txt (GPIO 9, SPI0's MISO, is the HAT's D/C) - a reboot when
#     either was not there
#   - the user in the groups spi, gpio, video, render and input
#   - /etc/systemd/system/bookpanel.service, as the user, started with the
#     Pi and again when it fails - not when no display was found (3) or
#     another program has it (4: fpcReader on the HyperPixel)
#   - what the Python panel of deliveries 49 - 50 left (/opt/bookpanel)
#     taken away
#
# Then, when the server is on ANOTHER computer, pair the panel with it
# once, as the same user:  bookpanel --adopt
# (the admin token: bookmanagerd --admin-token on the server). When the
# server runs on this Pi as the same user, nothing more: the panel finds it.
set -e

UNIT=/etc/systemd/system/bookpanel.service
BIN=/usr/local/bin/bookpanel
HERE=$(cd "$(dirname "$0")" && pwd)
RUNAS=${SUDO_USER:-}

if [ "$(id -u)" != 0 ]; then
    echo "run it with sudo: sudo sh install.sh" >&2
    exit 1
fi

if [ "$1" = "--uninstall" ]; then
    systemctl disable --now bookpanel 2>/dev/null || true
    rm -f "$UNIT" "$BIN"
    systemctl daemon-reload
    echo "bookpanel removed (each user's ~/.config/bookpanel is left; so are the backlight's udev rule,"
    echo "/etc/udev/rules.d/90-backlight.rules - fpcReader's too - and the user's groups)"
    exit 0
fi
if [ "$1" = "--user" ] && [ -n "$2" ]; then
    RUNAS=$2
elif [ -n "$1" ]; then
    # (delivery 65: anything else was passed over, and "--uninstal" installed)
    echo "install.sh takes --user NAME or --uninstall, not: $*" >&2
    exit 1
fi
if [ -z "$RUNAS" ] || [ "$RUNAS" = root ]; then
    echo "name the user it runs as: sudo sh install.sh --user NAME" >&2
    exit 1
fi
if ! id "$RUNAS" >/dev/null 2>&1; then
    echo "there is no user $RUNAS" >&2
    exit 1
fi

echo "== packages"
apt-get update -qq
apt-get install -y -qq libfreetype-dev fonts-dejavu-core

echo "== building"
# built as the user who owns the folder (their PATH: their fpc), not as root
OWNER=$(stat -c %U "$HERE")
COMPILER=${FPC:-fpc}
if ! su -l "$OWNER" -c "command -v '$COMPILER'" >/dev/null 2>&1; then
    echo "no Free Pascal for $OWNER ('$COMPILER' is not found): install it (sudo apt install fpc), or" >&2
    echo "name yours: sudo FPC=/path/to/fpc sh install.sh" >&2
    exit 1
fi
su -l "$OWNER" -c "cd '$HERE' && mkdir -p lib && '$COMPILER' -O2 -Fu../common -Fu../admin -FUlib bookpanel.lpr"
install -m 755 "$HERE/bookpanel" "$BIN"

CONFIG=/boot/firmware/config.txt
[ -f "$CONFIG" ] || CONFIG=/boot/config.txt
HYPERPIXEL=""
if grep -Eq '^[[:space:]]*dtoverlay=vc4-kms-dpi-hyperpixel4([[:space:],:]|$)' "$CONFIG" 2>/dev/null; then
    HYPERPIXEL=yes
fi

REBOOT=""
if [ -n "$HYPERPIXEL" ]; then
    echo "== HyperPixel 4 (its overlay is in $CONFIG): the backlight to the video group"
    # fpcReader's rule, under fpcReader's name - written when it is not there
    # or is this very rule; a file of that name with something else in it is
    # somebody's own and is left as it is (delivery 65: it was written over)
    RULE='SUBSYSTEM=="backlight", RUN+="/bin/chgrp video /sys%p/brightness", RUN+="/bin/chmod g+w /sys%p/brightness"'
    RULES=/etc/udev/rules.d/90-backlight.rules
    if [ ! -e "$RULES" ] || [ "$(cat "$RULES")" = "$RULE" ]; then
        echo "$RULE" > "$RULES"
        udevadm trigger --subsystem-match=backlight 2>/dev/null || true
    else
        echo "($RULES is there with other rules in it: left as it is - the panel dims the backlight only" >&2
        echo " when the video group may write /sys/class/backlight/*/brightness)" >&2
    fi
else
    if command -v raspi-config >/dev/null 2>&1; then
        echo "== SPI (the Display HAT Mini)"
        if [ "$(raspi-config nonint get_spi)" != 0 ]; then
            raspi-config nonint do_spi 0
            REBOOT=yes
        fi
    else
        echo "(no raspi-config: turn SPI on yourself - dtparam=spi=on in config.txt)"
    fi
    # GPIO 9 is SPI0's MISO and the HAT's D/C: while SPI0 claims it the
    # kernel refuses it to bookpanel (error 22 - seen on the Zero 2 W,
    # delivery 67). The overlay keeps SPI0 and both chip selects without it.
    if grep -Eq '^[[:space:]]*dtoverlay=spi0-2cs([,:].*)?no_miso' "$CONFIG" 2>/dev/null; then
        :
    elif grep -Eq '^[[:space:]]*dtoverlay=spi0-2cs' "$CONFIG" 2>/dev/null; then
        echo "($CONFIG has a dtoverlay=spi0-2cs line of its own: add ,no_miso to it yourself, then a reboot -" >&2
        echo " the HAT needs GPIO 9, which SPI0 otherwise holds as its MISO)" >&2
    elif [ -f "$CONFIG" ]; then
        echo "== $CONFIG: dtoverlay=spi0-2cs,no_miso (GPIO 9 for the HAT's D/C, not SPI0's MISO)"
        printf '\n[all]\n# bookpanel: the Display HAT Mini wires GPIO 9 (SPI0 MISO) as its D/C\ndtoverlay=spi0-2cs,no_miso\n' >> "$CONFIG"
        REBOOT=yes
    else
        echo "(no config.txt found: add dtoverlay=spi0-2cs,no_miso to it yourself, then a reboot)" >&2
    fi
fi
for G in spi gpio video render input; do
    if getent group "$G" >/dev/null; then
        usermod -a -G "$G" "$RUNAS"
    fi
done

# the Python panel's venv and files (deliveries 49 - 50) - when that is what
# is there: a folder of that name without a Python venv in it is somebody
# else's and is left (delivery 65: it was removed whatever it held)
if [ -d /opt/bookpanel ]; then
    if [ -n "$(find /opt/bookpanel -maxdepth 3 -name pyvenv.cfg 2>/dev/null | head -n 1)" ]; then
        rm -rf /opt/bookpanel
    else
        echo "(/opt/bookpanel is there and is not the Python panel's - no venv in it: left as it is)" >&2
    fi
fi

echo "== the service"
cat > "$UNIT" <<EOF
[Unit]
Description=bookpanel - bookmanagerd on a Display HAT Mini or HyperPixel 4
After=network-online.target bookmanagerd.service
Wants=network-online.target

[Service]
User=$RUNAS
ExecStart=$BIN
Restart=on-failure
RestartSec=5
RestartPreventExitStatus=3 4

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable bookpanel >/dev/null
if [ -n "$REBOOT" ]; then
    echo "SPI or its overlay changed: it takes effect at the next start - sudo reboot, and the panel starts with the Pi"
else
    systemctl restart bookpanel || true
    sleep 3
    if systemctl is-active --quiet bookpanel; then
        echo "bookpanel runs (as $RUNAS): systemctl status bookpanel, journalctl -u bookpanel -f"
    else
        echo "bookpanel did not start - why: journalctl -u bookpanel -n 20"
    fi
fi
echo "Server on another computer? As $RUNAS, once:  bookpanel --adopt"
