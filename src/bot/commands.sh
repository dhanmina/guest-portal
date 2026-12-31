# The commands you can type. The buttons do the same things.
HELP='<b>/menu</b> Everything, with buttons
<b>/code</b> The daily code
<b>/newcode</b> Make a new daily code
<b>/guests</b> Who is signed in
<b>/tries</b> Give everyone their tries back
<b>/let 47 Anna 3</b> Let in the device that shows 47
<b>/one Anna 3</b> A code for one device, 3 days
<b>/visit Miller 3</b> A code for a group, 3 days
<b>/visit</b> All visit codes
<b>/time Miller 5</b> Change how long a visit stays
<b>/end Miller</b> End a visit
Use 1h in place of the days for 1 hour
<b>/signout</b> Sign out a device'

# Makes "2 hours" and "3 days" short, and leaves out characters the router cannot use.
clean_message() {
  printf '%s' "$1" | head -n 1 | sed 's/ñ/n/g; s/Ñ/N/g' | tr -dc "A-Za-z0-9 '._/@-" | cut -c 1-80 | sed '
    s/\([0-9]\) *[Hh]\([Oo][Uu][Rr][Ss]\{0,1\}\)\{0,1\} *$/\1h/
    s/\([0-9]\) *[Dd]ays\{0,1\} *$/\1/'
}

# Runs for every message I type. Without a slash, it is a name that the bot asked for.
answer() {
  local text command
  text=$(clean_message "$1")
  case "$text" in
    /*) rm -f "$ASK" ;;
    *)
      typed "$1"
      return
      ;;
  esac
  set -f
  set -- $text
  set +f
  command=$(printf '%s' "${1%%@*}" | tr A-Z a-z)
  shift
  case "$command" in
    /code | /guest_code)
      echo "<code>$(saved code)</code>"
      echo "Good for $(time_left)"
      ;;
    /newcode)
      ABOUT=""
      new_code_screen
      ;;
    /guests) online_menu ;;
    /tries) tries_command ;;
    /visit | /visits) visit_command "$@" ;;
    /one) one_command "$@" ;;
    /time) time_command "$@" ;;
    /end) end_command "$@" ;;
    /end_*) end_now_command "${command#/end_}" ;;
    /let) let_command "$@" ;;
    /signout) [ $# -gt 0 ] && sign_out "$*" '' || online_menu ;;
    /out_*) sign_out '' "${command#/out_}" ;;
    /help) echo "$HELP" ;;
    *) main_menu ;;
  esac
}

# Splits "Anna 3" into NAME and VALUE. Fails when the last word is not a time.
name_and_time() {
  local words="$*"
  for VALUE; do :; done # Keep the last word.
  case "${VALUE%h}" in '' | *[!0-9]*) return 1 ;; esac
  NAME=""
  [ $# -lt 2 ] || NAME=$(echo "${words% *}" | cut -c 1-30 | sed 's/ *$//')
  case "$VALUE" in
    *h) VALUE=$(short_number "${VALUE%h}")h ;;
    *)
      VALUE=$(short_number "$VALUE")
      VALUE=${VALUE:-0}
      ;;
  esac
}

short_number() { echo "$1" | sed 's/^0*//' | cut -c 1-4; }

visits() {
  local list
  list=$(open_visits)
  [ -n "$list" ] || {
    echo 'No visits right now.'
    return
  }
  echo "$list" | head -n 25 | while IFS='|' read -r _ code ends name one mac; do
    if [ "$one" = 1 ]; then
      [ -n "$mac" ] && name="$name (one device)" || name="$name (one device, not used yet)"
    fi
    echo "$name: <code>$code</code>, $(until_when "$ends")"
  done
}

tries_command() {
  local count was_slow=0
  count=$(locked_out)
  ! too_many || was_slow=1
  ACTION=alltries
  act
  case "$count" in
    0) echo "Nobody was locked out. Everyone has $MAX tries." ;;
    1) echo '1 device can try again.' ;;
    *) echo "$count devices can try again." ;;
  esac
  [ $was_slow = 0 ] || echo 'Codes are checked at full speed again.'
}

visit_command() {
  [ $# -gt 0 ] || {
    visits_menu
    return
  }
  ONE=""
  typed_visit '/visit' 'Miller' "$@"
}

one_command() {
  [ $# -gt 0 ] || {
    echo 'Who is it for? For example: /one Anna 3'
    return
  }
  ONE=1
  typed_visit '/one' 'Anna' "$@"
}

# Needs the command and a name for the examples, then what was typed.
typed_visit() {
  local command=$1 example=$2
  shift 2
  name_and_time "$@" || {
    echo "For how long? For example: $command $* 3"
    echo '3 is 3 days, 1h is 1 hour.'
    return
  }
  [ -n "$NAME" ] || {
    echo "Who is it for? For example: $command $example 3"
    return
  }
  new_visit
}

