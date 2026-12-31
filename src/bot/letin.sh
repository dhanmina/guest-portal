# The screens about devices that show a QR.

# Finds a device that is waiting. Sets MAC, LET and NUMBER.
find_waiting() {
  local found
  MAC=$(real_mac "$1")
  found=$(qr_of "$MAC")
  NUMBER=${found%%|*}
  LET=${found#*|}
  [ -n "$LET" ] || {
    echo 'That device is not waiting anymore. Ask them to tap the QR again.'
    back m
    return 1
  }
}

# Buttons to add someone to a group that is here now. Needs what comes before the visit.
add_to_buttons() {
  open_visits | awk -F'|' -v before="$1" -v but="$2" '
    $5 != 1 && tolower($4) != tolower(but) {
      print "Add to " $4 "|" before ":" $1
    }
  ' | head -n 12 | tile
}

who_screen() {
  local name
  find_waiting "$ABOUT" || return
  name=$(cut_name "$(who_is "$MAC")")
  echo "Device <b>$NUMBER</b> is waiting. Who is it?"
  [ -z "$name" ] || row "$name|d:$ABOUT:$name"
  add_to_buttons "a:$ABOUT" "$name"
  row "Type a name|n:$ABOUT"
  back m
}

type_name_screen() {
  find_waiting "$ABOUT" || return
  ask_name "in|$ABOUT"
  echo "Type a name for device <b>$NUMBER</b> and send it."
  back "w:$ABOUT"
}

known_name_screen() {
  find_waiting "$ABOUT" || return
  how_long "$(cut_name "$CHOICE")"
}

is_visiting() { echo "<b>${1#*|}</b> is visiting, $(until_when "$(visit "${1%%|*}" ends)")."; }

# Asks how long this person can stay. Someone who is visiting only needs to be added.
how_long() {
  local device visiting
  device=$(flat "$MAC")
  visiting=$(family "$1" any)
  if [ -n "$visiting" ]; then
    echo "$(is_visiting "$visiting") Add device $NUMBER?"
    row "Add it|a:$device:${visiting%%|*}"
  else
    echo "How long can <b>$1</b> stay?"
    time_choices "l:$device" ":$1"
  fi
  row "Another name|n:$device"
  back "w:$device"
}

add_to_visit_screen() {
  find_waiting "$ABOUT" && find_visit_id "$CHOICE" || return
  let_in "$ID|$VISIT_NAME"
  more
}

let_in_screen() {
  find_waiting "$ABOUT" || return
  VALUE=$CHOICE
  NAME=$(cut_name "$GIVEN_NAME")
  let_in "$(family "$NAME")"
  [ -n "$ERROR" ] || row "Message to send|s:$HOW"
  more
}

# Lets one device in, as a new visit or as part of one. The visit to join is: id|name
let_in() {
  local visit_name=${1#*|}
  TO=${1%%|*}
  [ -z "$TO" ] || NAME=""
  OPEN=""
  ACTION=letin
  act
  if [ -n "$ERROR" ]; then
    echo "$ERROR"
  elif [ -n "$TO" ]; then
    echo "It joined $visit_name, $(until_when "$ENDS")"
  else
    echo "$NAME is online, $(until_when "$ENDS")"
    [ -z "$GONE" ] || echo "Another device with that name went offline."
    echo "Their code: <code>$(visit "$HOW" code)</code>"
  fi
}

one_waiting_screen() {
  find_waiting "$ABOUT" || return
  qr_alert "$MAC"
  if [ "$(open_ones)" = "$MAC" ]; then
    ! tapped_list || set_mode live
    row 'Menu|m'
  else
    row 'Back|W|Menu|m'
  fi
}

all_waiting_screen() {
  local macs
  macs=$(awk -F'|' -v now="$NOW" 'now - $3 < 300 { print $2 }' "$KNOCK" 2>/dev/null)
  if [ -n "$macs" ]; then
    qr_list "$macs"
    ! tapped_list || set_mode live
  else
    echo 'Nobody is waiting now.'
  fi
  row 'Menu|m'
}

# The devices in one message. The "all" buttons only have the number of that list.
saved_list() {
  awk -F'|' -v number="$1" '$1 == number { print $2 }' "$ALERTS.sets" 2>/dev/null | tr ',' ' '
}

# Finds which of them are still waiting. LISTED_MACS has all of them, WAITING_MACS the rest.
find_still_waiting() {
  LISTED_MACS=$(saved_list "$1")
  WAITING_MACS=$(cat "$KNOCK" 2>/dev/null | awk -F'|' -v listed="$LISTED_MACS" -v now="$NOW" '
    file == "blocked" {
      blocked[$1] = 1
      next
    }
    now - $3 < 300 {
      waiting[$2] = 1
    }
    END {
      count = split(listed, mac, " ")
      for (i = 1; i <= count; i++) {
        if ((mac[i] in waiting) && !(mac[i] in blocked)) {
          printf "%s%s", space, mac[i]
          space = " "
        }
      }
    }
  ' file=blocked "$D/blocked" file=knock -)
  [ -n "$WAITING_MACS" ] || {
    echo 'They are not waiting anymore. Ask them to tap the QR again.'
    back m
    return 1
  }
}

numbers() { for mac in $1; do number_of "$mac"; done | commas; }

all_who_screen() {
  find_still_waiting "$ABOUT" || return
  case "$CHOICE" in
    n)
      ask_name "all|$ABOUT"
      echo 'Type one name for all of them, like Miller, and send it.'
      back "A:$ABOUT"
      ;;
    v*)
      find_visit_id "$CHOICE" || return
      let_all_in "$ID"
      ;;
    *)
      echo "Let in <b>all $(echo "$WAITING_MACS" | wc -w)</b>: $(numbers "$WAITING_MACS")"
      echo 'Count them first. They share one visit and one code.'
      add_to_buttons "A:$ABOUT"
      row "Type a name|A:$ABOUT:n"
      back W
      ;;
  esac
}

