#!/bin/zsh
# Checks scripts/setup-remote.sh in a temporary home folder with a made-up bundle ID.
# It never touches your own MissionX folder and contacts nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
home=$(mktemp -d)
home=${home:A}
trap 'rm -rf "$home"' EXIT
id=com.example.MissionXSetupTest
folder="$home/Library/Application Support/$id"
passed=0
ok() { passed=$((passed + 1)) }
bad() { print -ru2 -- "FAILED: $1"; exit 1 }
# Output and status of one run, always in the temporary home.
run() { code=0; out=$(env -u MISSIONX_BUNDLE_ID HOME="$home" ./scripts/setup-remote.sh "$@" 2>&1) || code=$? }
refused() { [[ $code != 0 ]] && ok || bad "$1" }
hidden() { [[ $out != *$secret* ]] && ok || bad "the key was printed by $1" }

run; refused "no command was accepted"
run key config --bundle-id $id; refused "two commands were accepted"
run key --bundle-id "../escape"; refused "a path was accepted as a bundle ID"
if [[ ! -d /Applications/MissionX.app ]]; then
  run key; refused "a missing app was accepted"
fi
[[ ! -e $home/Library ]] && ok || bad "a refused run wrote something"

answers=$'missionx-test\nmac.example.com\n0123456789abcdef0123456789abcdef\n01234567-89ab-cdef-0123-456789abcdef\n123456-abc.apps.googleusercontent.com\nowner@example.com\n'
run config --bundle-id $id <<< "$answers"; refused "config ran before there was a key"
[[ ! -e $folder/wrangler.jsonc && ! -e $folder/secrets.json ]] && ok || bad "config wrote files with no key"

run key --bundle-id $id
[[ $code == 0 ]] && ok || bad "key failed: $out"
secret=$(<"$folder/remote.key")
[[ $secret =~ '^[0-9a-f]{64}$' ]] && ok || bad "the key has the wrong shape"
[[ $(stat -f %Lp "$folder/remote.key") == 600 ]] && ok || bad "the key is not private"
[[ $(stat -f %Lp "$folder") == 700 ]] && ok || bad "the folder is not private"
[[ $(stat -f %z "$folder/remote.key") == 64 ]] && ok || bad "the key file has extra bytes"
hidden key

run key --bundle-id $id; refused "a second key was accepted"
[[ $(<"$folder/remote.key") == "$secret" ]] && ok || bad "the key was replaced"
hidden "the refused run"

run config --bundle-id $id <<< $'missionx-test\nmac.example.com\n'; refused "missing answers were accepted"
[[ ! -e $folder/wrangler.jsonc && ! -e $folder/secrets.json && ! -e $folder/away.url ]] && ok || bad "an unfinished run wrote files"

# The disk fills up, say, after the first file has its name: nothing may stay behind but the key.
mkdir "$home/bin"
print -r -- $'#!/bin/zsh\n[[ -e ${0:h}/used ]] && exit 1\ntouch ${0:h}/used\nexec /bin/ln "$@"' > "$home/bin/ln"
chmod +x "$home/bin/ln"
code=0; out=$(env -u MISSIONX_BUNDLE_ID HOME="$home" PATH="$home/bin:$PATH" ./scripts/setup-remote.sh config --bundle-id $id <<< "$answers" 2>&1) || code=$?
[[ -e $home/bin/used ]] && ok || bad "the failure was not tried"
refused "a failed write was reported as done"
[[ $(ls -A "$folder") == remote.key && $(<"$folder/remote.key") == "$secret" ]] && ok || bad "a failed write left files behind"

# The app ignores a key file longer than 66 bytes, so the script must too.
print -rn -- "$secret"$'\n\n\n' > "$folder/remote.key"
run config --bundle-id $id <<< "$answers"; refused "a key file with extra lines was accepted"
print -rn -- "$secret" > "$folder/remote.key"

# A wrong answer is asked again: a web address with https:// in front, then the right one.
retry=$'https://mac.example.com\n  mac.example.com  '
run config --bundle-id $id <<< "${answers/mac.example.com/$retry}"
[[ $code == 0 ]] && ok || bad "config failed: $out"
[[ $out == *"does not look right"* ]] && ok || bad "a wrong address was not questioned"
hidden config
for file in wrangler.jsonc secrets.json away.url; do
  [[ $(stat -f %Lp "$folder/$file") == 600 ]] && ok || bad "$file is not private"
done
value() { plutil -extract "$2" raw -o - "$folder/$1" }
[[ $(value wrangler.jsonc name) == missionx-test ]] && ok || bad "name"
[[ $(value wrangler.jsonc main) == "$PWD/Remote/src/index.mjs" ]] && ok || bad "entry path"
[[ $(value wrangler.jsonc routes.0.pattern) == mac.example.com ]] && ok || bad "host"
[[ $(value wrangler.jsonc kv_namespaces.0.id) == 0123456789abcdef0123456789abcdef ]] && ok || bad "KV ID"
[[ $(value wrangler.jsonc vpc_services.0.service_id) == 01234567-89ab-cdef-0123-456789abcdef ]] && ok || bad "VPC service ID"
[[ $(value wrangler.jsonc workers_dev) == false ]] && ok || bad "the workers.dev address is on"
[[ $(value secrets.json ORIGIN) == https://mac.example.com ]] && ok || bad "origin"
[[ $(value secrets.json OWNER_EMAIL) == owner@example.com ]] && ok || bad "owner"
[[ $(value secrets.json GOOGLE_CLIENT_ID) == 123456-abc.apps.googleusercontent.com ]] && ok || bad "client ID"
[[ $(value secrets.json BRIDGE_KEY) == "$secret" ]] && ok || bad "the server key differs from the Mac key"
[[ $(<"$folder/away.url") == https://mac.example.com/away ]] && ok || bad "phone address"

[[ $(ls -A "$folder" | wc -l) -eq 4 ]] && ok || bad "a working file was left behind"
before=$(cat "$folder"/* | shasum)
run config --bundle-id $id <<< "$answers"; refused "existing settings were accepted"
[[ $(cat "$folder"/* | shasum) == "$before" ]] && ok || bad "existing settings were changed"

rm "$folder/wrangler.jsonc"
run config --bundle-id $id <<< "$answers"; refused "an old secrets file was accepted"
rm "$folder/secrets.json"
chmod 644 "$folder/remote.key"
run config --bundle-id $id <<< "$answers"; refused "a readable key was accepted"
rm "$folder/remote.key"
ln -s "$home/elsewhere" "$folder/remote.key"
run key --bundle-id $id; refused "a link was accepted as the key"
[[ ! -e $home/elsewhere ]] && ok || bad "the key was written through a link"

# A name that looks like a sample value is still a fine name.
rm "$folder"/*
run key --bundle-id $id
run config --bundle-id $id <<< "${answers/missionx-test/your-server}"
[[ $code == 0 && $(value wrangler.jsonc name) == your-server ]] && ok || bad "a name that starts with your was refused: $out"

print -r -- "Setup script: $passed checks passed"
