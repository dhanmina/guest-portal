# Everything the dashboard and the bot can do. Fill in what the action needs, then call act.
#
#   ACTION   what to do                    ID       a visit
#   MACS     devices, with commas          TO       the visit to join, or "new"
#   NAME     a new name                    ONE      1 for a visit on one device
#   VALUE    days, hours, a code, Mbps     OPEN     1 for no end date
#   LET      the secret in a QR
#
# After it, ERROR says what went wrong. NOTE, CODE, ENDS and HOW say what was done.
ERROR=""
NOTE=""
ASKED=""
GONE=""

act() {
  # An action that fails, or that does not change who is online, stops here.
  case "$ACTION" in
    '') return ;;
    knocked) show_asked && return ;;
    letin) let_in_device ;;
    move) move_devices ;;
    signout) sign_out_devices ;;
    block) block_devices ;;
    unblock) drop_devices "$D/blocked" ;;
    forget) forget_devices ;;
    name) rename_device ;;
    tries) drop_devices "$FAILS" ;;
    alltries) forget_tries ;;
    newcode) new_daily_code ;;
    master) set_master_code ;;
    newvisit) start_visit ;;
    visitname) rename_visit ;;
    visitdays) change_visit_end ;;
    endvisit) end_visit ;;
    speed) set_guest_speed ;;
    wifi) switch_wifi && return ;;
    adddevice | dropdevice | namedevice | limit) change_device && return ;;
    *) fail "Unknown action." ;;
  esac || return
  apply
  case "$ACTION" in
    signout | endvisit) kick "$MACS" ;;
    block)
      kick "$MACS"
      alert_over "$MACS" blocked
      ;;
    letin | move)
      [ -z "$GONE" ] || kick "$GONE"
      [ "$ACTION" = move ] || alert_over "$MACS" in
      ;;
  esac
}

show_asked() {
  ASKED=$(knocked)
  [ -n "$ASKED" ] || fail "That QR is too old. Open a new one on the device."
}

# The device that shows the QR in LET.
let_in_device() {
  MACS=$(knocked)
  [ -n "$MACS" ] || fail "That QR is too old. Open a new one on the device." || return
  put_online
}

# Devices I ticked, from the guests or the past guests.
move_devices() {
  local mac known=""
  for mac in $(each_mac); do
    ! cat "$D/guests" "$D/seen" | grep -q "^$mac|" || known="$known,$mac"
  done
  MACS=${known#,}
  [ -n "$MACS" ] || fail "Pick a device first." || return
  put_online
}

# Puts the devices in MACS online. An empty TO means a code of their own.
put_online() {
  local mac several=0
  for mac in $(each_mac); do
    ! grep -qx "$mac" "$D/blocked" || fail "You blocked this device. Unblock it first." || return
  done
  case "$MACS" in *,*) several=1 ;; esac
  case "$TO" in
    v*) join_visit ;;
    new) join_new_visit ;;
    *) use_own_code ;;
  esac || return
  GONE=""
  [ $several = 1 ] || hold "$HOW" "$MACS"
  drop_devices "$D/guests"
  for mac in $(each_mac); do echo "$mac|$ENDS|$HOW|$NOW" >>"$D/guests"; done
  if [ -n "$NAME" ]; then
    drop_devices "$D/names"
    echo "$MACS|$NAME" >>"$D/names"
  fi
  arrived
  NOTE="Their code is $(visit "$HOW" code)"
  [ -z "$GONE" ] || NOTE="Another device with that name went offline. $NOTE"
  drop_devices "$FAILS"
  [ ! -e "$KNOCK" ] || rewrite "$KNOCK" -v macs=",$MACS," '!index(macs, "," $2 ",")'
  [ ! -e "$TYPED" ] || drop_devices "$TYPED"
}

join_visit() {
  ENDS=$(visit "$TO" ends)
  [ "${ENDS:-0}" -gt "$NOW" ] || fail "That visit has ended. Pick another one." || return
  HOW=$TO
  [ $several = 0 ] || NAME=""
  # This visit was for one device. Now it takes more, so nobody goes offline.
  rewrite "$D/visits" -v id="$HOW" -v mac="$MACS" -v several=$several '
    $1 == id && $5 == 1 && (several || $6 != "" && $6 != mac) {
      $5 = $6 = $7 = $8 = ""
    }
    {
      print
    }
  '
}

# The visit gets the name in NAME, and the device the one in PHONE.
join_new_visit() {
  ONE=""
  start_visit || return
  HOW=$NEW_ID
  [ $several = 1 ] && NAME="" || NAME=$PHONE
}

