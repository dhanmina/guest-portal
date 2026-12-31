# What the buttons do. A button sends a letter, then what it is about, for example: g:aa0000000001
# Old messages still have old buttons, so don't change the letters.
row() { echo "#KB $1"; }

# The Back and Menu buttons.
back() {
  [ "$1" = m ] && row 'Menu|m' || row "Back|$1|Menu|m"
}

# Puts two buttons on each row.
tile() {
  awk -F'|' '
    {
      start = NR % 2 ? (NR > 1 ? "\n" : "") "#KB " : "|"
      printf "%s%s|%s", start, $1, $2
    }
    END {
      if (NR) {
        print ""
      }
    }
  '
}

# Buttons for how long someone can stay. Needs what comes before the time, and what comes after.
time_choices() {
  echo "1 hour|$1:1h$2
Until tonight|$1:0$2
1 day|$1:1$2
3 days|$1:3$2
5 days|$1:5$2
7 days|$1:7$2" | tile
}

# TAPPED is the message with the button I tapped. Checks if it is the list of waiting devices.
tapped_list() {
  [ -n "$TAPPED" ] && [ "$TAPPED" = "$(cut -d'|' -f1 "$GROUP" 2>/dev/null)" ]
}

# Who else is waiting, and the menu button.
more() {
  local count
  count=$(open_ones | grep -c .)
  [ "$count" = 0 ] && row 'Menu|m' || row "Waiting ($count)|W|Menu|m"
  ! tapped_list || set_mode closed
}

# Remembers which name I am asked to type.
ask_name() { echo "$1|$NOW" >"$ASK"; }

# Runs when a button is tapped.
tap() {
  rm -f "$ASK"
  # I am using this message now, so alerts must not change it.
  ! tapped_list || set_mode mine
  IFS=: read -r KEY ABOUT CHOICE GIVEN_NAME <<TAP
$(printf '%s' "$1" | head -n 1 | tr -dc "A-Za-z0-9 '._:-" | cut -c 1-64)
TAP
  case "$KEY" in
    # Devices
    g) device_screen ;;
    o) sign_out_screen ;;
    b) block_screen ;;
    u) unblock_screen ;;
    p) blocked_menu ;;
    j) move_screen ;;
    y) tries_back_screen ;;
    x) everyone_tries_screen ;;
    r) rename_screen ;;
    # Visits
    v) visit_screen ;;
    s) message_screen ;;
    t) time_screen ;;
    e) end_screen ;;
    k) new_visit_screen ;;
    c) create_visit_screen ;;
    # Devices with a QR
    w) who_screen ;;
    n) type_name_screen ;;
    d) known_name_screen ;;
    a) add_to_visit_screen ;;
    l) let_in_screen ;;
    q) one_waiting_screen ;;
    W) all_waiting_screen ;;
    A) all_who_screen ;;
    L) let_all_in_screen ;;
    z) not_now_screen ;;
    Z) all_not_now_screen ;;
    # The rest
    N) new_code_screen ;;
    U) undo "$ABOUT" ;;
    h) mute_screen ;;
    *) main_menu ;;
  esac
}

main_menu() {
  local waiting_now count signed_in blocked mute
  waiting_now=$(waiting)
  count=$(count_lines "$waiting_now")
  signed_in=$(people | grep -c .)
  blocked=$(grep -c . "$D/blocked")
  echo "<b>$WIFI_NAME</b>"
  echo "Daily code: <code>$(saved code)</code>"
  echo "$signed_in signed in$([ "$count" = 0 ] || echo ", $count waiting")"
  if muted; then
    echo "QR alerts are off until $(clock_time "$(cat "$MUTE")")"
    mute='Turn on QR alerts|h:0'
  else
    mute='Mute 1 hour|h:1'
  fi
  if [ "$count" -gt 3 ]; then
    row "Waiting ($count)|W"
  else
    let_in_buttons "$waiting_now"
  fi
  row "Signed in ($signed_in)|g|Visits ($(open_visits | grep -c .))|v"
  row 'New visit|k|Message to send|s:daily'
  [ "$blocked" = 0 ] && row "$mute" || row "Blocked ($blocked)|p|$mute"
  row 'New code|N|Refresh|m'
  if too_many || [ "$(locked_out)" -gt 0 ]; then row 'Give tries back|x'; fi
}

let_in_buttons() {
  local mac name
  echo "$1" | while IFS='|' read -r number LET; do
    [ -n "$number" ] || continue
    mac=$(knocked)
    name=$(cut_name "$(who_is "$mac")")
    row "Let in $number${name:+, $name}|w:$(flat "$mac")"
  done
}

new_code_screen() {
  if [ "$ABOUT" = y ]; then
    ACTION=newcode
    act
    echo "The new daily code: <code>$(saved code)</code>"
    echo "Good for $(time_left)"
    row 'Message to send|s:daily'
    back m
  else
    echo 'Make a new daily code? The old one stops working.'
    echo 'Guests who are already signed in stay online.'
    row 'Yes, new code|N:y|No|m'
  fi
}

mute_screen() {
  [ "$ABOUT" = 1 ] && echo $((NOW + 3600)) >"$MUTE" || rm -f "$MUTE"
  main_menu
}

# Runs when I type a name that the bot asked for.
typed() {
  local asked_at name
  # Answer in a new message, so alerts can use the old one again.
  ! grep -q '|mine$' "$GROUP" 2>/dev/null || set_mode closed
  ASKED_FOR=""
  ABOUT=""
  asked_at=""
  [ ! -e "$ASK" ] || IFS='|' read -r ASKED_FOR ABOUT asked_at <"$ASK"
  rm -f "$ASK"
  [ -n "$asked_at" ] && [ $((NOW - asked_at)) -lt 600 ] || {
    main_menu
    return
  }
  name=$(cut_name "$1")
  [ -n "$name" ] || {
    ask_again 'Use letters and numbers for the name. Type it again.' m
    return
  }
  case "$ASKED_FOR" in
    in) ! find_waiting "$ABOUT" || how_long "$name" ;;
    all) name_everyone "$name" ;;
    device) rename_device_to "$name" ;;
    visit) rename_visit_to "$name" ;;
    *) name_new_visit "$name" ;;
  esac
}

ask_again() {
  ask_name "$ASKED_FOR|$ABOUT"
  echo "$1"
  back "$2"
}

rename_screen() {
  case "$ABOUT" in
    v*)
      find_visit_id "$ABOUT" || return
      ask_name "visit|$ABOUT"
      echo "Type a new name for <b>$VISIT_NAME</b> and send it."
      back "v:$ABOUT"
      ;;
    *)
      find_device "$ABOUT" || return
      ask_name "device|$ABOUT"
      echo "Type a new name for <b>$DEVICE_NAME</b> and send it."
      back "g:$ABOUT"
      ;;
  esac
}
