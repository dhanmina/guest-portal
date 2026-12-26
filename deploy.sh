#!/bin/sh
# How to use: sh deploy.sh dev, prod, rollback or backup.
set -e
cd "$(dirname "$0")"
# Ask for the router's address once, then remember it in .router.
if [ -n "$ROUTER" ]; then
  echo "$ROUTER" >.router
elif [ ! -s .router ]; then
  printf 'Your router, for example root@192.168.1.1: '
  read -r ROUTER
  [ -n "$ROUTER" ] || exit 1
  echo "$ROUTER" >.router
fi
R=$(cat .router)
IP=${R#*@}

port() {
  P=$(ssh "$R" "sed -n 's/^$1=//p' /usr/lib/guest-portal/settings")
  echo "http://$IP:${P:-$2}"
}

# For the first install you can set HOST_NAME, HOST_HIM (him, her or them) and GREETING.
first() {
  for v in HOST_NAME HOST_HIM GREETING; do
    eval "x=\$$v"
    [ -z "$x" ] || printf "%s='%s' " "$v" "$(printf '%s' "$x" | tr -d "'")"
  done
}

# Save a copy of everything. It has passwords in it, so keep it private.
backup() {
  B=${GUEST_BACKUPS:-$HOME/Documents/guest-backups}
  F="$B/good-$(date +%Y%m%d-%H%M%S)-$(git rev-parse --short HEAD).tar.gz"
  mkdir -p "$B" && chmod 700 "$B" && ssh "$R" '
    umask 077
    cd /
    L=""
    for f in etc/config etc/guest etc/guest-portal etc/nftables.d etc/crontabs etc/rc.local \
      etc/sysupgrade.conf etc/init.d/guestbot etc/rc.d/S99guestbot usr/lib/guest-portal \
      usr/bin/guestbot usr/bin/guestctl usr/bin/guest-code usr/bin/guest-allow www/index.html; do
      [ -e "$f" ] && L="$L $f"
    done
    tar czf /root/good-latest.new $L &&
      mv /root/good-latest.new /root/good-latest.tar.gz &&
      cat /root/good-latest.tar.gz
  ' >"$F" &&
    chmod 600 "$F" && tar tzf "$F" | grep -q '^etc/guest-portal/' || {
      rm -f "$F"
      echo 'BACKUP FAILED. The install itself is fine. Try: sh deploy.sh backup'
      return 0
    }
  ls "$B"/good-*.tar.gz | sort -r | sed 1,10d | while read -r f; do rm -f "$f"; done
  echo "BACKUP: $F"
}

# Needs a folder here, a folder on the router, and the script to run there.
send() {
  COPYFILE_DISABLE=1 tar --format ustar -cf - -C "$1" . | ssh "$R" "rm -rf $2; mkdir -p $2 && tar -xf - -C $2 && $(first)sh $2/$3"
}

case "$1" in
  backup) backup ;;
  dev)
    sh build.sh
    send dist/preview /tmp/guest-preview preview.sh
    U=$(port DEV_PORT 2081)
    curl -sf -m 10 "$U/login" | grep -q 'Dev preview'
    curl -sf -m 10 -d action= "$U/dashboard" | grep -q '"guests"'
    echo "DEV IS UP: $U/login"
    echo "DASHBOARD: $U/dashboard"
    ;;
  prod)
    [ "$(git branch --show-current)" = main ] || {
      echo 'STOP: switch to main first.'
      exit 1
    }
    [ -z "$(git status --porcelain)" ] || {
      echo 'STOP: commit your changes first.'
      exit 1
    }
    sh build.sh
    send dist/router /tmp/guest-new install.sh
    sleep 1
    L=$(port LOGIN_PORT 2080)
    U=$(port DASH_PORT 2082)
    # Check that the login page works, and that the dashboard shows nothing without a password.
    if curl -sf -m 10 "$L/login" | xmllint --noout - &&
      curl -sf -m 10 "$L/cgi-bin/login" | grep -q '<h1>' &&
      curl -s -m 10 -o /dev/null -w '%{http_code}' "$L/hotspot-detect.html" | grep -q 302 &&
      curl -sf -m 10 -d action= "$U/dashboard" | grep -q '"need"'; then
      echo "LIVE: main $(git rev-parse --short HEAD)"
      echo "DASHBOARD: $U/dashboard"
      backup
    else
      echo 'A check failed. Putting the old version back.'
      sh deploy.sh rollback
      exit 1
    fi
    ;;
  rollback)
    ssh "$R" '
      B=$(ls /root/portal-backups/all-*.tar.gz 2>/dev/null | tail -1)
      [ -n "$B" ] || { echo "No backup found."; exit 1; }
      rm -f /usr/bin/guestctl /usr/bin/guestbot
      tar -xzf "$B" -C / && mv "$B" "/root/portal-backups/used-${B##*/}"
      /etc/init.d/cron restart
      /etc/init.d/uhttpd restart
      /etc/init.d/firewall reload
      [ ! -s /etc/guest/bot ] || /etc/init.d/guestbot restart
      echo "RESTORED ${B##*/}"
    '
    ;;
  *)
    echo 'Use: sh deploy.sh dev | prod | rollback | backup'
    exit 1
    ;;
esac