# Use the code this device or this name already has, if there is one.
use_own_code() {
  [ -n "$NAME" ] && [ $several = 0 ] || fail "Give the device a name first." || return
  ! name_used "" groups_only || return
  visit_end || return
  HOW=$(awk -F'|' -v mac="$MACS" -v name="$NAME" -v now="$NOW" '
    $5 != 1 || $3 <= now {
      next
    }
    $6 == mac {
      by_device = $1
    }
    tolower($4) == tolower(name) {
      by_name = $1
    }
    END {
      print by_device ? by_device : by_name
    }
  ' "$D/visits")
  if [ -z "$HOW" ]; then
    ONE=1
    add_visit
    HOW=$NEW_ID
  fi
  rewrite "$D/visits" -v id="$HOW" -v ends="$ENDS" -v name="$NAME" '
    $1 == id {
      $3 = ends
      $4 = name
      $7 = $8 = ""
    }
    {
      print
    }
  '
}

sign_out_devices() {
  drop_devices "$D/guests"
  left
}

block_devices() {
  change_known_codes
  drop_devices "$D/guests"
  drop_devices "$D/blocked"
  echo "$MACS" | tr ',' '\n' >>"$D/blocked"
  left
}

forget_devices() {
  drop_devices "$D/seen"
  drop_devices "$D/names"
  [ ! -e "$USE" ] || drop_devices "$USE"
}

rename_device() {
  drop_devices "$D/names"
  [ -z "$VALUE" ] || echo "$MACS|$VALUE" >>"$D/names"
}

set_master_code() {
  six_digits "$VALUE" || fail "The master code needs 6 digits." || return
  [ "$VALUE" = "$(saved master)" ] || ! taken "$VALUE" ||
    fail "That code is already in use. Pick a different one." || return
  echo "$VALUE" >"$D/master"
}

start_visit() {
  [ -n "$NAME" ] || fail "Give the visit a name." || return
  ! name_used || return
  visit_end || return
  add_visit
}

rename_visit() {
  local before macs
  before=$(visit "$ID" name)
  [ -n "$NAME" ] && [ -n "$before" ] || fail "Give the visit a name." || return
  ! name_used "$ID" || return
  rewrite "$D/visits" -v id="$ID" -v name="$NAME" '$1 == id { $4 = name } { print }'
  # Some devices are named after their visit, so rename those too.
  macs=$(awk -F'|' -v id="$ID" '$3 == id { printf "%s,", $1 }' "$D/guests")
  rewrite "$D/names" -v macs=",$macs" -v before="$before" -v name="$NAME" '
    index(macs, "," $1 ",") && $2 == before {
      $2 = name
    }
    {
      print
    }
  '
}

change_visit_end() {
  visit_end || return
  rewrite "$D/visits" -v id="$ID" -v ends="$ENDS" '$1 == id { $3 = ends } { print }'
  rewrite "$D/guests" -v id="$ID" -v ends="$ENDS" '$3 == id { $2 = ends } { print }'
}

end_visit() {
  MACS=$(awk -F'|' -v id="$ID" '$3 == id { printf "%s%s", comma, $1; comma = "," }' "$D/guests")
  [ -z "$ID" ] || retire '$1 == id'
  [ -z "$MACS" ] || sign_out_devices
}

# VALUE is for each guest, TOTAL for all of them together.
set_guest_speed() {
  [ -n "$(speed_now)" ] || fail "The speed limit file was not found." || return
  [ "$VALUE" -ge 1 ] && [ "$VALUE" -le 100 ] && [ "$TOTAL" -ge 1 ] && [ "$TOTAL" -le 100 ] ||
    fail "Pick 1 to 100 Mbps." || return
  [ "$VALUE" -le "$TOTAL" ] || fail "The limit for everyone must be the bigger number." || return
  speed_set "$VALUE" "$TOTAL" || ERROR="The router did not accept that. The old limits are still on."
}

switch_wifi() {
  case "$VALUE" in
    on | off) ;;
    *) return ;;
  esac
  [ "$(wifi_now)" != "$VALUE" ] || return 0
  wifi_begin "$VALUE" || fail "$WIFI_NAME is still changing. Try again in a minute." || return
  wifi_later
}

# Shows if a Wi-Fi change is still being saved.
turning() {
  [ -e "$BUSY/want" ] || return
  [ $((NOW - $(cat "$BUSY/at" 2>/dev/null || echo "$NOW"))) -le 300 ] && cat "$BUSY/want"
}
