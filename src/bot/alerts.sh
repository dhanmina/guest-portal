# The messages that the bot sends by itself.
# Send one kind of message: group, outs, many, slow or ends.
notify() {
  local text try
  trap '' HUP
  TOKEN=$(saved bot)
  ME=$(saved bot-owner)
  [ -n "$TOKEN" ] && [ -n "$ME" ] || exit 0
  if [ "$1" = group ]; then
    update_group "$2"
    return
  fi
  text=$(news "$@")
  [ -n "$text" ] || exit 0
  for try in 1 2 3 4 5; do
    [ "$(json "$(send sendMessage "$ME" "$text")" '@.ok')" != true ] || break
    sleep "${TG_WAIT:-60}"
  done
}

news() {
  case "$1" in
    outs)
      echo '<b>Someone may be guessing codes</b>'
      echo "Device: $(name_of "$2")"
      echo "$((MAX * 2)) wrong codes, locked out twice today"
      row "Block|b:$(flat "$2")|Give tries back|y:$(flat "$2")"
      row 'Ignore|z'
      ;;
    many)
      echo '<b>Someone may be guessing codes</b>'
      echo "30 wrong codes today, from $(some "$(cut -d'|' -f1 "$FAILS" | sort -u | grep -c .)" device)." \
        "All codes still work."
      row 'Ignore|z|Menu|m'
      ;;
    slow)
      echo '<b>Someone is guessing codes</b>'
      echo "$MANY wrong codes today. Until midnight, codes from new devices take a few seconds longer to check." \
        "All codes still work, and people who are online stay online."
      row 'Give tries back|x|Menu|m'
      ;;
    ends) ends_tonight "$2" ;;
  esac
}

ends_tonight() {
  local name count
  name=$(visit "$1" name)
  [ -n "$name" ] || return
  count=$(awk -F'|' -v id="$1" -v online=" $(online) " '
    $3 == id && index(online, " " $1 " ") {
      count++
    }
    END {
      print count + 0
    }
  ' "$D/guests")
  echo "<b>$name</b> ends tonight. $(some "$count" device) $([ "$count" = 1 ] && echo is || echo are) connected."
  row "1 more day|t:$1:1|3 more days|t:$1:3"
  row "Let it end|z:$1"
}

open_ones() { awk -F'|' '$3 == "open" { print $1 }' "$ALERTS" 2>/dev/null; }
set_mode() { [ ! -s "$GROUP" ] || sed -i "s/|[a-z]*$/|$1/" "$GROUP"; }

# Changes a message that was sent before.
change_message() {
  [ -z "$2" ] || send editMessageText "$ME" "$2" "&message_id=$1" >/dev/null
}

# No sound at night, from 11 PM to 6 AM.
night() {
  case "$(date +%H)" in 23 | 0[0-5]) echo '&disable_notification=true' ;; esac
}

# Send or update the list of people who are waiting. $1 is the device that changed.
# Lock 7 lets only one message go out at a time. Lock 9 protects the guest files.
update_group() {
  local message sent_at mode waiting_now unheard recent
  exec 7>"$GROUP.lock"
  flock 7
  one_at_a_time
  NOW=$(date +%s)
  touch "$ALERTS" "$GROUP"
  IFS='|' read -r message sent_at mode <"$GROUP"
  waiting_now=$(open_ones)
  unheard=$(grep -c '|open|[0-9]*|0|' "$ALERTS")
  recent=$(awk -v now="$NOW" 'now - $1 < 600' "$GROUP.rang" 2>/dev/null)
  if should_ring; then
    ring
  else
    update_old_messages "$1"
  fi
}

# Someone new is waiting. Ring at most once in 5 minutes, and 5 times in 10 minutes.
should_ring() {
  [ -n "$waiting_now" ] && [ "$unheard" -gt 0 ] || return
  [ "$mode" != live ] || [ $((NOW - sent_at)) -ge 300 ] || return
  [ "$(count_lines "$recent")" -lt 5 ]
}

