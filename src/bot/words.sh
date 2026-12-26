# Turns times, names and lists into words.
short_day() { date -d "@$1" +'%a, %b %d' | sed 's/ 0/ /'; }
clock_time() { date -d "@$1" +'%I:%M %p' | sed 's/^0//'; }

until_when() {
  if [ "$1" -ge 2147000000 ]; then
    echo 'no end date'
  elif [ $((($1 - MIDNIGHT) % 86400)) != 0 ] && [ "$1" -lt $((MIDNIGHT + 86400)) ]; then
    echo "until $(clock_time "$1")"
  elif [ "$1" -le "$MIDNIGHT" ]; then
    echo 'until tonight'
  else
    echo "until $(short_day $(($1 - 60)))"
  fi
}

time_left() {
  local minutes=$(((MIDNIGHT - NOW + 59) / 60))
  local hours=$((minutes / 60))
  minutes=$((minutes % 60))
  [ $hours = 0 ] && echo "$minutes min" || echo "$hours h $minutes min"
}

some() { [ "$1" = 1 ] && echo "1 $2" || echo "$1 $2s"; }
count_lines() { echo "$1" | grep -c .; }
commas() { tr '\n' ',' | sed 's/,$//; s/,/, /g'; }

# The Wi-Fi address without colons, because buttons use colons for something else.
flat() { echo "$1" | tr -d :; }

# The last part of the Wi-Fi address, used as a short id.
short_id() { flat "$1" | cut -c 7-12; }

real_mac() {
  case "$1" in
    *[!0-9a-f]*) return 1 ;;
    ????????????) echo "$1" | sed 's/../&:/g; s/:$//' ;;
    *) return 1 ;;
  esac
}

# Everyone who is signed in. Each line is: 1 online or 2 offline|ends|name|mac|how
people() {
  {
    hosts
    cat "$D/names"
  } | awk -F'|' -v now="$NOW" -v online=" $(online) " '
    file == "names" {
      name[$1] = $2
      next
    }
    file == "visits" {
      visit[$1] = $4
      code[$1] = $2
      next
    }
    function title() {
      if (name[$1]) {
        return name[$1]
      }
      return visit[$3] ? visit[$3] " device" : "Unknown device"
    }
    function how() {
      if ($3 == "master") {
        return "master code"
      }
      if ($3 == "you") {
        return "no code"
      }
      if ($3 == "daily") {
        return "daily code" ($5 ? " <code>" $5 "</code>" : "")
      }
      return ($3 in code) ? "code <code>" code[$3] "</code>" : "visit has ended"
    }
    $2 > now {
      print (index(online, " " $1 " ") ? 1 : 2) "|" $2 "|" title() "|" $1 "|" how()
    }
  ' file=names - file=visits "$D/visits" file=guests "$D/guests" | sort
}

online_word() { [ "$1" = 1 ] && echo connected || echo disconnected; }

name_of() {
  local name
  name=$(awk -F'|' -v mac="$1" '$1 == mac { print $2; exit }' "$D/names")
  [ -n "$name" ] || name=$(hosts | awk -F'|' -v mac="$1" '$1 == mac { print $2; exit }')
  echo "${name:-Unknown device}"
}

call_it() {
  local name
  name=$(who_is "$1")
  echo "${name:-$(name_of "$1")}"
}

# The router only keeps plain letters.
cut_name() {
  echo "$1" | sed 's/ñ/n/g; s/Ñ/N/g' | tr -dc "A-Za-z0-9 '._-" | cut -c 1-30 | sed 's/^ *//; s/ *$//'
}

# Visits that did not end yet, one on each line, as they are saved.
open_visits() { awk -F'|' -v now="$NOW" '$3 > now' "$D/visits"; }

# Finds the visit with this name, as: id|name. Only group visits, unless there is a second argument.
family() {
  open_visits | awk -F'|' -v name="$1" -v any="$2" '
    (any || $5 != 1) && tolower($4) == tolower(name) {
      found = $1 "|" $4
    }
    END {
      if (found) {
        print found
      }
    }
  '
}

# "and 2 devices go offline", for the question before a visit ends.
goes_offline() {
  case "$1" in
    0) ;;
    1) echo ', and 1 device goes offline' ;;
    *) echo ", and $1 devices go offline" ;;
  esac
}