# Finds a visit by name, or by the start of its name.
find_visit() {
  local found
  found=$(open_visits | awk -F'|' -v name="$1" 'tolower($4) == tolower(name) { print $1 "|" $4 }')
  [ -n "$found" ] ||
    found=$(open_visits | awk -F'|' -v name="$1" 'index(tolower($4), tolower(name)) == 1 { print $1 "|" $4 }')
  case "$(count_lines "$found")" in
    0)
      echo "No visit is called $1. See all: /visit"
      return 1
      ;;
    1)
      ID=${found%%|*}
      VISIT_NAME=${found#*|}
      ;;
    *)
      echo "Which one? $(echo "$found" | cut -d'|' -f2 | commas)"
      return 1
      ;;
  esac
}

time_command() {
  local words="$*"
  for VALUE; do :; done # Keep the last word.
  case "${VALUE%h}" in '' | *[!0-9]*) VALUE="" ;; esac
  [ $# -gt 1 ] && [ -n "$VALUE" ] || {
    echo 'Which visit, and for how long? For example: /time Miller 5'
    visits
    return
  }
  find_visit "${words% *}" || return
  OPEN=""
  ACTION=visitdays
  act
  echo "${ERROR:-$VISIT_NAME: $(until_when "$ENDS")}"
}

end_command() {
  [ $# -gt 0 ] || {
    echo 'Which visit? For example: /end Miller'
    visits
    return
  }
  find_visit "$*" || return
  echo "End $VISIT_NAME? The code stops working$(goes_offline "$(grep -c "|$ID|" "$D/guests")")."
  echo "Tap to end it: /end_${ID#v}"
}

end_now_command() {
  local name
  ID=v$(echo "$1" | tr -dc 0-9)
  name=$(visit "$ID" name)
  [ -n "$name" ] || {
    echo 'That visit has ended already.'
    return
  }
  ACTION=endvisit
  act
  echo "$name has ended."
}

# Lists people so I can tap one.
out_list() {
  echo "$1" | head -n 30 | while IFS='|' read -r online _ name mac _; do
    echo "$name, $(online_word "$online"): /out_$(short_id "$mac")"
  done
}

# Works with a name, part of a name, or an id from the list.
sign_out() {
  local list found name
  list=$(people)
  [ -n "$list" ] || {
    echo 'Nobody is signed in.'
    return
  }
  found=$(echo "$list" | awk -F'|' -v name="$1" -v id="$2" '
    {
      mac = $4
      gsub(/:/, "", mac)
    }
    (id != "" && substr(mac, 7) == id) || (name != "" && index(tolower($3), tolower(name))) {
      print
    }
  ')
  case "$(count_lines "$found")" in
    0)
      if [ -n "$2" ]; then
        echo 'That device is not signed in anymore.'
      else
        echo "Nobody signed in is called $1. See who is: /signout"
      fi
      ;;
    1)
      MACS=$(echo "$found" | cut -d'|' -f4)
      name=$(echo "$found" | cut -d'|' -f3)
      ACTION=signout
      act
      echo "$name is signed out. It needs a code to get back online."
      ;;
    *)
      echo '<b>Which one? Tap it</b>'
      out_list "$found"
      ;;
  esac
}

# "2 devices are waiting: 43 Anna, 47". Needs the lines from waiting.
who_waits() {
  local count name list
  count=$(count_lines "$1")
  list=$(echo "$1" | while IFS='|' read -r number LET; do
    name=$(who_is "$(knocked)")
    echo "<b>$number</b>${name:+ $name}"
  done | commas)
  [ "$count" = 1 ] && echo "1 device is waiting: $list" || echo "$count devices are waiting: $list"
}

# For example: /let 47 Anna 3
let_command() {
  local waiting_now number="" known visiting
  waiting_now=$(waiting)
  [ -n "$waiting_now" ] || {
    echo 'No device is waiting. The guest taps the QR icon on the login page first.'
    return
  }
  case "$1" in
    [1-9][1-9])
      number=$1
      shift
      ;;
  esac
  if [ -z "$number" ]; then
    [ "$(count_lines "$waiting_now")" = 1 ] || {
      who_waits "$waiting_now"
      echo "Which one is it? Ask for their number, then: /let NUMBER ${*:-Anna 3}"
      return
    }
    number=${waiting_now%%|*}
  fi
  LET=$(echo "$waiting_now" | awk -F'|' -v number="$number" '$1 == number { print $2 }')
  [ -n "$LET" ] || {
    echo "No device shows $number now."
    who_waits "$waiting_now"
    return
  }
  known=$(who_is "$(knocked)")
  [ $# -gt 0 ] || {
    who_waits "$waiting_now"
    echo "Let it in: /let $number ${known:-Anna} 3"
    return
  }
  # No time given, but this person is visiting, so add the device to their visit.
  visiting=$(family "$*" any)
  [ -z "$visiting" ] || set -- "$@" 0
  name_and_time "$@" || {
    echo "For how long? For example: /let $number $* 3"
    echo '3 is 3 days, 1h is 1 hour, 0 is until tonight.'
    return
  }
  NAME=${NAME:-$known}
  [ -n "$NAME" ] || {
    echo "Who is it? For example: /let $number Anna 3"
    return
  }
  let_in "${visiting:-$(family "$NAME")}"
}
