#!/bin/sh
# Compiles a program of this repository for macOS up to the assembler (-s),
# on Linux: every name and type is checked, nothing is linked (there is no
# Apple linker here). What Claude's workspace does before a delivery that
# macOS runs (CLAUDE.md, "MACOS IS COMPILED THERE TOO").
#
# Needs (apt): fpc-3.2.2 fpc-source-3.2.2
#
#   tools/check-macos.sh WORKDIR [aarch64|x86_64] [server/bookmanagerd.lpr]
#
# WORKDIR holds Free Pascal's sources, the darwin RTL built for the CPU and
# (aarch64) a cross compiler built from the sources; made on the first run
# (some minutes), kept for the next. The program's messages are printed;
# compare them with a Linux build at the same verbosity (-vewh): only the
# difference is the Mac's. Exit status: the compiler's.
#
# How it works: the darwin RTL is built with -dFPC_USE_LIBC (system.pp from
# rtl/bsd with -Us, sysinit.pas alone, then the RTL units through a program
# that uses them), the packages from source without it (netdb would take
# cNetDB); never -B in the second pass - it would build the RTL again
# without the define.

set -e
WORK=${1:?usage: tools/check-macos.sh WORKDIR [aarch64|x86_64] [program]}
CPU=${2:-aarch64}
PROGRAM=${3:-server/bookmanagerd.lpr}
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC=/usr/share/fpcsrc/3.2.2
mkdir -p "$WORK"
WORK=$(cd "$WORK" && pwd)

# Free Pascal's sources, writable
if [ ! -d "$WORK/rtl" ]; then
  echo "copying Free Pascal's sources to $WORK"
  cp -r "$SRC/rtl" "$SRC/packages" "$SRC/compiler" "$WORK/"
fi

# the compiler for the CPU
case "$CPU" in
  x86_64)
    PPC=ppcx64
    ;;
  aarch64)
    PPC="$WORK/bin/ppca64"
    if [ ! -x "$PPC" ]; then
      echo "building an aarch64 cross compiler (once)"
      mkdir -p "$WORK/bin" "$WORK/compiler/msg"
      MSG=$(find /usr/lib -name errore.msg -path '*fpc*' | head -1)
      (cd "$WORK/compiler/utils" && fpc -FU"$WORK/bin" -o"$WORK/bin/msg2inc" msg2inc.pp > /dev/null)
      (cd "$WORK/compiler" && "$WORK/bin/msg2inc" "$MSG" msg msg > /dev/null)
      (cd "$WORK/compiler" && ppcx64 -Fuaarch64 -Fusystems -Fu. -Fiaarch64 -Fi. -Fimsg -FE"$WORK/bin" \
        -FU"$WORK/bin" -dAARCH64 -Sg -O1 -oppca64 pp.pas > "$WORK/bin/ppca64.log" 2>&1) \
        || { echo "the cross compiler did not build: $WORK/bin/ppca64.log" >&2; exit 1; }
    fi
    ;;
  *)
    echo "the CPU is aarch64 or x86_64" >&2
    exit 1
    ;;
esac

R="$WORK/rtl"
P="$WORK/packages"
UNITS="$WORK/units-$CPU"
INC="-Fi$R/inc -Fi$R/$CPU -Fi$R/unix -Fi$R/bsd -Fi$R/bsd/$CPU -Fi$R/darwin -Fi$R/darwin/$CPU"
INC="$INC -Fi$R/objpas/sysutils -Fi$R/objpas/classes -Fi$R/objpas"
RSRC="-Fu$R/darwin -Fu$R/bsd -Fu$R/unix -Fu$R/inc -Fu$R/objpas -Fu$R/$CPU -Fu$R/objpas/sysutils"
RSRC="$RSRC -Fu$R/objpas/classes -Fu$R/charmaps -Fu$P/rtl-extra/src/unix -Fi$P/rtl-extra/src/unix"
RSRC="$RSRC -Fi$P/rtl-extra/src/inc -Fi$P/rtl-extra/src/darwin -Fi$P/rtl-extra/src/bsd"

