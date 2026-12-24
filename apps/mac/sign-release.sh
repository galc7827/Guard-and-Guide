#!/bin/bash
#
# Guard & Guide for Mac, for a release: signs the Mac installer and the app in it with the Developer ID, has
# Apple notarize both, staples the tickets and zips the installer. Runs on the build Mac;
# tools\qac-build\release-mac.ps1 copies the installer there, starts this in an ssh session and fetches the zip.
#
#   bash sign-release.sh "<Install Guard & Guide.app>" <out.zip>
#
# The installer app is the one tools\qac-build\build.ps1 puts together (the prebuilt Guard & Guide
# app is inside it, in Contents/Resources/qac/mac/bin). Both apps are signed, the inner one first,
# with the hardened runtime and a secure timestamp, as notarizing requires, and the entitlements in
# QAC.entitlements (beside this script, or QAC_ENTITLEMENTS): their scripts send Apple Events.
#
# Needs, on this Mac:
#   - a "Developer ID Application" certificate in the login keychain (QAC_MAC_SIGN_ID picks one by
#     its SHA-1 when there are several);
#   - a notarytool keychain profile (QAC_NOTARY_PROFILE names it; when it is not set, qac-notary
#     if it works, else the keychain's only one; when it holds none, this offers to make one,
#     and notarytool itself asks for the Apple ID and an app-specific password).
# No password is passed or stored here: the login keychain is locked in an ssh session, so macOS
# asks for this Mac's login password on this terminal, once.

set -euo pipefail
INST="${1:?usage: sign-release.sh <installer app> <out.zip>}"
OUTZIP="${2:?usage: sign-release.sh <installer app> <out.zip>}"
INNER="$INST/Contents/Resources/qac/mac/bin/Guard & Guide.app"
[ -d "$INST/Contents/MacOS" ] || { echo "No installer app at: $INST" >&2; exit 1; }
[ -d "$INNER/Contents/MacOS" ] || { echo "The installer has no Guard & Guide app inside: $INNER" >&2; exit 1; }
WORK="$(cd "$(dirname "$OUTZIP")" && pwd)"
OUTZIP="$WORK/$(basename "$OUTZIP")"
KC="$HOME/Library/Keychains/login.keychain-db"
ENT="${QAC_ENTITLEMENTS:-$(cd "$(dirname "$0")" && pwd)/QAC.entitlements}"
[ -f "$ENT" ] || { echo "No entitlements file at: $ENT" >&2; exit 1; }
plutil -lint "$ENT" > /dev/null || { echo "The entitlements file is not a valid plist: $ENT" >&2; exit 1; }

echo "Unlocking this Mac's keychain for signing. Type the Mac's login password (nothing shows as you type):"
security unlock-keychain "$KC"

# --- the Developer ID ---------------------------------------------------------------------------
ID="${QAC_MAC_SIGN_ID:-}"
if [ -z "$ID" ]; then
  IDS="$(security find-identity -v -p codesigning "$KC" | sed -n 's/^ *[0-9][0-9]*) \([0-9A-F]\{40\}\) "Developer ID Application: .*"$/\1/p')"
  if [ "$(printf '%s\n' "$IDS" | grep -c .)" != 1 ]; then
    echo "Found $(printf '%s\n' "$IDS" | grep -c .) Developer ID Application certificates. Set QAC_MAC_SIGN_ID to the SHA-1 of the one to use:" >&2
    security find-identity -v -p codesigning "$KC" >&2
    exit 1
  fi
  ID="$IDS"
fi
NAME="$(security find-identity -v -p codesigning "$KC" | grep -F "$ID" | sed -n 's/.*"\(.*\)"$/\1/p' | head -n 1 || true)"
case "$NAME" in
  "Developer ID Application: "*) ;;
  *) echo "The certificate $ID is not a valid Developer ID Application certificate." >&2; exit 1 ;;
esac
TEAM="$(printf '%s' "$NAME" | sed -n 's/.*(\([A-Z0-9]\{10\}\))$/\1/p')"
echo "Signing with $NAME"

# --- the notary profile -------------------------------------------------------------------------
PROFILE="${QAC_NOTARY_PROFILE:-}"
# qac-notary, the profile this script makes, is tried by name first: newer macOS keeps notarytool's
# profiles where the security tool cannot list them.
if [ -z "$PROFILE" ] && xcrun notarytool history --keychain-profile qac-notary > /dev/null 2>&1; then
  PROFILE="qac-notary"
