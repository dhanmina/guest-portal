#!/bin/sh
# Made by build.sh. Change the files in src/dash/ and src/guests/ instead.
@@SETTINGS@@
# The firewall keeps guests away from here. If it ever does not, this does.
case "${REMOTE_ADDR#::ffff:}" in "${GUEST_IP%.*}".*)
  printf 'Status: 403 Forbidden\r\nContent-Type: text/plain\r\n\r\n'
  exit 0
  ;;
esac
@@ENV@@
@@GUESTS@@
@@STATE@@
@@LOGIN@@

# Reads what the page sent. This runs every 2 seconds, so keep it fast.
read_fields() {
  local size body field value
  case "$CONTENT_LENGTH" in
    "" | *[!0-9]*) size=0 ;;
    ? | ?? | ???) size=$CONTENT_LENGTH ;;
    *) size=999 ;;
  esac
  body=$(head -c "$size")
  ACTION="" MACS="" NET="" OPEN="" ONE="" TO="" LET="" TOTAL="" ID="" VALUE="" NAME="" PHONE="" PASSWORD=""
  set -f
  IFS='&'
  for field in $body; do
    value=${field#*=}
    case "${field%%=*}" in
      action) ACTION=$value ;;
      macs) MACS=$value ;;
      net) NET=$value ;;
      open) OPEN=$value ;;
      one) ONE=$value ;;
      to) TO=$value ;;
      let) LET=$value ;;
      all) TOTAL=$value ;;
      id) ID=$value ;;
      value) VALUE=$value ;;
      name) NAME=$value ;;
      phone) PHONE=$value ;;
      pw) PASSWORD=$value ;;
    esac
  done
  unset IFS
  set +f
  ACTION=$(only a-z "$ACTION")
}

# Removes everything that should not be in a field.
clean_fields() {
  local h=""
  MACS=$(only 0-9a-f:, "$(printf '%s' "$MACS" | sed 's/%3A/:/g; s/%2C/,/g')")
  NET=$(only a-z "$NET")
  OPEN=$(only 1 "$OPEN")
  ONE=$(only 1 "$ONE")
  TO=$(only a-z0-9 "$TO")
  LET=$(only a-f0-9 "$LET" | cut -c 1-32)
  ID=$(only v0-9 "$ID")
  TOTAL=$(only 0-9 "$TOTAL" | sed 's/^0*//')
  TOTAL=${TOTAL:-0}
  VALUE=$(plain_text "$VALUE")
  NAME=$(plain_text "$NAME")
  PHONE=$(plain_text "$PHONE")
  # For these, the value is a number, or hours like 2h.
  case "$ACTION" in newvisit | visitdays | letin | move | speed | limit)
    case "$VALUE" in [0-9]*h) h=h ;; esac
    VALUE=$(printf '%s' "$VALUE" | tr -dc 0-9 | sed 's/^0*//' | cut -c 1-6)
    VALUE=${VALUE:-0}$h
    ;;
  esac
}

# Keeps only these characters.
only() {
  case "$2" in
    *[!$1]*) printf '%s' "$2" | tr -dc "$1" ;;
    *) printf '%s' "$2" ;;
  esac
}

plain_text() {
  case "$1" in
    *[!A-Za-z0-9._-]*)
      printf '%s\n' "$1" | tr '+' ' ' | sed "s/%27/'/g; s/%[0-9A-Fa-f][0-9A-Fa-f]//g" |
        tr -dc "A-Za-z0-9 '._-" | cut -c 1-30
      ;;
    *) printf '%.30s' "$1" ;;
  esac
}

json_header() {
  printf 'Status: 200 OK\r\nContent-Type: application/json\r\nCache-Control: no-store\r\n'
}

# A short check. The answer only changes when something on the dashboard changes.
peek() {
  local mark uptime
  mark=$({
    cat "$D/guests" "$FAILS" "$D/blocked" "$D/visits" "$D/names" "$D/devices" "$D/limits" "$D/code" "$KNOCK"
    on_air | sort
  } 2>/dev/null | sha256sum)
  read -r uptime _ </proc/uptime
  json_header
  printf '\r\n{"mark":"%.16s","at":%s,"use":{%s}}\n' "$mark" "$uptime" "$(traffic_json)"
}

[ "$DEMO" = 0 ] || [ -e "$D/code" ] || seed
start
if [ "$REQUEST_METHOD" = POST ]; then
  read_fields
  [ "$DEMO" = 1 ] || check_login
  if [ "$ACTION" = peek ]; then
    peek
    exit 0
  fi
  [ -z "$ACTION" ] || clean_fields
  one_at_a_time
  if [ "$ACTION" = demo ] && [ "$DEMO" = 1 ]; then
    seed
  else
    act
  fi
  json_header
  printf '\r\n'
  state
  exit 0
fi

printf 'Status: 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nX-Frame-Options: DENY\r\n\r\n'
sed "s/@WIFI@/$WIFI_NAME/g; s/@HOME@/@$HOME_IP/g" <<'HTML'
@@HTML@@
HTML