# the darwin RTL, with FPC_USE_LIBC (once)
if [ ! -f "$UNITS/.rtl-done" ]; then
  echo "building the darwin RTL for $CPU (once)"
  mkdir -p "$UNITS" "$WORK/rtlall"
  # shellcheck disable=SC2086
  (cd "$R/darwin" && "$PPC" -Tdarwin -dFPC_USE_LIBC -s -Us -Sg -n -Fi../inc -Fi../$CPU -Fi../unix -Fi../bsd \
    -Fi../bsd/$CPU -Fi../darwin/$CPU -FU"$UNITS" ../bsd/system.pp > /dev/null)
  # shellcheck disable=SC2086
  (cd "$R/darwin" && "$PPC" -Tdarwin -dFPC_USE_LIBC -s -n -FU"$UNITS" -Fu"$UNITS" -Fi../inc -Fi../$CPU \
    -Fi../unix -Fi../bsd -Fi../darwin/$CPU sysinit.pas > /dev/null)
  cat > "$WORK/rtlall/rtlall.pp" << 'EOF'
program rtlall;
uses cthreads, objc, objcbase, blockrtl, sockets, termio, errors, ctypes, baseunix, unixtype, unix, unixutil,
  sysctl, initc, dynlibs, dl, dos, sysutils, typinfo, classes, math, types, sysconst, rtlconsts, cwstring, unixcp,
  getopts, fgl, character;
begin
end.
EOF
  # shellcheck disable=SC2086
  (cd "$WORK/rtlall" && "$PPC" -Tdarwin -dFPC_USE_LIBC -s -n -FU"$UNITS" $INC $RSRC rtlall.pp > rtlall.log 2>&1) \
    || { echo "the darwin RTL did not build: $WORK/rtlall/rtlall.log" >&2; exit 1; }
  touch "$UNITS/.rtl-done"
fi

# the packages' source folders (built as needed, without FPC_USE_LIBC)
PSRC=""
# (Free Pascal's folder names hold no blanks)
# shellcheck disable=SC2044
for d in $(find "$P" -type d \( -name src -o -name inc -o -path '*/src/common' -o -path '*/src/unix' \
    -o -path '*/src/bsd' -o -path '*/src/darwin' -o -path '*/src/osx' -o -path '*/fcl-web/src/base' \)); do
  PSRC="$PSRC -Fu$d"
  INC="$INC -Fi$d"
done

# this repository's own units are always compiled again
for f in "$REPO"/common/*.pas "$REPO"/server/*.pas "$REPO"/server/*.lpr; do
  b=$(basename "$f")
  b=${b%.*}
  rm -f "$UNITS/$b.ppu" "$UNITS/$b.s" "$UNITS/$(echo "$b" | tr '[:upper:]' '[:lower:]').ppu"
done

cd "$REPO/$(dirname "$PROGRAM")"
# shellcheck disable=SC2086
"$PPC" -Tdarwin -s -n -vewh -FU"$UNITS" -Fu"$UNITS" -Fu../common $INC $PSRC "$(basename "$PROGRAM")" 2>&1 \
  | grep -E '^(u[A-Z][A-Za-z0-9]*\.pas|[a-z]+\.lpr)\(|Fatal|Error' || true
# shellcheck disable=SC2086
STATUS=$("$PPC" -Tdarwin -s -n -FU"$UNITS" -Fu"$UNITS" -Fu../common $INC $PSRC "$(basename "$PROGRAM")" \
  > /dev/null 2>&1; echo $?)
# what -s leaves beside the program
rm -f ppas.sh link*.res linkfiles*.res symbol_order.fpc
echo "macOS $CPU, $PROGRAM: compiler exit $STATUS"
exit "$STATUS"
