#!/bin/zsh
# Makes the signed disk image that people download. See docs/build-and-test.md.
#
#   MISSIONX_BUNDLE_ID   the bundle ID of the release. Keep it the same for every release
#   SIGN_IDENTITY        a "Developer ID Application: ..." identity in your keychain
#   NOTARY_PROFILE       a notarytool keychain profile. Without it the image is not notarised
#   OUTPUT_DIR           where the image goes. Default: dist/
#
# It uploads to Apple's notary service only, and only with NOTARY_PROFILE set. It publishes nothing.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { print -ru2 -- "Stopped: $1"; exit 1 }
[[ -n ${MISSIONX_BUNDLE_ID:-} ]] || fail "set MISSIONX_BUNDLE_ID."
[[ ${SIGN_IDENTITY:-} == "Developer ID Application: "* ]] || fail "set SIGN_IDENTITY to a \"Developer ID Application: ...\" identity."
profile=${NOTARY_PROFILE:-}
output=${OUTPUT_DIR:-dist}
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - Info.plist)
name=MissionX-$version
image=$output/$name.dmg
[[ -n $profile ]] || image=$output/$name-NOT-NOTARISED.dmg
[[ ! -e $image ]] || fail "$image already exists."
if [[ -n $profile ]]; then
  xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 ||
    fail "the notary profile does not work. Make one with: xcrun notarytool store-credentials missionx-notary"
fi
mkdir -p "$output"
work=$(mktemp -d "${output:A}/package.XXXXXX")
trap 'rm -rf "$work"' EXIT

print "Step 1 of 5: build for Apple silicon and Intel, and sign"
SIGN_TIMESTAMP=1 UNIVERSAL=1 ./build.sh
ditto build/MissionX.app "$work/image/MissionX.app"
app=$work/image/MissionX.app
plist() { /usr/bin/plutil -extract $1 raw -o - "$app/Contents/Info.plist" }
# build/ is shared, so make sure this copy is the build that was asked for.
[[ $(plist CFBundleIdentifier) == "$MISSIONX_BUNDLE_ID" && $(plist CFBundleShortVersionString) == "$version" ]] ||
  fail "the built app has another bundle ID or version. Was another build running?"
details=$(codesign -dvv "$app" 2>&1)
[[ $details == *"Authority=$SIGN_IDENTITY"* ]] || fail "the app is not signed with $SIGN_IDENTITY."
[[ $details == *"(runtime)"* ]] || fail "the app is signed without the hardened runtime."
[[ $details == *"Timestamp="* ]] || fail "the signature has no secure timestamp."
[[ $(lipo -archs "$app/Contents/MacOS/MissionX") == *x86_64*arm64* || $(lipo -archs "$app/Contents/MacOS/MissionX") == *arm64*x86_64* ]] ||
  fail "the app is not built for both kinds of Mac."

# Prints notarytool's answer and stops unless Apple accepted the file.
notarise() {
  local answer state
  answer=$(xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format json) || fail "the notary service could not be used."
  state=$(print -r -- "$answer" | /usr/bin/plutil -extract status raw -o - -)
  print -r -- "  Apple's answer for ${1:t}: $state"
  [[ $state == Accepted ]] || fail "not accepted. See: xcrun notarytool log $(print -r -- "$answer" | /usr/bin/plutil -extract id raw -o - -) --keychain-profile $profile"
}

print "Step 2 of 5: notarise the app"
if [[ -n $profile ]]; then
  ditto -c -k --keepParent "$app" "$work/MissionX.zip"
  notarise "$work/MissionX.zip"
  # The app carries its own ticket, so it also opens on a Mac with no internet.
  xcrun stapler staple -q "$app"
else
  print "  Skipped: NOTARY_PROFILE is not set."
fi

print "Step 3 of 5: make and sign the disk image"
ln -s /Applications "$work/image/Applications"
hdiutil create -quiet -volname "MissionX $version" -srcfolder "$work/image" -fs HFS+ -format UDZO "$work/$name.dmg"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$work/$name.dmg"

print "Step 4 of 5: notarise the disk image"
if [[ -n $profile ]]; then
  notarise "$work/$name.dmg"
  xcrun stapler staple -q "$work/$name.dmg"
else
  print "  Skipped: NOTARY_PROFILE is not set."
fi

print "Step 5 of 5: check what was made"
codesign --verify --deep --strict "$app"
codesign --verify --strict "$work/$name.dmg"
if [[ -n $profile ]]; then
  xcrun stapler validate "$app"
  xcrun stapler validate "$work/$name.dmg"
  spctl -a -vv "$app"
  spctl -a -vv -t open --context context:primary-signature "$work/$name.dmg"
fi
# "ln" fails when the name is taken. "mv -n" would say nothing.
ln "$work/$name.dmg" "$image" || fail "$image appeared while this was running, and it was left alone."
(cd "${image:h}" && shasum -a 256 "${image:t}")
if [[ -n $profile ]]; then
  print -r -- "Done: $image is signed, notarised and stapled."
else
  print -r -- "Made $image. It is signed but NOT notarised, so macOS will refuse to open it on other Macs.
Do not share it. Make a notary profile once with the command below, then run this again with NOTARY_PROFILE=missionx-notary.
  xcrun notarytool store-credentials missionx-notary"
fi
