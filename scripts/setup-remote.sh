#!/bin/zsh
# Prepares the files that remote access needs on this Mac. See docs/deploy.md.
#
#   scripts/setup-remote.sh key      makes the private key MissionX and your server share
#   scripts/setup-remote.sh config   asks for six values and writes your server settings
#
# It writes only to ~/Library/Application Support/<bundle-id>/, never replaces a file that is
# already there, never prints the key, and never contacts Cloudflare or Google.
set -euo pipefail
umask 077
# ">" fails when the file already exists, so nothing here can overwrite a key or a config.
set -o noclobber

repo=${0:A:h:h}
sample=$repo/Remote/wrangler.example.jsonc

fail() { print -ru2 -- "Stopped: $1"; exit 1 }
usage() {
  print -r -- "Usage: scripts/setup-remote.sh key|config [--bundle-id ID]

  key      Make the private key. Run this once.
  config   Ask for your values and write the server settings. Run this after the key.

  --bundle-id ID   The bundle ID of your MissionX app. Without it, the script reads the
                   ID of MissionX.app in /Applications or ~/Applications."
}

command=""
bundle=${MISSIONX_BUNDLE_ID:-}
while (( $# )); do
  case $1 in
    key|config) [[ -z $command ]] || fail "choose one of key and config."; command=$1 ;;
    --bundle-id) (( $# > 1 )) || fail "--bundle-id needs a value."; bundle=$2; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done
[[ -n $command ]] || { usage >&2; exit 2 }

if [[ -z $bundle ]]; then
  for app in /Applications/MissionX.app "$HOME/Applications/MissionX.app"; do
    [[ -f $app/Contents/Info.plist ]] || continue
    bundle=$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist") || bundle=""
    [[ -z $bundle ]] || break
  done
fi
[[ -n $bundle ]] || fail "MissionX.app is not in an Applications folder. Move it there, or add --bundle-id."
[[ $bundle =~ '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$' ]] || fail "that is not a bundle ID."

folder="$HOME/Library/Application Support/$bundle"
key=$folder/remote.key
config=$folder/wrangler.jsonc
secrets=$folder/secrets.json
away=$folder/away.url

[[ ! -L $folder ]] || fail "$folder is a link. Use a real folder."
[[ ${folder:A} != ${repo}/* ]] || fail "the private folder is inside the source checkout."
mkdir -p "$folder"
[[ -O $folder ]] || fail "$folder belongs to another user."
chmod 700 "$folder"

present() { [[ -e $1 || -L $1 ]] }

if [[ $command == key ]]; then
  ! present "$key" || fail "a key already exists, and it was left alone: $key"
  value=$(/usr/bin/openssl rand -hex 32)
  [[ $value =~ '^[0-9a-f]{64}$' ]] || fail "a key could not be made."
  print -rn -- "$value" > "$key"
  chmod 600 "$key"
  print -r -- "Made a new private key. It is not shown here, and you never need to read it.
  $key

Next:
  1. Quit MissionX from its menu bar icon, then open it again.
  2. Check that it is listening, on this Mac only:
       lsof -nP -iTCP:18741 -sTCP:LISTEN
     You should see one line with MissionX and 127.0.0.1:18741.
  3. Go on with \"Make the tunnel\" in docs/deploy.md."
  exit 0
fi

# config
[[ -f $sample ]] || fail "Remote/wrangler.example.jsonc is missing from this checkout."
! present "$config" || fail "server settings already exist, and they were left alone: $config"
! present "$secrets" || fail "a secrets file is already there. Finish or remove it first: $secrets"
[[ -f $key && ! -L $key && -O $key ]] || fail "there is no key yet. Run: scripts/setup-remote.sh key"
# The same rules the app uses when it reads the key.
[[ $(/usr/bin/stat -f %Lp "$key") == 600 ]] || fail "the key must be readable only by you. Run: chmod 600 \"$key\""
(( $(/usr/bin/stat -f %z "$key") <= 66 )) || fail "the key file holds more than the key."
value=$(<"$key")
[[ $value =~ '^[0-9a-f]{64}$' ]] || fail "the key file does not hold 64 lowercase hexadecimal characters."

ask() { # name, question, example, pattern
  local answer
  while true; do
    print -rn -- "$2
  for example $3
> "
    IFS= read -r answer || { print; fail "no answer, so nothing was written." }
    answer=${answer##[[:space:]]#}; answer=${answer%%[[:space:]]#}
    if [[ $answer =~ $4 ]]; then print; typeset -g "$1=$answer"; return; fi
    print -r -- "That does not look right. Check it and try again.
"
  done
}
setopt extendedglob
print -r -- "Six questions. Nothing is written until the last one is answered.
"
ask worker "1 of 6. A name for your server: lowercase letters, numbers and hyphens." \
  "missionx-remote" '^[a-z0-9]([a-z0-9-]{0,52}[a-z0-9])?$'
ask host "2 of 6. The web address for your server, on your own domain, without https://" \
  "mac.example.com" '^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]([a-z0-9-]*[a-z0-9])$'
ask kv "3 of 6. The ID of the KV namespace: 32 letters and numbers." \
  "0123456789abcdef0123456789abcdef" '^[0-9a-f]{32}$'
ask service "4 of 6. The ID of the VPC service: five groups joined by hyphens." \
  "01234567-89ab-cdef-0123-456789abcdef" '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
ask client "5 of 6. The Google client ID. Not the client secret." \
  "1234567890-abc123.apps.googleusercontent.com" '^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$'
ask owner "6 of 6. The one Google account that may connect." \
  "you@example.com" '^[A-Za-z0-9._%+-]+@([A-Za-z0-9-]+\.)+[A-Za-z]+$'

entry=$repo/Remote/src/index.mjs
[[ $entry != *[[:cntrl:]]* ]] || fail "the path to this checkout has a control character in it."
entry=${entry//\\/\\\\}; entry=${entry//\"/\\\"}

text=""
while IFS= read -r line; do
  [[ $line == [[:space:]]#//* ]] || text+=$line$'\n'
done < "$sample"
main=your/path/to/MissionX/Remote/src/index.mjs
known=$text
for name in your-worker-name your-host.example.com your-kv-namespace-id your-vpc-service-id $main; do
  [[ $known == *\"$name\"* ]] || fail "the sample settings have changed, and this script does not know them."
  known=${known//$name/}
done
[[ $known != *\"your* ]] || fail "the sample settings have a value this script does not know."
text=${text//your-worker-name/$worker}
text=${text//your-host.example.com/$host}
text=${text//your-kv-namespace-id/$kv}
text=${text//your-vpc-service-id/$service}
text=${text//$main/$entry}

# Write all three beside each other first, then give them their names. "ln" fails when the name
# is taken, so nothing is replaced, and a failure part way takes back what this run put there.
work=$(mktemp -d "$folder/setup.XXXXXX")
placed=()
undo() { rm -rf "$work"; (( $#placed == 0 )) || rm -f $placed }
trap undo EXIT
trap 'exit 1' HUP INT TERM
place() { ln "$work/${1:t}" "$1" || fail "$1 could not be written. Nothing was kept."; placed+=("$1") }

print -rn -- "$text" > "$work/wrangler.jsonc"
print -r -- "{\"ORIGIN\":\"https://$host\",\"OWNER_EMAIL\":\"$owner\",\"GOOGLE_CLIENT_ID\":\"$client\",\"BRIDGE_KEY\":\"$value\"}" > "$work/secrets.json"
print -r -- "https://$host/away" > "$work/away.url"
place "$secrets"
place "$config"
kept=""
if present "$away"; then kept="
Your existing away.url was left alone. It should hold https://$host/away"
else place "$away"; fi
placed=()

print -r -- "Written to $folder
  wrangler.jsonc   your server settings
  secrets.json     temporary. It holds the key. Delete it after the deploy
  away.url         the address behind the phone QR code$kept

Next, install and test the server code, as in \"Deploy\" in docs/deploy.md.
Then run these two lines. The second deletes secrets.json only if the deploy worked:

  cd \"$folder\"
  npx wrangler@4 deploy --config wrangler.jsonc --secrets-file secrets.json --no-autoconfig && rm secrets.json

Then check the server, as in \"Check that it works\" in docs/deploy.md:

  curl -s -o /dev/null -w '%{http_code}\\n' -X POST https://$host/mcp

It should print 401."
