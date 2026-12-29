#!/bin/bash
# Tests bmc-apps against a small app store made on the spot: install, room, stop, update, remove, and a store that lies.
#   apps.sh PATH_TO_BMC_APPS        needs flatpak, ostree, gpg and python3; bubblewrap must be allowed to run
set -u
APPS=$(realpath "$1"); W=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$W"' EXIT
export HOME=$W/home XDG_DATA_HOME=$W/home/share GNUPGHOME=$W/keys; mkdir -p "$HOME" "$GNUPGHOME"; chmod 700 "$GNUPGHOME"
bad=0; check() { if eval "$2"; then echo "ok    $1"; else echo "WRONG $1"; echo "$out" | tail -5; bad=1; fi; }
key() { gpg --batch --quiet --passphrase '' --quick-gen-key "$1" rsa2048 sign 2>/dev/null; gpg --list-keys --with-colons "$1" | awk -F: '/^pub/{print $5}'; }
GOOD=$(key good@test); EVIL=$(key evil@test)
arch=$(flatpak --default-arch)
make() { # name kind megabytes key
  local d=$W/build-$1-$RANDOM
  if [ "$2" = runtime ]; then
    mkdir -p "$d/usr" "$d/files"; printf '[Runtime]\nname=%s\nruntime=%s/%s/1\nsdk=%s/%s/1\n' "$1" "$1" "$arch" "$1" "$arch" > "$d/metadata"
    head -c "${3}M" /dev/urandom > "$d/files/data"
    flatpak build-export --runtime --files=files --gpg-homedir="$GNUPGHOME" --gpg-sign="$4" "$W/repo" "$d" 1 >/dev/null
  else
    mkdir -p "$d/files/bin" "$d/export/share/applications"; printf '[Application]\nname=%s\nruntime=org.test.Base/%s/1\nsdk=org.test.Base/%s/1\ncommand=x\n' "$1" "$arch" "$arch" > "$d/metadata"
    printf '[Desktop Entry]\nType=Application\nName=Test app\nExec=x\n' > "$d/export/share/applications/$1.desktop"
    head -c "${3}M" /dev/urandom > "$d/files/data"; printf '#!/bin/sh\n' > "$d/files/bin/x"; chmod +x "$d/files/bin/x"
    flatpak build-export --gpg-homedir="$GNUPGHOME" --gpg-sign="$4" "$W/repo" "$d" stable >/dev/null
  fi
  flatpak build-update-repo --gpg-homedir="$GNUPGHOME" --gpg-sign="$4" "$W/repo" >/dev/null 2>&1
}
make org.test.Base runtime 12 "$GOOD"; make org.test.App app 6 "$GOOD"
# One kilobyte at a time is slow enough to press Stop.
cat > "$W/serve.py" <<'P'
import http.server, os, sys, time
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
    def copyfile(self, a, b):
        while d := a.read(65536):
            b.write(d)
            if os.path.exists(sys.argv[2]): time.sleep(.2)
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), lambda *a: H(*a, directory=sys.argv[3])).serve_forever()
P
P=$((20000 + RANDOM % 20000)); python3 "$W/serve.py" $P "$W/slow" "$W/repo" & sleep .7
printf '[Flatpak Repo]\nTitle=Test\nUrl=http://127.0.0.1:%s/\nGPGKey=%s\n' $P "$(gpg --export "$GOOD" | base64 -w0)" > "$W/good.flatpakrepo"
export BMC_FLATPAK_REPO=$W/good.flatpakrepo; R=$XDG_DATA_HOME/flatpak
DESK=$R/exports/share/applications/org.test.App.desktop

out=$("$APPS" list); check "nothing installed at first" '[ "$out" = "{\"event\":\"done\"}" ]'
out=$("$APPS" size org.test.App); check "size is told, and nothing is installed" 'grep -q "\"event\":\"sizes\"" <<<"$out" && [ ! -e "$DESK" ]'
need=$(grep -o '"need":[0-9]*' <<<"$out" | cut -d: -f2); check "size counts what the app needs too (${need:-none})" '[ "${need:-0}" -gt 18000000 ]'
out=$("$APPS" install org.test.App 1000000); check "too big stops before downloading" 'grep -q "\"why\":\"room\"" <<<"$out" && ! grep -q progress <<<"$out" && [ ! -e "$DESK" ]'
touch "$W/slow"; "$APPS" install org.test.App 900000000 > "$W/o" & J=$!; sleep 2; kill $J; wait $J; rm "$W/slow"
out=$(cat "$W/o"); check "stop works" 'grep -q "\"why\":\"stopped\"" <<<"$out" && [ ! -e "$DESK" ]'
out=$("$APPS" install org.test.App 900000000); check "install works" '[ -e "$DESK" ] && tail -1 <<<"$out" | grep -q "done"'
check "progress only goes up, and gets there" 'p=$(grep -o "\"part\":[0-9.]*" <<<"$out" | cut -d: -f2); [ "$p" = "$(sort -n <<<"$p")" ] && [ "$(tail -1 <<<"$p")" = 1 ]'
out=$("$APPS" install org.test.App 900000000); check "installing twice is fine" 'grep -q "\"changed\":false" <<<"$out"'
out=$("$APPS" list); check "it is in the list with its size" 'grep -q "org.test.App" <<<"$out" && grep -Eq "\"size\":[0-9]{7}" <<<"$out"'
out=$("$APPS" update 900000000); check "no update yet" 'grep -q "\"changed\":false" <<<"$out"'
make org.test.App app 7 "$GOOD"
out=$("$APPS" update 1000); check "an update that doesn't fit stops" 'grep -q "\"why\":\"room\"" <<<"$out"'
out=$("$APPS" update 900000000); check "update works" 'grep -q "\"changed\":true" <<<"$out"'
make org.test.App app 5 "$EVIL"
out=$("$APPS" update 900000000); check "an update signed by someone else is refused" 'grep -q "failed" <<<"$out" && grep -q "ignature" <<<"$out"'
out=$("$APPS" remove org.test.App); check "remove takes the app and what only it needed" '[ ! -e "$DESK" ] && tail -1 <<<"$out" | grep -q done && [ -z "$(ls "$R/runtime" 2>/dev/null)" ]'
out=$("$APPS" remove org.test.App); check "removing twice is fine" 'grep -q "\"changed\":false" <<<"$out"'
make org.test.App app 5 "$GOOD"
out=$("$APPS" install org.test.Nothing 900000000); check "an app that doesn't exist" 'grep -q "\"why\":\"missing\"" <<<"$out"'
for n in '--help' '../../x' 'a.b' 'org.test.App/x86_64/stable' 'org.test.$(id)' ''; do out=$("$APPS" install "$n" 900); check "refuses the name '$n'" 'grep -q "Not a name" <<<"$out"'; done
kill %1 2>/dev/null; wait 2>/dev/null
out=$("$APPS" install org.test.App 900000000); check "no internet is told as such" 'grep -q "\"why\":\"offline\"" <<<"$out"'
exit $bad
