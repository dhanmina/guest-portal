# The commands you can type. The buttons do the same things.
HELP='<b>/menu</b> Everything, with buttons
<b>/code</b> The daily code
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

visits() {
  L=$(awk -F'|' -v now="$NOW" '$3 > now' "$D/visits")
  [ -n "$L" ] || {
    echo 'No visits right now.'
    return
  }
  echo "$L" | head -n 25 | while IFS='|' read -r _ C E N ONE M; do
    [ "$ONE" = 1 ] && { [ -n "$M" ] && N="$N (one device)" || N="$N (one device, not used yet)"; }
    echo "$N: <code>$C</code>, $(until_when "$E")"
  done
}

# Lists people so I can tap one.
out_list() {
  echo "$1" | head -n 30 | while IFS='|' read -r O _ N M _; do
    [ "$O" = 1 ] && O=connected || O=disconnected
    echo "$N, $O: /out_$(short_id "$M")"
  done
}

# Works with a name, part of a name, or an id from the list.
sign_out() {
  L=$(people)
  [ -n "$L" ] || {
    echo 'Nobody is signed in.'
    return
  }
  [ -n "$1$2" ] || {
    echo '<b>Tap one to sign it out</b>'
    out_list "$L"
    return
  }
  F=$(echo "$L" | awk -F'|' -v n="$1" -v i="$2" '
    {
      m = $4
      gsub(/:/, "", m)
    }
    (i != "" && substr(m, 7) == i) || (n != "" && index(tolower($3), tolower(n))) {
      print
    }
  ')
  case "$(echo "$F" | grep -c .)" in
    0) [ -n "$2" ] && echo 'That device is not signed in anymore.' || echo "Nobody signed in is called $1. See who is: /signout" ;;
    1)
      MACS=$(echo "$F" | cut -d'|' -f4)
      N=$(echo "$F" | cut -d'|' -f3)
      ACTION=signout
      act
      echo "$N is signed out. It needs a code to get back online."
      ;;
    *)
      echo '<b>Which one? Tap it</b>'
      out_list "$F"
      ;;
  esac
}

# Finds the visit with this name.
family() {
  awk -F'|' -v n="$1" -v any="$2" -v now="$NOW" '
    $3 > now && (any || $5 != 1) && tolower($4) == tolower(n) {
      i = $1
      f = $4
    }
    END {
      if (i) {
        print i "|" f
      }
    }
  ' "$D/visits"
}

