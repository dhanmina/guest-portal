#!/bin/sh
# Made by build.sh. Change the files in src/dash/ and src/guests/ instead.
@@SETTINGS@@
@@ENV@@
# Runs every 2 seconds for each open QR, so keep it fast.
if [ "$1" = inside ] && [ -e "$D/blocked" ] && [ -e "$D/guests" ]; then
  [ -z "$2" ] || awk -F'|' -v mac="$2" '
    $1 != mac {
      next
    }
    file == "blocked" {
      print "no"
      exit
    }
    $2 > systime() {
      print "in"
      exit
    }
  ' file=blocked "$D/blocked" file=guests "$D/guests"
  exit 0
fi
@@GUESTS@@

is_blocked() { [ -n "$1" ] && grep -qx "$1" "$D/blocked"; }

signed_in() {
  [ -n "$1" ] && awk -F'|' -v mac="$1" -v now="$NOW" '
    $1 == mac && $2 > now {
      found = 1
    }
    END {
      exit !found
    }
  ' "$D/guests"
}

# Wrong codes from this device, in the last 15 minutes.
wrong_count() {
  awk -F'|' -v mac="$1" -v now="$NOW" -v wait="$WAIT" '
    $1 == mac && now - $3 < wait && now >= $3 {
      count = $2
    }
    END {
      print count + 0
    }
  ' "$FAILS"
}

# "blocked", and how many seconds until this device can try again.
must_wait() {
  awk -F'|' -v mac="$1" -v now="$NOW" -v wait="$WAIT" '
    $1 == mac {
      seconds = wait - now + $3
    }
    END {
      print "blocked", seconds + 0
    }
  ' "$FAILS"
}

# Shows if this device is online, and how many tries it has left.
look() {
  local wrong
  wrong=$(wrong_count "$1")
  if is_blocked "$1"; then
    echo "banned 0"
  elif signed_in "$1"; then
    apply
    echo "here $((MAX - wrong))"
  elif [ "$wrong" -ge "$MAX" ]; then
    must_wait "$1"
  else
    echo "enter $((MAX - wrong))"
  fi
}

# Makes a QR for this device. Its number stays the same.
knock() {
  local secret number tries=0
  [ -n "$1" ] && ! is_blocked "$1" || return 0
  one_at_a_time
  secret=$(random a-f0-9 12)
  touch "$KNOCK"
  rewrite "$KNOCK" 'now - $3 < 600'
  number=$(awk -F'|' -v mac="$1" '$2 == mac { print $4; exit }' "$KNOCK")
  stop_knocking "$1"
  while [ -z "$number" ] || { [ $tries -lt 300 ] && cut -d'|' -f4 "$KNOCK" | grep -qx "$number"; }; do
    tries=$((tries + 1))
    number=$(random 1-9 2)
  done
  echo "$secret|$1|$NOW|$number" >>"$KNOCK"
  echo "$secret $number"
  alert "$1" "$number"
}

stop_knocking() { rewrite "$KNOCK" -v mac="$1" '$2 != mac'; }

# The guest closed the QR.
leave() {
  [ -n "$1" ] && [ -e "$KNOCK" ] || return 0
  one_at_a_time
  stop_knocking "$1"
  alert_over "$1" gone
}

# Checks if this device was here before.
known() {
  awk -F'|' -v mac="$1" -v before=$((NOW - ${2:-0})) '
    mac != "" && $1 == mac && $2 <= before {
      print "yes"
      exit
    }
  ' "$D/seen"
}

