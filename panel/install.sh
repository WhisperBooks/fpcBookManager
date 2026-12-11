#!/bin/sh
# install.sh - bookpanel on a Raspberry Pi with Pimoroni's Display HAT Mini
# or HyperPixel 4 (touch).
#
#   sudo sh install.sh                 as you (sudo's user)
#   sudo sh install.sh --user NAME     as NAME - the server's user, when
#                                      bookmanagerd runs on this Pi too
#   sudo sh install.sh --uninstall
#
# What it does (for both displays: bookpanel looks for the one there at
# every start):
#   - apt: python3-venv, python3-dev and gcc (spidev is built here),
#     fonts-dejavu-core, python3-pygame (the HyperPixel: Debian's SDL2,
#     which draws by KMS/DRM)
#   - the HyperPixel 4's overlay in config.txt: its backlight made the
#     video group's (a udev rule), SPI left alone (the HyperPixel has its
#     pins); else SPI on (raspi-config) - a reboot when it was off
#   - the user in the groups spi, gpio, video, render and input
#   - the program to /opt/bookpanel, Pimoroni's st7789 module and Pillow
#     in /opt/bookpanel/venv (with the system's packages: pygame), the
#     command /usr/local/bin/bookpanel
#   - /etc/systemd/system/bookpanel.service, as the user, started with the
#     Pi and again when it fails - not when no display was found (3) or
#     another program has it (4: fpcReader on the HyperPixel)
#
# Then, when the server is on ANOTHER computer, pair the panel with it
# once, as the same user:  bookpanel --adopt
# (the admin token: bookmanagerd --admin-token on the server). When the
# server runs on this Pi as the same user, nothing more: the panel finds it.
set -e

DEST=/opt/bookpanel
UNIT=/etc/systemd/system/bookpanel.service
HERE=$(cd "$(dirname "$0")" && pwd)
RUNAS=${SUDO_USER:-}

if [ "$(id -u)" != 0 ]; then
    echo "run it with sudo: sudo sh install.sh" >&2
    exit 1
fi

if [ "$1" = "--uninstall" ]; then
    systemctl disable --now bookpanel 2>/dev/null || true
    rm -f "$UNIT" /usr/local/bin/bookpanel
    systemctl daemon-reload
    rm -rf "$DEST"
    echo "bookpanel removed (each user's ~/.config/bookpanel is left)"
    exit 0
fi
if [ "$1" = "--user" ] && [ -n "$2" ]; then
    RUNAS=$2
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
apt-get install -y -qq python3-venv python3-dev gcc fonts-dejavu-core python3-pygame

CONFIG=/boot/firmware/config.txt
[ -f "$CONFIG" ] || CONFIG=/boot/config.txt
HYPERPIXEL=""
if grep -Eq '^[[:space:]]*dtoverlay=vc4-kms-dpi-hyperpixel4([[:space:],:]|$)' "$CONFIG" 2>/dev/null; then
    HYPERPIXEL=yes
fi

REBOOT=""
if [ -n "$HYPERPIXEL" ]; then
    echo "== HyperPixel 4 (its overlay is in $CONFIG): the backlight to the video group"
    echo 'SUBSYSTEM=="backlight", RUN+="/bin/chgrp video /sys%p/brightness", RUN+="/bin/chmod g+w /sys%p/brightness"' \
        > /etc/udev/rules.d/90-backlight.rules
    udevadm trigger --subsystem-match=backlight 2>/dev/null || true
elif command -v raspi-config >/dev/null 2>&1; then
    echo "== SPI (the Display HAT Mini)"
    if [ "$(raspi-config nonint get_spi)" != 0 ]; then
        raspi-config nonint do_spi 0
        REBOOT=yes
    fi
else
    echo "(no raspi-config: turn SPI on yourself - dtparam=spi=on in config.txt)"
fi
for G in spi gpio video render input; do
    if getent group "$G" >/dev/null; then
        usermod -a -G "$G" "$RUNAS"
    fi
done

echo "== the program"
mkdir -p "$DEST"
cp "$HERE/bookpanel.py" "$HERE/linkclient.py" "$DEST/"
# with the system's packages (pygame); one made by delivery 49 without
# them is made again
if [ -f "$DEST/venv/pyvenv.cfg" ] && ! grep -q 'include-system-site-packages = true' "$DEST/venv/pyvenv.cfg"; then
    rm -rf "$DEST/venv"
fi
if [ ! -x "$DEST/venv/bin/python" ]; then
    python3 -m venv --system-site-packages "$DEST/venv"
fi
"$DEST/venv/bin/pip" install -q --upgrade pip
"$DEST/venv/bin/pip" install -q st7789 pillow
cat > /usr/local/bin/bookpanel <<EOF
#!/bin/sh
exec $DEST/venv/bin/python $DEST/bookpanel.py "\$@"
EOF
chmod 755 /usr/local/bin/bookpanel

echo "== the service"
cat > "$UNIT" <<EOF
[Unit]
Description=bookpanel - bookmanagerd on a Display HAT Mini
After=network-online.target bookmanagerd.service
Wants=network-online.target

[Service]
User=$RUNAS
ExecStart=$DEST/venv/bin/python $DEST/bookpanel.py
Restart=on-failure
RestartSec=5
RestartPreventExitStatus=3 4
Environment=PYTHONUNBUFFERED=1

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable bookpanel >/dev/null
if [ -n "$REBOOT" ]; then
    echo "SPI was off: it is on from the next start - sudo reboot, and the panel starts with the Pi"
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