# Lets one device in, as a new visit or as part of one.
letting() {
  TO=${1%%|*}
  F=${1#*|}
  [ -z "$TO" ] || NAME=""
  OPEN=""
  ACTION=letin
  act
  [ -n "$ERROR" ] && {
    echo "$ERROR"
    return
  }
  [ -z "$TO" ] || {
    echo "It joined $F, $(until_when "$E")"; return
  }
  echo "$NAME is online, $(until_when "$E")"
  [ -z "$GONE" ] || echo "Another device with that name went offline."
  echo "Their code: <code>$(visit "$HOW" 2)</code>"
}

# For example: /let 47 Anna 3
let_in() {
  W=$(waiting)
  N=$(echo "$W" | grep -c .)
  L=$(echo "$W" | while IFS='|' read -r P LET; do
    WHO=$(who_is "$(knocked)")
    echo "<b>$P</b>${WHO:+ $WHO}"
  done | tr '\n' ',' | sed 's/,$//; s/,/, /g')
  [ "$N" -gt 0 ] || {
    echo 'No device is waiting. The guest taps the QR icon on the login page first.'
    return
  }
  [ "$N" = 1 ] && S="1 device is waiting: $L" || S="$N devices are waiting: $L"
  P=""
  case "$1" in [1-9][1-9]) P=$1 ;; esac
  [ -n "$P" ] && shift
  if [ -z "$P" ] && [ "$N" -gt 1 ]; then
    echo "$S"
    echo "Which one is it? Ask for their number, then: /let NUMBER ${*:-Anna 3}"; return
  fi
  [ -n "$P" ] || P=${W%%|*}
  LET=$(echo "$W" | awk -F'|' -v p="$P" '$1 == p { print $2 }')
  [ -n "$LET" ] || {
    echo "No device shows $P now."
    echo "$S"
    return
  }
  WHO=$(who_is "$(knocked)") # A name we already know for this device.
  [ $# -gt 0 ] || {
    echo "$S"
    echo "Let it in: /let $P ${WHO:-Anna} 3"; return
  }
  JOIN=$(family "$*" 1)
  # No days given, but this person is visiting, so add the device to their visit.
  [ -z "$JOIN" ] || set -- "$@" 0
  for VALUE; do :; done # Keep the last word.
  case "${VALUE%h}" in '' | *[!0-9]*)
    echo "For how long? For example: /let $P $* 3"
    echo '3 is 3 days, 1h is 1 hour, 0 is until tonight.'
    return
    ;;
  esac
  NAME=""
  N="$*"
  [ $# -gt 1 ] && NAME=$(echo "${N% *}" | cut -c 1-30 | sed 's/ *$//')
  case "$VALUE" in *h) VALUE=$(echo "${VALUE%h}" | sed 's/^0*//' | cut -c 1-4)h ;; *)
    VALUE=$(echo "$VALUE" | sed 's/^0*//' | cut -c 1-4)
    VALUE=${VALUE:-0}
    ;;
  esac
  NAME=${NAME:-$WHO}
  [ -n "$NAME" ] || {
    echo "Who is it? For example: /let $P Anna 3"
    return
  }
  letting "${JOIN:-$(family "$NAME")}"
}

# Finds a visit by name, or by the start of its name.
find_visit() {
  F=$(awk -F'|' -v n="$1" -v now="$NOW" '
    $3 > now && tolower($4) == tolower(n) {
      print $1 "|" $4
    }
  ' "$D/visits")
  [ -n "$F" ] || F=$(awk -F'|' -v n="$1" -v now="$NOW" '
    $3 > now && index(tolower($4), tolower(n)) == 1 {
      print $1 "|" $4
    }
  ' "$D/visits")
  case "$(echo "$F" | grep -c .)" in 1)
    ID=${F%%|*}
    N=${F#*|}
    ;;
  0)
    echo "No visit is called $1. See all: /visit"
    return 1
    ;;
  *)
    echo "Which one? $(echo "$F" | cut -d'|' -f2 | tr '\n' ',' | sed 's/,$//; s/,/, /g')"
    return 1
    ;;
  esac
}

