#!/bin/sh
# Builds bookmanagerd on a Mac and signs it with a code-signing identity of
# your own, then restarts the service when it is installed.
#
# Why: macOS keeps Full Disk Access and the local network question's answer
# for a PROGRAM, and a program signed only by the linker (ad hoc) is a new
# one at every build with changed code - it asked again (delivery 45, seen),
# and with nobody logged in nobody can answer: books are then listed but not
# opened ("Operation not permitted"). Signed by the same identity under the
# same name, it is the same program build after build.
#
# The identity: BOOKMANAGER_SIGN if set, else the first "Apple Development"
# one in your keychain (Xcode makes it), else the first "BookManager
# Signing" (a certificate of your own: Keychain Access > Certificate
# Assistant > Create a Certificate, Identity Type "Self Signed Root",
# Certificate Type "Code Signing"). `security find-identity -v -p
# codesigning` lists them.
#
# Use, in server/:   ./build-mac.sh        (extra arguments go to fpc, e.g. -B)

set -e
cd "$(dirname "$0")"

fpc -Fu../common bookmanagerd.lpr "$@"

ID="${BOOKMANAGER_SIGN:-}"
if [ -z "$ID" ]; then
  ID=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ { print $2; exit }')
fi
if [ -z "$ID" ]; then
  ID=$(security find-identity -v -p codesigning | awk -F'"' '/BookManager Signing/ { print $2; exit }')
fi
if [ -z "$ID" ]; then
  echo "build-mac.sh: no code-signing identity found - built, NOT signed (see the head of this file)" >&2
  exit 1
fi

# over ssh the login keychain (the key) is locked: codesign then says only
# "errSecInternalComponent" (seen, 2026-12-08) - unlock it (the login
# password) and try once more
sign() {
  codesign --force --sign "$ID" --identifier com.epubunum.bookmanagerd bookmanagerd
}
if ! sign; then
  echo "build-mac.sh: not signed - over ssh the keychain is locked: your login password unlocks it" >&2
  security unlock-keychain "$HOME/Library/Keychains/login.keychain-db"
  sign
fi
echo "signed by: $ID"
# what macOS goes by from now on: the identity and the name, not the file
codesign --display --requirements - bookmanagerd 2>&1 | grep designated || true

if [ -f /Library/LaunchDaemons/com.epubunum.bookmanagerd.plist ]; then
  echo "restarting the service (sudo)"
  sudo launchctl kickstart -k system/com.epubunum.bookmanagerd
fi