# Finds what this code is for. Sets HOW and ENDS, which stay empty for a wrong code.
check_code() {
  local found
  HOW=""
  ENDS=""
  six_digits "$1" || return 0
  if [ "$1" = "$(saved code)" ]; then
    HOW=daily
    ENDS=$MIDNIGHT
  elif [ "$1" = "$(saved master)" ]; then
    HOW=master
    ENDS=$((NOW + WEEK))
  else
    found=$(awk -F'|' -v code="$1" -v now="$NOW" '$2 == code && $3 > now { print $1 "|" $3; exit }' "$D/visits")
    HOW=${found%|*}
    ENDS=${found#*|}
  fi
}

# A guest typed a code. Needs the device and the code.
try_code() {
  local wrong tries_left
  # Only a device that may try now has to queue.
  is_blocked "$1" || [ "$(wrong_count "$1")" -ge "$MAX" ] || slow_down "$1"
  one_at_a_time
  MACS=$1
  if is_blocked "$1"; then
    echo "banned 0"
    return
  fi
  wrong=$(wrong_count "$1")
  tries_left=$((MAX - wrong))
  if [ "$wrong" -ge "$MAX" ]; then
    must_wait "$1"
    return
  fi
  check_code "$2"
  if [ -z "$ENDS" ]; then
    # An old code does not count as a wrong try.
    if [ -n "$2" ] && grep -q "^$2|" "$D/old"; then
      remember_old_code "$1" "$2"
      echo "expired $tries_left"
    else
      wrong_code "$1" $((wrong + 1))
    fi
  elif [ -z "$1" ]; then
    echo "elsewhere $tries_left"
  elif done_with "$HOW" "$1"; then
    # The owner took this code back, so it does not count as a wrong try.
    echo "taken $tries_left"
  else
    sign_in "$1" "$2"
    echo "connected $tries_left"
  fi
}

# The old code was for one person, so we can guess who this is.
remember_old_code() {
  local name one
  IFS='|' read -r _ _ name one <<OLD
$(grep "^$2|" "$D/old" | tail -n 1)
OLD
  [ "$one" = 1 ] && [ -n "$1" ] || return
  touch "$TYPED"
  rewrite "$TYPED" -v mac="$1" '$1 != mac && now - $3 < 900'
  echo "$1|$name|$NOW" >>"$TYPED"
}

# Counts a wrong code, and tells me when someone may be guessing.
wrong_code() {
  local total wrong=$2
  drop_devices "$FAILS"
  echo "$1|$wrong|$NOW" >>"$FAILS"
  total=$(($(cat "$FAILS.total" 2>/dev/null || echo 0) + 1))
  echo $total >"$FAILS.total"
  [ -n "$1" ] || wrong=1
  [ "$wrong" -lt "$MAX" ] || count_lockout "$1"
  case $total in
    30) tell_once many ;;
    $MANY) tell_once slow ;;
  esac
  if [ "$wrong" -ge "$MAX" ]; then
    must_wait "$1"
  else
    echo "wrong $((MAX - wrong))"
  fi
}

# The same device was out of tries twice in a day.
count_lockout() {
  local times
  times=$(awk -F'|' -v mac="$1" '$1 == mac { print $2 }' "$FAILS.outs" 2>/dev/null)
  times=$((${times:-0} + 1))
  touch "$FAILS.outs"
  drop_devices "$FAILS.outs"
  echo "$1|$times" >>"$FAILS.outs"
  [ $times -lt 2 ] || tell_once outs "$1"
}

# Puts the device online with this code. HOW and ENDS come from check_code.
sign_in() {
  local via=$HOW ends=$ENDS used="" old_ends old_how old_used visit_ends
  hold "$HOW" "$1"
  [ "$HOW" != daily ] || used=$2
  IFS='|' read -r _ old_ends old_how _ old_used <<OLD
$(grep "^$1|" "$D/guests")
OLD
  case "$HOW" in
    v*) ;;
    *)
      visit_ends=$(visit "$old_how" ends)
      if [ "${visit_ends:-0}" -gt "$NOW" ]; then
        # The daily or master code does not take a device out of its visit.
        via=$old_how
        ends=$visit_ends
        used=""
      elif [ "${old_ends:-0}" -gt "$ENDS" ]; then
        # It could already stay longer, so keep that.
        via=$old_how
        ends=$old_ends
        used=$old_used
      fi
      ;;
  esac
  drop_devices "$D/guests"
  echo "$1|$ends|$via|$NOW|$used" >>"$D/guests"
  arrived
  apply
  [ -z "$GONE" ] || kick "$GONE"
}

