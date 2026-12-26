#!/bin/sh
# Made by build.sh. Change the files in src/dash/ instead.
@@SETTINGS@@
@@ENV@@
# Runs every 2 seconds for each open QR, so keep it fast.
if [ "$1" = inside ] && [ -e "$D/blocked" ] && [ -e "$D/guests" ]; then
  [ -z "$2" ] || awk -F'|' -v m="$2" '
    $1 != m {
      next
    }
    f == 1 {
      print "no"
      exit
    }
    $2 > systime() {
      print "in"
      exit
    }
  ' f=1 "$D/blocked" f=2 "$D/guests"
  exit 0
fi
@@CTL@@

wrong_count() {
  awk -F'|' -v m="$1" -v now="$NOW" -v wait="$WAIT" '
    $1 == m && now - $3 < wait && now >= $3 {
      n = $2
    }
    END {
      print n + 0
    }
  ' "$FAILS"
}

# How many seconds until this device can try again.
left_to_wait() {
  awk -F'|' -v m="$1" -v now="$NOW" -v wait="$WAIT" '
    $1 == m {
      n = wait - now + $3
    }
    END {
      print n + 0
    }
  ' "$FAILS"
}

banned() { awk -v m="$1" '$1 == m { f = 1 } END { exit !f }' "$D/blocked"; }

signed_in() {
  awk -F'|' -v m="$1" -v now="$NOW" '$1 == m && $2 > now { f = 1 } END { exit !f }' "$D/guests"
}

