# The screens about guests who are signed in, blocked or out of tries.

# Finds a device that is signed in.
find_device() {
  local found
  found=$(people | awk -F'|' -v mac="$(real_mac "$1")" 'mac != "" && $4 == mac { print; exit }')
  [ -n "$found" ] || {
    echo 'That device is not signed in anymore.'
    back g
    return 1
  }
  IFS='|' read -r ONLINE ENDS DEVICE_NAME MACS SIGNED_IN_WITH <<FOUND
$found
FOUND
}

guests() {
  local list
  list=$(people)
  [ -n "$list" ] || {
    echo 'Nobody is signed in.'
    return
  }
  echo "<b>Signed in ($(count_lines "$list"))</b>"
  echo "$list" | head -n 30 | while IFS='|' read -r online ends name _ how; do
    echo "$name: $(online_word "$online"), $(until_when "$ends"), $how"
  done
  [ "$(count_lines "$list")" -le 30 ] || echo 'The rest are in the dashboard.'
}

online_menu() {
  local list
  guests
  list=$(people)
  [ -z "$list" ] || echo "$list" | head -n 20 | while IFS='|' read -r _ _ name mac _; do
    echo "$name|g:$(flat "$mac")"
  done | tile
  back m
}

device_screen() {
  [ -n "$ABOUT" ] || {
    online_menu
    return
  }
  find_device "$ABOUT" || return
  echo "<b>$DEVICE_NAME</b>"
  echo "$(online_word "$ONLINE" | sed 's/^c/C/; s/^d/D/'), $(until_when "$ENDS")"
  echo "Signed in with: $SIGNED_IN_WITH"
  data_today
  row "Rename|r:$ABOUT|Move to a visit|j:$ABOUT"
  row "Sign out|o:$ABOUT|Block|b:$ABOUT"
  back g
}

data_today() {
  [ -e "$USE" ] || return
  awk -F'|' -v mac="$MACS" -v day="$(date +%Y%m%d)" '
    $1 == mac {
      bytes = ($2 == day) ? $3 : 0
      if (bytes >= 1e9) {
        printf "Data today: %.1f GB\n", bytes / 1e9
      } else {
        printf "Data today: %.0f MB\n", bytes / 1e6
      }
    }
  ' "$USE"
}

sign_out_screen() {
  find_device "$ABOUT" || return
  if [ "$CHOICE" = y ]; then
    ID=""
    undo_keep
    ACTION=signout
    act
    echo "$DEVICE_NAME is signed out."
    row "Undo|U:$NOW"
    back g
  else
    echo "Sign out <b>$DEVICE_NAME</b>? It needs a code to get back online."
    row "Yes, sign out|o:$ABOUT:y|No|g:$ABOUT"
    row 'Menu|m'
  fi
}

block_screen() {
  local name go_back=m
  MACS=$(real_mac "$ABOUT") && ! grep -qx "$MACS" "$D/blocked" || {
    echo 'That device is blocked already.'
    back p
    return
  }
  name=$(name_of "$MACS")
  if [ "$CHOICE" = y ]; then
    ID=""
    undo_keep
    ACTION=block
    act
    echo "$name is blocked.$NOTE"
    row "Undo|U:$NOW|Blocked list|p"
    more
    return
  fi
  echo "Block <b>$name</b>? It cannot use $WIFI_NAME until you unblock it."
  ! grep -q "|$MACS|" "$KNOCK" 2>/dev/null || go_back=q:$ABOUT
  ! grep -q "^$MACS|" "$D/guests" || go_back=g:$ABOUT
  row "Yes, block|b:$ABOUT:y|No|$go_back"
  [ $go_back = m ] || row 'Menu|m'
}

blocked_menu() {
  [ -s "$D/blocked" ] || {
    echo 'Nobody is blocked.'
    back m
    return
  }
  echo '<b>Blocked</b>'
  echo 'Tap one to unblock it.'
  head -n 30 "$D/blocked" | while read -r mac; do echo "$(name_of "$mac")|u:$(flat "$mac")"; done | tile
  back m
}

unblock_screen() {
  MACS=$(real_mac "$ABOUT") || {
    blocked_menu
    return
  }
  ACTION=unblock
  act
  echo "$(name_of "$MACS") can use $WIFI_NAME again. It still needs a code."
  back p
}

move_screen() {
  find_device "$ABOUT" || return
  if [ -n "$CHOICE" ]; then
    find_visit_id "$CHOICE" || return
    TO=$ID
    NAME=""
    ACTION=move
    act
    echo "${ERROR:-$DEVICE_NAME moved to $VISIT_NAME, $(until_when "$ENDS").}"
  else
    where_to
  fi
  back "g:$ABOUT"
}

where_to() {
  local current choices
  current=$(awk -F'|' -v mac="$MACS" '$1 == mac { print $3 }' "$D/guests")
  choices=$(open_visits | awk -F'|' -v about="$ABOUT" -v current="$current" '
    $1 != current {
      print $4 "|j:" about ":" $1
    }
  ' | head -n 20)
  if [ -n "$choices" ]; then
    echo "Move <b>$DEVICE_NAME</b> to which visit?"
    echo 'It stays online, for as long as that visit.'
    echo "$choices" | tile
  else
    echo 'There is no other visit to move it to.'
  fi
}

rename_device_to() {
  find_device "$ABOUT" || return
  ACTION=name
  VALUE=$1
  act
  echo "$DEVICE_NAME is now <b>$1</b>."
  back "g:$ABOUT"
}

# How many devices have no tries left now.
locked_out() {
  awk -F'|' -v now="$NOW" -v wait="$WAIT" -v max="$MAX" '
    $2 >= max && now - $3 < wait {
      count++
    }
    END {
      print count + 0
    }
  ' "$FAILS"
}

tries_back_screen() {
  MACS=$(real_mac "$ABOUT") || {
    main_menu
    return
  }
  ACTION=tries
  act
  echo "$(name_of "$MACS") has $MAX tries again."
  row 'Menu|m'
}

everyone_tries_screen() {
  forget_tries
  echo "Everyone has $MAX tries again."
  back m
}