# Runs every minute.
tick() {
  one_at_a_time
  count_data
  new_day
  # The code was lost in a power cut, so make a new one.
  six_digits "$(saved code)" || new_daily_code
  end_what_is_over
  if bot_on; then
    check_waiting
    warn_about_tonight
  fi
  # The router restarted, so set the speed limits again.
  [ -n "$GUEST_DIR" ] || [ ! -s "$D/limits" ] || limits_ok || limits_apply 2>/dev/null
  exec 9>&-
  [ ! -s "$D/guests" ] || dns_check
}

# The clock can be wrong after a power cut, so never go back a day.
new_day() {
  local last
  last=$(saved code.day)
  [ "$TODAY" -gt "${last:-0}" ] || return
  new_daily_code
  echo "$TODAY" >"$D/code.day"
  forget_tries
  rm -f "$FAILS.outs" "$TOLD" "$ALERTS.sets"
  rewrite "$D/notnow" '$3 > now - 7 * 86400'
  rewrite "$D/seen" '$3 > now - 90 * 86400 || $4 > now - 90 * 86400'
  rewrite "$D/old" '$2 > now - 90 * 86400'
}

end_what_is_over() {
  [ -z "$(awk -F'|' -v now="$NOW" '$3 <= now' "$D/visits")" ] || retire '$3 <= now'
  MACS=$(awk -F'|' -v now="$NOW" '$2 <= now { printf "%s,", $1 }' "$D/guests")
  [ -n "$MACS" ] || return
  rewrite "$D/guests" '$2 > now'
  left
  apply
  kick "$MACS"
}

# Some devices leave without closing their QR.
check_waiting() {
  local mac
  [ -s "$ALERTS" ] || return
  for mac in $(cat "$KNOCK" 2>/dev/null | awk -F'|' -v now="$NOW" '
    file == "knock" {
      if (now - $3 < 300) {
        waiting[$2] = 1
      }
      next
    }
    $3 == "open" && !($1 in waiting) {
      print $1
    }
  ' file=knock - file=alerts "$ALERTS"); do
    alert_over "$mac" gone
  done
  rewrite "$ALERTS" 'now - $2 < 86400'
  ! grep -q '|open|[0-9]*|0|' "$ALERTS" || tell group
}

# From 6 to 10 PM, tell me about visits that end tonight, if someone is here and it did not start today.
warn_about_tonight() {
  local id
  case "$HOUR" in
    18 | 19 | 20 | 21) ;;
    *) return ;;
  esac
  for id in $(awk -F'|' -v now="$NOW" -v midnight="$MIDNIGHT" -v online=" $(online) " '
    file == "visits" {
      if ($3 > now && $3 <= midnight && substr($1, 2) + 0 < midnight - 86400) {
        tonight[$1] = 1
      }
      next
    }
    ($3 in tonight) && index(online, " " $1 " ") {
      print $3
    }
  ' file=visits "$D/visits" file=guests "$D/guests" | sort -u); do
    tell_once ends "$id"
  done
}

# Runs once, to add old guests to the history.
remember() {
  {
    cut -d'|' -f1 "$D/guests"
    awk -v net="${GUEST_IP%.*}." 'index($3, net) == 1 { print $2 }' /tmp/dhcp.leases 2>/dev/null
  } | sort -u | while read -r mac; do
    grep -q "^$mac|" "$D/seen" || echo "$mac|$NOW|$NOW|$NOW|1" >>"$D/seen"
  done
}

# Add guests missing from the history, and save the names of my devices.
mend() {
  {
    net_macs main
    net_macs open
  } | while read -r mac; do
    grep -q "^$mac|" "$D/devices" || hosts | grep "^$mac|" | head -n 1 >>"$D/devices"
  done
  while IFS='|' read -r MACS _ HOW _; do
    grep -q "^$MACS|" "$D/seen" || arrived
  done <"$D/guests"
}

# Runs once, to move guests from the first version.
import() {
  local mac
  for mac in $(sort -u /tmp/guest-ok 2>/dev/null); do
    echo "$mac|$MIDNIGHT|daily|$NOW" >>"$D/guests"
  done
}

