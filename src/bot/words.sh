# Turns times, names and lists into words.
short_day() { date -d "@$1" +'%a, %b %d' | sed 's/ 0/ /'; }

until_when() {
  if [ "$1" -ge 2147000000 ]; then
    echo 'no end date'
  elif [ $((($1 - MIDNIGHT) % 86400)) != 0 ] && [ "$1" -lt $((MIDNIGHT + 86400)) ]; then
    echo "until $(date -d "@$1" +'%I:%M %p' | sed 's/^0//')"
  elif [ "$1" -le "$MIDNIGHT" ]; then echo 'until tonight'; else echo "until $(short_day $(($1 - 60)))"; fi
}

time_left() {
  M=$(((MIDNIGHT - NOW + 59) / 60))
  H=$((M / 60))
  M=$((M % 60))
  [ $H = 0 ] && echo "$M min" || echo "$H h $M min"
}

# No sound at night, from 11 PM to 6 AM.
night() {
  case "$(date +%H)" in 23 | 0[0-5]) echo '&disable_notification=true' ;; esac
}

some() { [ "$1" = 1 ] && echo "1 $2" || echo "$1 $2s"; }

# Everyone who is signed in. Each line is: 1 online or 2 offline|ends|name|mac|how
people() {
  {
    hosts
    cat "$D/names"
  } | awk -F'|' -v now="$NOW" -v on=" $(online) " '
    f == 1 {
      name[$1] = $2
      next
    }
    f == 2 {
      group[$1] = $4
      code[$1] = $2
      next
    }
    $2 > now {
      print (index(on, " " $1 " ") ? "1" : "2") "|" $2 "|" (name[$1] ? name[$1] : group[$3] ? group[$3] " device" : "Unknown device") "|" $1 "|" ($3 == "master" ? "master code" : $3 == "you" ? "no code" : $3 == "daily" ? "daily code" ($5 ? " <code>" $5 "</code>" : "") : ($3 in code) ? "code <code>" code[$3] "</code>" : "visit has ended")
    }
  ' f=1 - f=2 "$D/visits" f=3 "$D/guests" | sort
}

guests() {
  L=$(people)
  [ -n "$L" ] || {
    echo 'Nobody is signed in.'
    return
  }
  echo "<b>Signed in ($(echo "$L" | grep -c .))</b>"
  echo "$L" | head -n 30 | while IFS='|' read -r O E N _ W; do
    [ "$O" = 1 ] && O=connected || O=disconnected
    echo "$N: $O, $(until_when "$E"), $W"
  done
  [ "$(echo "$L" | grep -c .)" -le 30 ] || echo 'The rest are in the dashboard.'
}

# The last part of the Wi-Fi address, used as a short id.
short_id() { echo "$1" | tr -d : | cut -c 7-12; }
# The Wi-Fi address without colons, because buttons use colons for something else.
flat() { echo "$1" | tr -d :; }

real_mac() {
  case "$1" in
    *[!0-9a-f]*) return 1 ;;
    ????????????) echo "$1" | sed 's/../&:/g; s/:$//' ;;
    *) return 1 ;;
  esac
}

name_of() {
  N=$(cat "$D/names" | awk -F'|' -v m="$1" '$1 == m { print $2; exit }')
  [ -n "$N" ] || N=$(hosts | awk -F'|' -v m="$1" '$1 == m { print $2; exit }')
  echo "${N:-Unknown device}"
}

call_it() {
  N=$(who_is "$1")
  echo "${N:-$(name_of "$1")}"
}

cut_name() {
  echo "$1" | sed 's/ñ/n/g; s/Ñ/N/g' | tr -dc "A-Za-z0-9 '._-" | cut -c 1-30 | sed 's/^ *//; s/ *$//'
}