hash() { printf '%s%s' "$1" "$2" | sha256sum | cut -c 1-64; }
start
case "$1" in
  look) # Shows if this device is online, and how many tries it has left.
    T=$(wrong_count "$2")
    if [ -n "$2" ] && banned "$2"; then
      echo "banned 0"
    elif [ -n "$2" ] && signed_in "$2"; then
      apply
      echo "here $((MAX - T))" # Already online.
    elif [ "$T" -ge "$MAX" ]; then echo "blocked $(left_to_wait "$2")"; else echo "enter $((MAX - T))"; fi
    ;;
  # Makes a QR for this device. Its number stays the same.
  knock)
    [ -n "$2" ] && ! banned "$2" || exit 0
    one_at_a_time
    LET=$(LC_ALL=C tr -dc a-f0-9 </dev/urandom 2>/dev/null | head -c 12)
    touch "$KNOCK"
    MACS=$2
    edit "$KNOCK" 'now - $3 < 600'
    N=$(awk -F'|' -v m="$2" '$2 == m { print $4; exit }' "$KNOCK")
    edit "$KNOCK" '!index(M, "," $2 ",")'
    T=0
    while [ -z "$N" ] || { [ $T -lt 300 ] && cut -d'|' -f4 "$KNOCK" | grep -qx "$N"; }; do
      T=$((T + 1))
      N=$(LC_ALL=C tr -dc 1-9 </dev/urandom 2>/dev/null | head -c 2)
    done
    echo "$LET|$2|$NOW|$N" >>"$KNOCK"
    echo "$LET $N"
    alert "$2" "$N"
    ;;
  leave) # The guest closed the QR.
    [ -n "$2" ] && [ -e "$KNOCK" ] && {
      one_at_a_time
      MACS=$2
      edit "$KNOCK" '!index(M, "," $2 ",")'
      alert_over "$2" gone
    }
    exit 0
    ;;
  inside)
    [ -n "$2" ] && banned "$2" && {
      echo no
      exit
    }
    [ -n "$2" ] && signed_in "$2" && echo in; exit 0
    ;;
  mycode) own_code "$2" ;;
  known)
    [ -n "$2" ] && awk -F'|' -v m="$2" -v t=$((NOW - ${3:-0})) '
      $1 == m && $2 <= t {
        f = 1
      }
      END {
        exit ! f
      }
    ' "$D/seen" && echo yes; exit 0
    ;;
  try) # A guest typed a code.
    one_at_a_time
    MACS=$2
    T=$(wrong_count "$2")
    ENDS=""
    VIA=""
    if [ -n "$2" ] && banned "$2"; then
      echo "banned 0"
      exit
    fi
    if [ "$T" -ge "$MAX" ]; then
      echo "blocked $(left_to_wait "$2")"; exit
    fi
    case "$3" in
      [0-9][0-9][0-9][0-9][0-9][0-9])
        if [ "$3" = "$(saved code)" ]; then
          VIA=daily
          ENDS=$MIDNIGHT
        elif [ "$3" = "$(saved master)" ] && ! paused; then
          VIA=master
          ENDS=$((NOW + WEEK))
        elif ! paused; then
          V=$(awk -F'|' -v c="$3" -v now="$NOW" '
            $2 == c && $3 > now {
              print $1 "|" $3
              exit
            }
          ' "$D/visits")
          [ -n "$V" ] && {
            VIA=${V%|*}
            ENDS=${V#*|}
          }
        fi
        ;;
    esac
    if [ -n "$ENDS" ] && [ -n "$2" ] && done_with "$VIA" "$2"; then
      echo "taken $((MAX - T))"; exit
    # The owner took this code back, so it does not count as a wrong try.
    fi
    # This code is old, so it does not count as a wrong try.
    if [ -z "$ENDS" ] && O=$(grep "^$3|" "$D/old" | tail -n 1) && [ -n "$3" ] && [ -n "$O" ]; then
      O=${O#*|*|}
      [ "${O#*|}" = 1 ] && [ -n "$2" ] && {
        touch "$TYPED"
        edit "$TYPED" '!index(M, "," $1 ",") && now - $3 < 900'
        echo "$2|${O%|*}|$NOW" >>"$TYPED"
      }
      echo "expired $((MAX - T))"; exit
    fi
    if [ -z "$ENDS" ]; then
      T=$((T + 1))
      edit "$FAILS" '!index(M, "," $1 ",")'
      echo "$2|$T|$NOW" >>"$FAILS"
      N=$(cat "$FAILS.total" 2>/dev/null)
      echo $((${N:-0} + 1)) >"$FAILS.total"
      [ -z "$2" ] && T=1
      # Someone may be guessing codes, so tell me.
      if [ "$T" -ge "$MAX" ]; then
        O=$(awk -F'|' -v m="$2" '$1 == m { print $2 }' "$FAILS.outs" 2>/dev/null)
        O=$((${O:-0} + 1))
        touch "$FAILS.outs"
        edit "$FAILS.outs" '!index(M, "," $1 ",")'
        echo "$2|$O" >>"$FAILS.outs"
        [ "$O" -lt 2 ] || told "outs $2" || tell outs "$2"
      fi
      case $((${N:-0} + 1)) in
        30) told many || tell many ;;
        $MANY) told paused || tell paused ;;
      esac
      if [ "$T" -ge "$MAX" ]; then
        echo "blocked $(left_to_wait "$2")"
      else
        echo "wrong $((MAX - T))"
      fi
    elif [ -z "$2" ]; then
      echo "elsewhere $((MAX - T))"
    else
      HOW=$VIA
      hold "$HOW" "$2"
      OLD=$(awk -F'|' -v m="$2" '$1 == m { print $2 "|" $3 "|" $5 }' "$D/guests")
      OLD=${OLD:-0|daily|}
      [ "$VIA" = daily ] && USED=$3 || USED=""
      WAS=${OLD#*|}
      WAS=${WAS%|*}
      V=$(awk -F'|' -v i="$WAS" -v now="$NOW" '$1 == i && $3 > now { print $3 }' "$D/visits")
      case "$VIA" in
        v*) ;;
        *) if [ -n "$V" ]; then
          VIA=$WAS
          ENDS=$V
          USED="" # The daily or master code does not take a device out of its visit.
        elif [ "${OLD%%|*}" -gt "$ENDS" ]; then
          ENDS=${OLD%%|*}
          USED=${OLD##*|}
          VIA=$WAS
        fi ;;
      esac
      edit "$D/guests" '!index(M, "," $1 ",")'
      echo "$2|$ENDS|$VIA|$NOW|$USED" >>"$D/guests"
      arrived
      apply
      [ -z "$GONE" ] || kick "$GONE"
      echo "connected $((MAX - T))"
    fi
    ;;
  tick) # Runs every minute.
    one_at_a_time
    count_data
    TODAY=$(date +%Y%m%d)
    LAST=$(saved code.day)
    # The clock can be wrong after a power cut, so never go back a day.
    if [ "$TODAY" -gt "${LAST:-0}" ]; then
      new_code
      echo "$TODAY" >"$D/code.day"
      forget_tries
      rm -f "$FAILS.outs" "$TOLD" "$ALERTS.sets"
      edit "$D/notnow" '$3 > now - 604800'
      edit "$D/seen" '$3 > now - 7776000 || $4 > now - 7776000'
      edit "$D/old" '$2 > now - 7776000'
    fi
    # The code was lost in a power cut, so make a new one.
    six_digits "$(saved code)" || new_code
    OVER=$(awk -F'|' -v now="$NOW" '$2 <= now { printf "%s,", $1 }' "$D/guests")
    [ -z "$(awk -F'|' -v now="$NOW" '$3 <= now' "$D/visits")" ] || retire '$3 <= now'
    if [ -n "$OVER" ]; then
      MACS=$OVER
      edit "$D/guests" '$2 > now'
      left
      apply
      kick "$OVER"
    fi
    if bot_on; then
      # These devices left without closing their QR.
      [ ! -s "$ALERTS" ] || {
        for a in $(awk -F'|' '
          $3 == "open" {
            print $1
          }
        ' "$ALERTS"); do awk -F'|' -v m="$a" -v now="$NOW" '
          $2 == m && now - $3 < 300 {
            f = 1
          }
          END {
            exit ! f
          }
        ' "$KNOCK" 2>/dev/null || alert_over "$a" gone; done
        edit "$ALERTS" 'now - $2 < 86400'
        grep -q '|open|[0-9]*|0|' "$ALERTS" && tell group
      }
      # From 6 to 10 PM, tell me about visits that end tonight.
      case "$(date +%H)" in 18 | 19 | 20 | 21)
        L=$(awk -F'|' -v now="$NOW" -v end="$MIDNIGHT" '
          $3 > now && $3 <= end && substr($1, 2) + 0 < end - 86400 {
            print $1
          }
        ' "$D/visits")
        if [ -n "$L" ]; then
          ON=" $(online) "
          for v in $L; do
            [ -n "$(awk -F'|' -v i="$v" -v on="$ON" '$3 == i && index(on, " " $1 " ")' "$D/guests")" ] && { told "ends $v" || tell ends "$v"; }
          done
        fi
        ;;
      esac
    fi
    # The router restarted, so set the speed limits again.
    [ -n "$GUEST_DIR" ] || [ ! -s "$D/limits" ] || limits_ok || limits_apply 2>/dev/null
    exec 9>&-
    [ ! -s "$D/guests" ] || dns_check
    ;;
  apply) apply ;;
  remember) # Runs once, to add old guests to the history.
    {
      cut -d'|' -f1 "$D/guests"
      awk -v net="${GUEST_IP%.*}." 'index($3, net) == 1 { print $2 }' /tmp/dhcp.leases 2>/dev/null
    } | sort -u | while read -r m; do
      grep -q "^$m|" "$D/seen" || echo "$m|$NOW|$NOW|$NOW|1" >>"$D/seen"
    done
    ;;
  use) cat "$USE" 2>/dev/null ;;
  # Add guests missing from the history, and save the names of my devices.
  mend)
    for m in $(
      net_macs main
      net_macs open
    ); do grep -q "^$m|" "$D/devices" || hosts | grep "^$m|" | head -n 1 >>"$D/devices"; done
    while IFS='|' read -r m _ HOW _; do grep -q "^$m|" "$D/seen" || {
      MACS=$m
      arrived
    }; done <"$D/guests"
    ;;
  import) # Runs once, to move guests from the first version.
    for m in $(sort -u /tmp/guest-ok 2>/dev/null); do
      echo "$m|$MIDNIGHT|daily|$NOW" >>"$D/guests"
    done
    ;;
  code)
    [ "$2" = new ] && {
      one_at_a_time
      new_code
    }
    saved code
    ;;
  clear)
    one_at_a_time
    ALL=$(cut -d"|" -f1 "$D/guests")
    MACS=$(echo "$ALL" | tr '\n' ',')
    left
    : >"$D/guests"
    forget_tries
    apply
    kick "$ALL"
    ;;
  wifi) # Turn it on or off. With nothing after it, show which one it is.
    case "$2" in
      on | off)
        [ "$(wifi_now)" = "$2" ] && {
          echo "$WIFI_NAME is already $2."
          exit
        }
        wifi_begin "$2" || {
          echo 'Still changing. Try again in a minute.'
          exit 1
        }
        echo "Turning $2. Takes up to a minute."
        wifi_go
        ;;
    esac
    [ -e $FAILED ] && echo 'That did not work, so it was put back.'
    echo "$WIFI_NAME is $(wifi_now)."
    ;;
  wifi-go) wifi_go ;;
  devices-go) devices_go ;;
  limit) # Needs a Wi-Fi address and a speed. With nothing after it, show the limits.
    [ -n "$3" ] && {
      one_at_a_time
      ACTION=limit
      NET=${4:-main}
      MACS=$2
      VALUE=$3
      act
      [ -z "$ERROR" ] || {
        echo "$ERROR"
        exit 1
      }
    }
    while IFS='|' read -r m v n; do echo "$m $v Mbps ($n)"; done <"$D/limits"
    { [ ! -s "$D/limits" ] && echo 'No limits.'; } || { limits_ok && echo 'They are working.' || echo 'NOT IN PLACE. They come back within a minute.'; }
    ;;
  settings) # Use this after changing /etc/config/guest-portal.
    /usr/lib/guest-portal/make-settings && echo 'Settings are in use now.'
    [ ! -x /etc/init.d/guestbot ] || /etc/init.d/guestbot restart >/dev/null 2>&1
    ;;
  password)
    printf 'New dashboard password: '
    read -rs A
    echo
    printf 'Type it again: '
    read -rs B
    echo
    [ "$A" = "$B" ] || {
      echo 'They do not match. Nothing changed.'
      exit 1
    }
    [ "${#A}" -ge 8 ] || {
      echo 'Use at least 8 characters. Nothing changed.'
      exit 1
    }
    SALT=$(LC_ALL=C tr -dc a-f0-9 </dev/urandom 2>/dev/null | head -c 32)
    echo "$SALT|$(hash "$SALT" "$(printf %s "$A" | hexdump -v -e '1/1 "%02x"')")" >"$PASS"
    rm -rf "$SESS" "$SESS-wrong"
    echo 'Dashboard password saved.'
    ;;
  *)
    echo 'guestctl code [new] | clear | wifi [on, off] | password | settings | tick | apply'
    exit 1
    ;;
esac
