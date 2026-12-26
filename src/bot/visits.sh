# The screens about visits.

# Finds a visit by its id. Sets ID, VISIT_NAME and ENDS.
find_visit_id() {
  ID=$1
  ENDS=$(visit "$ID" ends)
  VISIT_NAME=$(visit "$ID" name)
  [ "${ENDS:-0}" -gt "$NOW" ] || {
    echo 'That visit has ended.'
    back v
    return 1
  }
}

visits_menu() {
  local list
  list=$(open_visits)
  if [ -n "$list" ]; then
    echo '<b>Visits</b>'
    echo "$list" | head -n 20 | awk -F'|' '{ print $4 "|v:" $1 }' | tile
  else
    echo 'No visits right now.'
  fi
  [ "$(count_lines "$list")" -le 20 ] || echo 'The rest are in the dashboard.'
  row 'New visit|k'
  back m
}

visit_screen() {
  local used
  [ -n "$ABOUT" ] || {
    visits_menu
    return
  }
  find_visit_id "$ABOUT" || return
  echo "<b>$VISIT_NAME</b>"
  echo "Code: <code>$(visit "$ID" code)</code>"
  until_when "$ENDS" | sed 's/^u/U/; s/^n/N/'
  if one_device "$ID"; then
    echo 'Works on one device at a time'
    used=$(echo "$(visit "$ID" earlier) $(visit "$ID" lost)" | wc -w)
    [ "$used" -lt 2 ] || echo "Used on $used devices so far"
  fi
  echo
  visit_devices
  row "Message to send|s:$ID"
  row "Change time|t:$ID|Rename|r:$ID"
  row "End visit|e:$ID"
  back v
}

visit_devices() {
  local macs
  macs=$(awk -F'|' -v id="$ID" -v now="$NOW" '$3 == id && $2 > now { print $1 }' "$D/guests")
  [ -n "$macs" ] || {
    echo 'No device yet'
    return
  }
  people | while IFS='|' read -r online _ name mac _; do
    ! echo "$macs" | grep -qx "$mac" || echo "$name: $(online_word "$online")"
  done | head -n 20
}

# A message I can send to a guest.
message_screen() {
  local code
  if [ "$ABOUT" = daily ]; then
    code=$(saved code)
  else
    find_visit_id "$ABOUT" || return
    code=$(visit "$ID" code)
  fi
  echo '#NEW'
  echo "Wi-Fi: $WIFI_NAME"
  echo "Code: <code>$code</code>"
}

time_screen() {
  find_visit_id "$ABOUT" || return
  if [ -n "$CHOICE" ]; then
    VALUE=$CHOICE
    OPEN=""
    ACTION=visitdays
    act
    echo "${ERROR:-<b>$VISIT_NAME</b> can stay $(until_when "$ENDS").}"
  else
    echo "How long can <b>$VISIT_NAME</b> stay, from now?"
    time_choices "t:$ID" ''
  fi
  back "v:$ID"
}

end_screen() {
  find_visit_id "$ABOUT" || return
  if [ "$CHOICE" = y ]; then
    MACS=""
    undo_keep
    ACTION=endvisit
    act
    echo "$VISIT_NAME has ended."
    row "Undo|U:$NOW"
    back v
    return
  fi
  echo "End <b>$VISIT_NAME</b>? The code stops working$(goes_offline "$(grep -c "|$ID|" "$D/guests")")."
  row "Yes, end it|e:$ID:y|No|v:$ID"
  row 'Menu|m'
}

rename_visit_to() {
  find_visit_id "$ABOUT" || return
  NAME=$1
  ACTION=visitname
  act
  if [ -n "$ERROR" ]; then
    ask_again "$NAME already has a visit. Type another name." "v:$ABOUT"
  else
    echo "$VISIT_NAME is now <b>$NAME</b>. The code is the same."
    back "v:$ABOUT"
  fi
}

# First ask if it is for a group or for one device, then for a name, then for how long.
new_visit_screen() {
  case "$ABOUT" in
    g)
      ask_name 'new|g'
      echo 'Type a name for the group and send it.'
      back k
      ;;
    1)
      ask_name 'new|1'
      echo 'Who is it for? Type the name and send it.'
      back k
      ;;
    *)
      echo '<b>New visit</b>'
      echo 'A group shares one code. For one person, the code works on one device at a time.'
      row 'A group|k:g|One device|k:1'
      back m
      ;;
  esac
}

name_new_visit() {
  NAME=$1
  ! name_used || {
    ask_again "$NAME already has a visit. Type another name." k
    return
  }
  echo "How long can <b>$NAME</b> stay?"
  time_choices "c:$ABOUT" ":$NAME"
  back k
}

create_visit_screen() {
  VALUE=${CHOICE:-0}
  NAME=$(cut_name "$GIVEN_NAME")
  [ "$ABOUT" = 1 ] && ONE=1 || ONE=""
  NEW_ID=""
  [ -z "$NAME" ] || new_visit
  [ -z "$NEW_ID" ] || row "Message to send|s:$NEW_ID"
  row 'Menu|m'
}

# Makes the visit, or shows the code when that name has one already.
new_visit() {
  local existing
  existing=$(family "$NAME" any)
  if [ -n "$existing" ]; then
    ID=${existing%%|*}
    echo "${existing#*|} already has a code: <code>$(visit "$ID" code)</code>, $(until_when "$(visit "$ID" ends)")"
    echo 'Change it in Visits: /menu'
    return
  fi
  OPEN=""
  ACTION=newvisit
  act
  [ -z "$ERROR" ] || {
    echo "$ERROR"
    return
  }
  echo "$NAME: <code>$CODE</code>, $(until_when "$ENDS")"
  [ "$ONE" != 1 ] || echo 'It works on one device at a time. The newest one stays connected.'
}
