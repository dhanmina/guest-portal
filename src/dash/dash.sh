#!/bin/sh
# Made by build.sh. Change the files in src/dash/ instead.
@@SETTINGS@@
@@ENV@@
@@CTL@@
@@STATE@@
[ "$DEMO" = 1 ] && [ ! -e "$D/code" ] && seed
start
if [ "$REQUEST_METHOD" = POST ]; then
  case "$CONTENT_LENGTH" in
    "" | *[!0-9]*) N=0 ;;
    ? | ?? | ???) N=$CONTENT_LENGTH ;;
    *) N=999 ;;
  esac
  BODY=$(head -c "$N")
  ACTION=""
  MACS=""
  NET=""
  OPEN=""
  ONE=""
  TO=""
  LET=""
  TOTAL=""
  ID=""
  VALUE=""
  NAME=""
  PHONE=""
  PW=""
  # This runs every 2 seconds, so keep it fast.
  set -f
  IFS='&'
  for p in $BODY; do
    v=${p#*=}
    case "${p%%=*}" in
      action) ACTION=$v ;; macs) MACS=$v ;; net) NET=$v ;; open) OPEN=$v ;; one) ONE=$v ;; to) TO=$v ;; let) LET=$v ;;
      all) TOTAL=$v ;; id) ID=$v ;; value) VALUE=$v ;; name) NAME=$v ;; phone) PHONE=$v ;; pw) PW=$v ;;
    esac
  done
  unset IFS
  set +f
  only() {
    case "$2" in *[!$1]*) printf '%s' "$2" | tr -dc "$1" ;; *) printf '%s' "$2" ;; esac
  }
  text() {
    case "$1" in
      *[!A-Za-z0-9._-]*) printf '%s\n' "$1" | tr '+' ' ' | sed 's/%27/'"'"'/g; s/%[0-9A-Fa-f][0-9A-Fa-f]//g' | tr -dc "A-Za-z0-9 '._-" | cut -c 1-30 ;;
      *) printf '%.30s' "$1" ;;
    esac
  }
  ACTION=$(only a-z "$ACTION")
  JSON='Status: 200 OK\r\nContent-Type: application/json\r\nCache-Control: no-store\r\n'
  if [ "$DEMO" != 1 ]; then
    reply() {
      printf "$JSON"
      [ -n "$2" ] && printf 'Set-Cookie: guestdash=%s; Path=/; HttpOnly; SameSite=Strict; Max-Age=%s\r\n' "$2" "$3"
      printf '\r\n%s\n' "$1"
      exit 0
    }
    [ -s "$PASS" ] || reply '{"need":"setup"}'
    TOKEN=$(printf '%s' "$HTTP_COOKIE" | tr ';' '\n' | sed -n 's/^ *guestdash=//p' | head -n 1 | tr -dc a-f0-9 | cut -c 1-64)
    if [ "$ACTION" = login ]; then
      FROM=$(printf %s "$REMOTE_ADDR" | tr -dc '0-9a-f.:')
      W="$SESS-wrong"
      [ -e "$W" ] || : >"$W" # Wrong passwords for each address.
      L=$(awk -F'|' -v a="$FROM" -v now="$NOW" '
        $1 == a && now - $3 < 900 {
          n = $2
        }
        END {
          print n + 0
        }
      ' "$W")
      [ "$L" -lt 10 ] || reply '{"need":"login","error":"Too many wrong passwords. Try again in 15 minutes."}'
      count() { (
        flock 9
        awk -F'|' -v OFS='|' -v a="$FROM" -v now="$NOW" -v bad="$1" '
          $1 == a {
            if (now - $3 < 900) {
              n = $2
            }
            next
          }
          now - $3 < 900 {
            print
          }
          END {
            if (bad) {
              print a, n + 1, now
            }
          }
        ' "$W" >"$W.new" && mv "$W.new" "$W"
      ) 9>"$W-lock"; }
      PW=$(only a-f0-9 "$PW")
      IFS='|' read -r SALT WANT <"$PASS"
      GOT=$(printf '%s%s' "$SALT" "$PW" | sha256sum | cut -c 1-64)
      [ "$GOT" = "$WANT" ] || {
        count 1
        sleep 2
        reply '{"need":"login","error":"Wrong password."}'
      }
      count ""
      TOKEN=$(LC_ALL=C tr -dc a-f0-9 </dev/urandom 2>/dev/null | head -c 64)
      mkdir -p "$SESS"
      echo "$NOW" >"$SESS/$TOKEN"
      reply '{"need":"reload"}' "$TOKEN" 2592000
    fi
    [ "${#TOKEN}" = 64 ] && [ -e "$SESS/$TOKEN" ] || reply '{"need":"login"}'
    [ $((NOW - $(cat "$SESS/$TOKEN"))) -lt 2592000 ] || {
      rm -f "$SESS/$TOKEN"
      reply '{"need":"login"}'
    }
    [ "$ACTION" = logout ] && {
      rm -f "$SESS/$TOKEN"
      reply '{"need":"login"}' none 0
    }
  fi
  # A short check. The answer only changes when something on the dashboard changes.
  if [ "$ACTION" = peek ]; then
    printf "$JSON\r\n"
    printf '{"mark":"%s"}\n' "$({
      cat "$D/guests" "$FAILS" "$D/blocked" "$D/visits" "$D/names" "$D/devices" "$D/limits" "$D/code" "$KNOCK"
      on_air | sort
    } 2>/dev/null | sha256sum | cut -c 1-16)"; exit 0
  fi
  MACS=$(only 0-9a-f:, "$(printf '%s' "$MACS" | sed 's/%3A/:/g; s/%2C/,/g')")
  NET=$(only a-z "$NET")
  OPEN=$(only 1 "$OPEN")
  ONE=$(only 1 "$ONE")
  TO=$(only a-z0-9 "$TO")
  LET=$(only a-f0-9 "$LET" | cut -c 1-32)
  ID=$(only v0-9 "$ID")
  TOTAL=$(only 0-9 "$TOTAL" | sed 's/^0*//')
  TOTAL=${TOTAL:-0}
  VALUE=$(text "$VALUE")
  NAME=$(text "$NAME")
  PHONE=$(text "$PHONE")
  one_at_a_time
  case "$ACTION" in newvisit | visitdays | letin | move | speed | limit)
    H=""
    case "$VALUE" in [0-9]*h) H=h ;; esac
    VALUE=$(printf '%s' "$VALUE" | tr -dc 0-9 | sed 's/^0*//' | cut -c 1-6)
    VALUE=${VALUE:-0}$H
    ;;
  esac
  if [ "$ACTION" = demo ] && [ "$DEMO" = 1 ]; then seed; elif [ -n "$ACTION" ]; then act; fi
  printf "$JSON\r\n"
  state
  exit 0
fi
printf 'Status: 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nX-Frame-Options: DENY\r\n\r\n'
sed "s/@WIFI@/$WIFI_NAME/g; s/@HOME@/@$HOME_IP/g" <<'HTML'
@@HTML@@
HTML