fi
if [ -z "$PROFILE" ]; then
  # notarytool keeps each profile as a keychain item named after it; only the names are read here
  PROFILES="$(security dump-keychain "$KC" 2>/dev/null | sed -n 's/.*"acct"<blob>="com\.apple\.gke\.notary\.tool\.saved-creds\.\(.*\)"$/\1/p' | sort -u)"
  case "$(printf '%s\n' "$PROFILES" | grep -c .)" in
    1) PROFILE="$PROFILES" ;;
    0)
      echo "This Mac has no notarytool profile yet. Make one now? notarytool will ask for your Apple ID"
      printf '%s' "and an app-specific password (account.apple.com). [y/N] "
      read -r yes
      case "$yes" in y|Y|yes|YES) ;; *) echo "Stopped: nothing was signed." >&2; exit 1 ;; esac
      PROFILE="qac-notary"
      xcrun notarytool store-credentials "$PROFILE" --team-id "$TEAM"
      ;;
    *)
      echo "This Mac has several notarytool profiles; set QAC_NOTARY_PROFILE to one of them:" >&2
      printf '  %s\n' $PROFILES >&2
      exit 1
      ;;
  esac
fi
echo "Notarizing with the profile $PROFILE"

# --- sign, notarize, staple: inner app first ----------------------------------------------------
# A copy made on Windows has no permissions (its folders are closed to all but their owner) and may carry
# Finder or download marks: every account on a Mac must be able to open the app, the programs and
# scripts must be able to run, and stray extended attributes make codesign refuse.
chmod -R u=rwX,go=rX "$INST"
chmod 755 "$INST"/Contents/MacOS/* "$INNER"/Contents/MacOS/*
find "$INST" -type f -name '*.sh' -exec chmod 755 {} +
xattr -cr "$INST"
SIGN=(codesign --force --timestamp --options runtime --entitlements "$ENT" --sign "$ID")
# notarize APP: sends it to Apple, waits for the answer and staples the ticket to it.
notarize() {
  SUBMIT="$WORK/notarize.zip"
  rm -f "$SUBMIT"
  ditto -c -k --keepParent "$1" "$SUBMIT"
  echo "Sent to Apple to be notarized (this takes a few minutes): $(basename "$1")"
  RESULT="$(xcrun notarytool submit "$SUBMIT" --keychain-profile "$PROFILE" --wait --output-format json)" || {
    echo "notarytool submit failed: $RESULT" >&2; exit 1; }
  rm -f "$SUBMIT"
  STATUS="$(printf '%s' "$RESULT" | sed -n 's/.*"status" *: *"\([^"]*\)".*/\1/p')"
  SUBID="$(printf '%s' "$RESULT" | sed -n 's/.*"id" *: *"\([^"]*\)".*/\1/p')"
  if [ "$STATUS" != "Accepted" ]; then
    echo "Apple did not accept it (status: ${STATUS:-unknown}). Apple's log:" >&2
    [ -n "$SUBID" ] && xcrun notarytool log "$SUBID" --keychain-profile "$PROFILE" >&2 || true
    exit 1
  fi
  xcrun stapler staple "$1"
  xcrun stapler validate "$1"
}
# The app has a ticket of its own, so that the installer (and the Mac, when the app is opened) can check it
# without the internet too. It goes in before the installer around it is signed.
"${SIGN[@]}" "$INNER"
notarize "$INNER"
"${SIGN[@]}" "$INST"
codesign --verify --deep --strict --verbose=1 "$INST"
notarize "$INST"
rm -f "$OUTZIP"
ditto -c -k --keepParent "$INST" "$OUTZIP"

# --- check what a person gets: unzip a copy and ask Gatekeeper ----------------------------------
CHECK="$(mktemp -d "$WORK/check.XXXX")"
ditto -x -k "$OUTZIP" "$CHECK"
codesign --verify --deep --strict "$CHECK/$(basename "$INST")"
spctl --assess --type execute --verbose=2 "$CHECK/$(basename "$INST")"
rm -rf "$CHECK"
echo "Signed, notarized and zipped: $OUTZIP"