ring() {
  local text new_message mac later
  text=$(qr_list "$waiting_now")
  exec 9>&-
  new_message=$(json "$(send sendMessage "$ME" "$text" "$(night)")" '@.result.message_id')
  [ -n "$new_message" ] || exit 0 # No internet. It tries again in a minute.
  one_at_a_time
  for mac in $waiting_now; do
    sed -i "s/^\($mac|[^|]*|[^|]*|[^|]*|\).*/\11|$new_message/" "$ALERTS"
  done
  {
    [ -z "$recent" ] || echo "$recent"
    echo "$NOW"
  } >"$GROUP.rang"
  echo "$new_message|$NOW|live" >"$GROUP"
  # Someone left while the message was being sent.
  text=""
  later=$(open_ones)
  [ "$later" = "$waiting_now" ] || text=$(shown "$new_message" "$later")
  exec 9>&-
  change_message "$new_message" "$text"
  [ "$mode" != live ] || change_message "$message" 'The list is in a newer message.
#KB Menu|m'
}

# The message I tapped already shows its answer, so leave that one alone.
update_old_messages() {
  local other text=""
  other=$(grep "^${1:-x}|" "$ALERTS" | cut -d'|' -f6)
  if [ -n "$message" ] && [ "$message" != "$TAPPED" ]; then
    if [ "$mode" = live ] || { [ "$mode" = closed ] && [ -n "$waiting_now" ] && [ "$unheard" = 0 ]; }; then
      text=$(shown "$message" "$waiting_now")
    elif [ "$mode" = closed ] && [ "$other" = "$message" ]; then
      text=$(shown "$message" "")
    fi
    exec 9>&-
    change_message "$message" "$text"
  fi
  if [ -n "$other" ] && [ "$other" != "$message" ] && [ "$other" != "$TAPPED" ]; then
    text=$(results "$other")
    exec 9>&-
    change_message "$other" "$text"
  fi
}

# The text of an old message, as it should look now. Needs the message and who still waits.
shown() {
  local mac
  if [ -n "$2" ]; then
    for mac in $2; do sed -i "s/^\($mac|[^|]*|[^|]*|[^|]*|[^|]*|\).*/\1$1/" "$ALERTS"; done
    qr_list "$2"
    set_mode live
  else
    set_mode closed
    results "$1"
  fi
}

number_of() {
  awk -F'|' -v mac="$1" '
    file == "alerts" && $1 == mac {
      number = $4
    }
    file == "knock" && $2 == mac {
      number = $4
    }
    END {
      print number
    }
  ' file=alerts "$ALERTS" file=knock "$KNOCK" 2>/dev/null
}

# The message for one waiting device.
qr_alert() {
  local device times
  device=$(flat "$1")
  echo '<b>Someone wants to get online</b>'
  echo "Number on their screen: <b>$(number_of "$1")</b>"
  echo "Device: $(call_it "$1")"
  times=$(awk -F'|' -v mac="$1" '$1 == mac { print $2 }' "$D/notnow")
  case "$times" in
    '' | 0) ;;
    1) echo 'You said Not now once before' ;;
    *) echo "You said Not now $times times before" ;;
  esac
  row "Let in|w:$device|Not now|z:$device"
  row "Block|b:$device"
}

# The message for many waiting devices.
qr_list() {
  local number mac
  set -- $1
  [ $# -gt 1 ] || {
    qr_alert "$1"
    return
  }
  # Remember which devices the "all" buttons are for.
  number=$(($(tail -n 1 "$ALERTS.sets" 2>/dev/null | cut -d'|' -f1) + 1))
  [ $number -gt 1 ] || number=$NOW
  echo "$number|$(echo "$*" | tr ' ' ',')" >>"$ALERTS.sets"
  echo "<b>$# devices want to get online</b>"
  for mac in "$@"; do echo "<b>$(number_of "$mac")</b>: $(call_it "$mac")"; done | head -n 30
  row "Let in all $#|A:$number"
  for mac in "$@"; do echo "$(number_of "$mac")|q:$(flat "$mac")"; done | head -n 30 | tile
  row "Not now|Z:$number"
}

# Shows what happened to everyone in that message.
results() {
  local name
  awk -F'|' -v message="$1" '$6 == message { print $1 "|" $3 "|" $4 }' "$ALERTS" | head -n 30 |
    while IFS='|' read -r mac state number; do
      name=$(call_it "$mac")
      case "$state" in
        in) echo "$name is online. ($number)" ;;
        gone) echo "$name is no longer waiting. ($number)" ;;
        blocked) echo "$name is blocked. ($number)" ;;
        no) echo "$name: Not now. ($number)" ;;
        *) echo "$name is still waiting. ($number)" ;;
      esac
    done
  row 'Menu|m'
}