name_everyone() {
  local visiting
  find_still_waiting "$ABOUT" || return
  visiting=$(family "$1" any)
  if [ -n "$visiting" ]; then
    echo "$(is_visiting "$visiting") Add these devices: $(numbers "$WAITING_MACS")?"
    row "Add them|A:$ABOUT:${visiting%%|*}"
  else
    echo "How long can <b>$1</b> stay?"
    time_choices "L:$ABOUT" ":$1"
  fi
  row "Another name|A:$ABOUT:n"
  back "A:$ABOUT"
}

let_all_in_screen() {
  find_still_waiting "$ABOUT" || return
  VALUE=$CHOICE
  NAME=$(cut_name "$GIVEN_NAME")
  let_all_in
}

# Let in everyone who is waiting: into this visit, or into a new one with the name in NAME.
let_all_in() {
  local id=$1 count=0 listed mac
  PHONE=""
  OPEN=""
  HOLD=1 # One update when everyone is in, not one for each device.
  for mac in $WAITING_MACS; do
    LET=$(qr_of "$mac")
    LET=${LET#*|}
    TO=${id:-new}
    [ -z "$id" ] || NAME=""
    ACTION=letin
    act
    [ -z "$ERROR" ] || {
      echo "$ERROR"
      more
      return
    }
    id=$HOW
    count=$((count + 1))
  done
  HOLD=""
  tell group "$mac"
  echo "<b>$(visit "$id" name)</b>: $(some $count device) online, $(until_when "$(visit "$id" ends)")"
  echo "Their code: <code>$(visit "$id" code)</code>"
  listed=$(echo "$LISTED_MACS" | wc -w)
  [ "$listed" = $count ] || echo "$(some $((listed - count)) device) stopped waiting."
  row "Message to send|s:$id"
  more
}

# The first time it stays quiet for an hour, the second time until midnight. QUIET says which.
not_now() {
  local times last quiet_until
  IFS='|' read -r _ times last quiet_until <<NOT
$(grep "^$1|" "$D/notnow")
NOT
  if [ "${quiet_until:-0}" -le "$NOW" ]; then
    quiet_until=$((NOW + 3600))
    [ "${last:-0}" -lt $((MIDNIGHT - 86400)) ] || quiet_until=$MIDNIGHT
    sed -i "/^$1|/d" "$D/notnow"
    echo "$1|$((${times:-0} + 1))|$NOW|$quiet_until" >>"$D/notnow"
  fi
  [ "$quiet_until" = "$MIDNIGHT" ] && QUIET='until midnight' || QUIET='for 1 hour'
}

# This button is under a waiting device, a visit that ends tonight, and a warning.
not_now_screen() {
  local mac
  case "$ABOUT" in
    v*)
      find_visit_id "$ABOUT" || return
      echo "$VISIT_NAME ends tonight."
      row 'Menu|m'
      ;;
    '')
      echo 'Ignored.'
      row 'Menu|m'
      ;;
    *)
      mac=$(real_mac "$ABOUT") || {
        main_menu
        return
      }
      not_now "$mac"
      alert_over "$mac" no
      echo 'Not now. They only see "No answer yet."'
      echo "No more alerts from this device $QUIET."
      row "Let in|w:$ABOUT"
      more
      ;;
  esac
}

all_not_now_screen() {
  local macs mac
  macs=$(saved_list "$ABOUT")
  [ -n "$macs" ] || {
    main_menu
    return
  }
  for mac in $macs; do not_now "$mac"; done
  alert_over "$macs" no
  echo 'Not now. They only see "No answer yet."'
  echo 'No more alerts from them for a while.'
  more
}
