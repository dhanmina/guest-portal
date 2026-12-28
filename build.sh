#!/bin/sh
# Joins the files in src/ into the finished pages and scripts in dist/.
set -e
cd "$(dirname "$0")"
if grep -n '[`\\]' src/page.html src/style.css src/assets.css || grep -n '\$' src/style.css; then
  echo 'STOP: page.html and style.css cannot contain backticks or backslashes, or $ in the CSS.'
  exit 1
fi
rm -rf dist
mkdir dist

# Needs a name and the address of the login page.
make_one() {
  awk -v check="src/check-$1.sh" -v url="$2" '
    function put(f,  l) { while ((getline l < f) > 0) line(l); close(f) }
    function line(l) {
      if (l == "@@CHECK@@") put(check)
      else if (l == "@@SETTINGS@@") put("src/settings.sh")
      else if (l == "@@MESSAGES@@") put("src/messages.sh")
      else if (l == "@@PAGE@@") { notes = 1; put("src/page.html"); notes = 0 }
      else if (l == "@@ASSETS@@") put("src/assets.css")
      else if (l == "@@STYLE@@") put("src/style.css")
      else { sub(/@@LOGIN_URL@@/, url, l)
        # Leave my JavaScript comments out of the page.
        if (notes) { if (l ~ /^ *\/\/ /) return; sub(/ +\/\/ .*$/, "", l) }
        print l }
    }
    { line($0) }' src/login.sh >"dist/$1"
  chmod +x "dist/$1"
  sh -n "dist/$1"
  if grep -q '@@' "dist/$1"; then
    echo "STOP: dist/$1 has an unfilled part."
    exit 1
  fi
}

make_one prod 'http://$GUEST_IP:$LOGIN_PORT/login'
make_one dev /login
if grep -q '123456' dist/prod; then
  echo 'STOP: dev code found in the prod file.'
  exit 1
fi

# Needs the main file, and prod or dev.
join() {
  awk -v env="src/dash/env-$2.sh" '
    function put(f,  l) { while ((getline l < f) > 0) line(l); close(f) }
    function line(l,  part, count, i) {
      if (l == "@@ENV@@") put(env)
      else if (l == "@@SETTINGS@@") put("src/settings.sh")
      else if (l == "@@GUESTS@@") {
        count = split("files codes visits history waiting devices actions", part, " ")
        for (i = 1; i <= count; i++) put("src/guests/" part[i] ".sh")
      }
      else if (l == "@@STATE@@") put("src/dash/state.sh")
      else if (l == "@@LOGIN@@") put("src/dash/login.sh")
      else if (l ~ /^@@BOT [a-z]+@@$/) put("src/bot/" substr(l, 7, length(l) - 8) ".sh")
      else if (l == "@@HTML@@") put("src/dash/dash.html")
      else if (l == "@@ASSETS@@") { art = 1; put("src/assets.css"); art = 0 }
      # These pictures are only for the login page.
      else if (art && l ~ /^\.(bits|firework|hack|lit|snow|tower|wild) /) return
      else if (l == "@@CSS@@") put("src/dash/dash.css")
      else if (l == "@@JS@@") {
        count = split("tools words router dialog home speeds guests ticking letin devices settings actions scenery robot start", part, " ")
        for (i = 1; i <= count; i++) put("src/dash/page/" part[i] ".js")
      }
      else print l
    }
    { line($0) }' "$1"
}

join src/dash/dash.sh dev >dist/dash-dev
mkdir dist/router
cp dist/prod dist/router/login
join src/dash/dash.sh prod >dist/router/dashboard
join src/dash/guestctl.sh prod >dist/router/guestctl
join src/bot/guestbot.sh prod >dist/router/guestbot
cp src/router/* src/web/qr.js dist/router/
mkdir dist/preview
cp dist/dev dist/preview/login
cp dist/dash-dev dist/preview/dashboard
cp src/web/qr.js src/router/web.sh src/router/make-settings src/router/preview.sh dist/preview/
rm dist/router/preview.sh
if grep -l '^@@' dist/dash-dev dist/router/*; then
  echo 'STOP: these files have an unfilled part.'
  exit 1
fi
for f in dist/dash-dev dist/router/* dist/preview/*; do
  case "$f" in *.nft | *.html | *.js) ;; *) sh -n "$f" ;; esac
done
if grep -q 'guest-dash-dev\|made-up guests in' dist/router/*; then
  echo 'STOP: dev code found in the router files.'
  exit 1
fi
# The iPhone login pop-up cannot read a page with broken HTML, so check every screen.
for s in banned enter short wrong blocked connected elsewhere; do
  REQUEST_URI=/login REQUEST_METHOD=GET QUERY_STRING="state=$s" sh dist/dev | sed '1,/^.$/d' | xmllint --noout -
done
REQUEST_URI=/login REQUEST_METHOD=GET QUERY_STRING= sh dist/prod 2>/dev/null | sed '1,/^.$/d' | xmllint --noout -
echo 'BUILT'