new_visit() {
  OLD=$(awk -F'|' -v now="$NOW" -v n="$NAME" '
    tolower($4) == tolower(n) && $3 > now {
      print $4 "|" $2 "|" $3
      exit
    }
  ' "$D/visits")
  [ -n "$OLD" ] && {
    IFS='|' read -r N C E <<OLD
$OLD
OLD
    echo "$N already has a code: <code>$C</code>, $(until_when "$E")"
    echo 'Change it in Visits: /menu'
    return
  }
  OPEN=""
  ACTION=newvisit
  act
  [ -n "$ERROR" ] && {
    echo "$ERROR"
    return
  }
  echo "$NAME: <code>$C</code>, $(until_when "$E")"
  [ "$ONE" = 1 ] && echo 'It works on one device at a time. The newest one stays connected.'; return 0
}

answer() {
  TEXT=$(printf '%s' "$1" | head -n 1 | sed 's/ñ/n/g; s/Ñ/N/g' | tr -dc "A-Za-z0-9 '._/@-" | cut -c 1-80 | sed 's/\([0-9]\) *[Hh]\([Oo][Uu][Rr][Ss]\{0,1\}\)\{0,1\} *$/\1h/; s/\([0-9]\) *[Dd]ays\{0,1\} *$/\1/')
  case "$TEXT" in /*) rm -f "$ASK" ;; *)
    typed "$1"
    return
    ;;
  esac
  set -f
  set -- $TEXT
  set +f
  C=$(printf '%s' "${1%%@*}" | tr A-Z a-z)
  [ $# -gt 0 ] && shift
  case "$C" in
    /code | /guest_code)
      echo "<code>$(saved code)</code>"
      echo "Good for $(time_left)"
      ;;
    /menu | /start) main ;;
    /guests) online_menu ;;
    /tries)
      N=$(awk -F'|' -v now="$NOW" -v wait="$WAIT" -v max="$MAX" '
        $2 >= max && now - $3 < wait {
          n++
        }
        END {
          print n + 0
        }
      ' "$FAILS")
      P=0
      paused && P=1
      ACTION=alltries
      act
      case "$N" in
        0) echo "Nobody was locked out. Everyone has $MAX tries." ;;
        1) echo '1 device can try again.' ;;
        *) echo "$N devices can try again." ;;
      esac
      [ $P = 1 ] && echo 'Master and visit codes work again.'
      ;;
    /visit | /visits | /one)
      [ "$C" = /one ] && {
        ONE=1
        W=/one
        X='Anna'
      } || {
        ONE=""
        W=/visit
        X=Miller
      }
      [ $# = 0 ] && {
        [ "$W" = /one ] && {
          echo "Who is it for? For example: /one Anna 3"
          return
        }
        visits_menu
        return
      }
      for VALUE; do :; done # Keep the last word.
      case "${VALUE%h}" in '' | *[!0-9]*)
        echo "For how long? For example: $W $* 3"
        echo '3 is 3 days, 1h is 1 hour.'
        return
        ;;
      esac
      NAME=""
      N="$*"
      [ $# -gt 1 ] && NAME=$(echo "${N% *}" | cut -c 1-30 | sed 's/ *$//')
      case "$VALUE" in *h) VALUE=$(echo "${VALUE%h}" | sed 's/^0*//' | cut -c 1-4)h ;; *)
        VALUE=$(echo "$VALUE" | sed 's/^0*//' | cut -c 1-4)
        VALUE=${VALUE:-0}
        ;;
      esac
      [ -n "$NAME" ] || {
        echo "Who is it for? For example: $W $X 3"
        return
      }
      new_visit
      ;;
    /time) # Changes how long everyone in the visit can stay.
      for VALUE; do :; done
      N="$*"
      case "${VALUE%h}" in '' | *[!0-9]*) VALUE="" ;; esac
      [ $# -gt 1 ] && [ -n "$VALUE" ] || {
        echo 'Which visit, and for how long? For example: /time Miller 5'
        visits
        return
      }
      find_visit "${N% *}" || return
      OPEN=""
      ACTION=visitdays
      act
      [ -n "$ERROR" ] && {
        echo "$ERROR"
        return
      }
      echo "$N: $(until_when "$E")"
      ;;
    /end)
      [ $# -gt 0 ] || {
        echo 'Which visit? For example: /end Miller'
        visits
        return
      }
      find_visit "$*" || return
      K=$(grep -c "|$ID|" "$D/guests")
      echo "End $N? The code stops working$([ "$K" = 0 ] || echo ", and $K $([ "$K" = 1 ] && echo device goes || echo devices go) offline")."
      echo "Tap to end it: /end_${ID#v}"
      ;;
    /end_*)
      ID=v$(echo "${C#/end_}" | tr -dc 0-9)
      N=$(visit "$ID" 4)
      [ -n "$N" ] || {
        echo 'That visit has ended already.'
        return
      }
      ACTION=endvisit
      act
      echo "$N has ended."
      ;;
    /let) let_in "$@" ;;
    /signout) [ $# -gt 0 ] && sign_out "$*" '' || online_menu ;;
    /out_*) sign_out '' "${C#/out_}" ;;
    /help) echo "$HELP" ;;
    *) main ;;
  esac
}
