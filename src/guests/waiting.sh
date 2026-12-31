# Devices that show a QR, and the Telegram alerts about them.
# Everyone who is waiting goes in one message, so a family is one alert and not five.
#
#   knock:       secret|mac|time|number on their screen
#   knock-old:   mac|name|time      (they typed an old code, so we can guess their name)
#   alerts:      mac|since|open, in, gone, no or blocked|number|1 if I was told|message id
#   group:       message id|last alert|live, mine or closed      (mine: I am using it now)
KNOCK=${GUEST_DIR:-/tmp}/guest-knock
[ "$DEMO" = 1 ] && KNOCK=$D/knock
TYPED=$KNOCK-old
ALERTS=${GUEST_DIR:-/tmp}/guest-alerts
GROUP=${GUEST_DIR:-/tmp}/guest-group
TOLD=${GUEST_DIR:-/tmp}/guest-told
MUTE=${GUEST_DIR:-/tmp}/guest-mute

# Everyone who is waiting now, as: number|secret
waiting() {
  awk -F'|' -v now="$NOW" 'now - $3 < 300 { print $4 "|" $1 }' "$KNOCK" 2>/dev/null
}

# The QR this device is showing now, as: number|secret
qr_of() {
  awk -F'|' -v mac="$1" -v now="$NOW" '
    mac != "" && $2 == mac && now - $3 < 300 {
      print $4 "|" $1
      exit
    }
  ' "$KNOCK" 2>/dev/null
}

# The device that shows the QR in LET.
knocked() {
  awk -F'|' -v secret="$LET" -v now="$NOW" '
    secret != "" && $1 == secret && now - $3 < 600 {
      print $2
    }
  ' "$KNOCK" 2>/dev/null
}

typed_by() {
  awk -F'|' -v mac="$1" -v now="$NOW" '
    $1 == mac && now - $3 < 900 {
      name = $2
    }
    END {
      print name
    }
  ' "$TYPED" 2>/dev/null
}

# The best name we have for this device.
who_is() {
  local name
  name=$(typed_by "$1")
  if [ -n "$name" ]; then
    echo "$name"
  else
    awk -F'|' -v mac="$1" '$1 == mac { print $2; exit }' "$D/names"
  fi
}

bot_on() { [ "$TELEGRAM" = 1 ] && [ "$DEMO" = 0 ] && [ -s "$D/bot" ]; }
muted() { [ "$(cat "$MUTE" 2>/dev/null || echo 0)" -gt "$NOW" ]; }

# Send the message, but don't wait for it.
tell() {
  bot_on || return 0
  ("${GUEST_BOT:-/usr/bin/guestbot}" notify "$@" >/dev/null 2>&1 </dev/null 9>&- &)
}

# Sends a message only once a day.
tell_once() {
  local today
  today="$*|$TODAY"
  grep -qxF "$today" "$TOLD" 2>/dev/null && return 0
  echo "$today" >>"$TOLD"
  tell "$@"
}

# Checks if I said "Not now", so it stays quiet.
told_not_now() {
  local until
  until=$(awk -F'|' -v mac="$1" '$1 == mac { until = $4 } END { print until + 0 }' "$D/notnow")
  [ "$until" -gt "$NOW" ]
}

# A device is showing a QR, so tell me. Needs the device and its number.
alert() {
  local since state heard
  bot_on || return 0
  touch "$ALERTS"
  IFS='|' read -r _ since state _ heard _ <<ALERT
$(grep "^$1|" "$ALERTS")
ALERT
  [ "$state" != open ] || return 0
  ! muted || return 0
  ! told_not_now "$1" || return 0
  # It came back within 15 minutes, so no new alert.
  if [ "$state" != gone ] || [ $((NOW - since)) -ge 900 ]; then
    since=$NOW
    heard=0
  fi
  sed -i "/^$1|/d" "$ALERTS"
  echo "$1|$since|open|$2|$heard|" >>"$ALERTS"
  tell group
}

# These devices stopped waiting. The reason is in, gone, no or blocked.
alert_over() {
  local mac state message updated=" "
  for mac in $(echo "$1" | tr ',' ' '); do
    case "$2" in in | blocked) [ ! -s "$D/notnow" ] || sed -i "/^$mac|/d" "$D/notnow" ;; esac
    [ -s "$ALERTS" ] || continue
    state=$(grep "^$mac|" "$ALERTS" | cut -d'|' -f3)
    case "$state>$2" in
      "open>"* | "no>in" | "no>blocked") ;;
      *) continue ;;
    esac
    sed -i "s/^\($mac|[0-9]*|\)$state|/\1$2|/" "$ALERTS"
    message=$(grep "^$mac|" "$ALERTS" | cut -d'|' -f6)
    # Update each message only once.
    case "$updated" in *" ${message:-none} "*) continue ;; esac
    updated="$updated${message:-none} "
    [ -n "$HOLD" ] || tell group "$mac"
  done
  return 0
}