# Signs everyone out.
clear_guests() {
  one_at_a_time
  MACS=$(cut -d'|' -f1 "$D/guests" | tr '\n' ',')
  left
  : >"$D/guests"
  forget_tries
  apply
  kick "$MACS"
}

# Turns the Wi-Fi on or off. With nothing after it, shows which one it is.
wifi_command() {
  case "$1" in
    on | off)
      if [ "$(wifi_now)" = "$1" ]; then
        echo "$WIFI_NAME is already $1."
        return
      fi
      wifi_begin "$1" || {
        echo 'Still changing. Try again in a minute.'
        return 1
      }
      echo "Turning $1. Takes up to a minute."
      wifi_go
      ;;
  esac
  [ ! -e $FAILED ] || echo 'That did not work, so it was put back.'
  echo "$WIFI_NAME is $(wifi_now)."
}

# Needs a Wi-Fi address and a speed. With nothing after it, shows the limits.
limit_command() {
  if [ -n "$2" ]; then
    one_at_a_time
    ACTION=limit
    MACS=$1
    VALUE=$2
    NET=${3:-main}
    act
    [ -z "$ERROR" ] || {
      echo "$ERROR"
      return 1
    }
  fi
  while IFS='|' read -r mac speed net; do echo "$mac $speed Mbps ($net)"; done <"$D/limits"
  if [ ! -s "$D/limits" ]; then
    echo 'No limits.'
  elif limits_ok; then
    echo 'They are working.'
  else
    echo 'NOT IN PLACE. They come back within a minute.'
  fi
}

# Use this after changing /etc/config/guest-portal.
use_settings() {
  /usr/lib/guest-portal/make-settings && echo 'Settings are in use now.'
  [ ! -x /etc/init.d/guestbot ] || /etc/init.d/guestbot restart >/dev/null 2>&1
}

# The dashboard sends the password as hex, so save it the same way.
hashed() { slow_hash "$1$(printf %s "$2" | hexdump -v -e '1/1 "%02x"')"; }

set_password() {
  local first second salt
  printf 'New dashboard password: '
  read -rs first
  echo
  printf 'Type it again: '
  read -rs second
  echo
  [ "$first" = "$second" ] || {
    echo 'They do not match. Nothing changed.'
    return 1
  }
  [ "${#first}" -ge 8 ] || {
    echo 'Use at least 8 characters. Nothing changed.'
    return 1
  }
  salt=$(random a-f0-9 32)
  echo "$salt|$(hashed "$salt" "$first")|slow" >"$PASS"
  rm -rf "$SESS" "$SESS-wrong"
  echo 'Dashboard password saved.'
}

# Everything the login page needs, in one go: result|was here before|their code
# With a code, it tries that first. The page asks twice, so a guest counts as new for 5 minutes.
page() {
  if [ -n "$2" ]; then
    echo "$(try_code "$1" "$2")|$(known "$1" 300)|$(own_code "$1")"
  else
    echo "$(look "$1")|$(known "$1")|$(own_code "$1")"
  fi
}

start
case "$1" in
  # Used by the login page
  page) page "$2" "$3" ;;
  look) look "$2" ;;
  try) try_code "$2" "$3" ;;
  knock) knock "$2" ;;
  leave) leave "$2" ;;
  inside) if is_blocked "$2"; then echo no; elif signed_in "$2"; then echo in; fi ;;
  mycode) own_code "$2" ;;
  known) known "$2" "$3" ;;
  # Used by the router
  tick) tick ;;
  apply) apply ;;
  remember) remember ;;
  mend) mend ;;
  import) import ;;
  wifi-go) wifi_go ;;
  devices-go) devices_go ;;
  # Typed by me
  code)
    [ "$2" != new ] || {
      one_at_a_time
      new_daily_code
    }
    saved code
    ;;
  clear) clear_guests ;;
  wifi) wifi_command "$2" ;;
  limit) limit_command "$2" "$3" "$4" ;;
  settings) use_settings ;;
  password) set_password ;;
  use) cat "$USE" 2>/dev/null ;;
  *)
    echo 'guestctl code [new] | clear | wifi [on, off] | password | settings | tick | apply'
    exit 1
    ;;
esac
