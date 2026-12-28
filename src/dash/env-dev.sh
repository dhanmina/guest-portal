# Only for the preview. All of these guests are made up.
D=/tmp/guest-dash-dev
FAILS=$D/fails
LOCK=/tmp/guest-dash-dev-lock

online() {
  echo "aa:00:00:00:00:01 aa:00:00:00:00:02 aa:00:00:00:00:03 aa:00:00:00:00:05"
}

# Two of them are busy, and the numbers grow with the clock.
traffic() {
  awk '{ t = $1; printf "aa:00:00:00:00:02|%.0f|%.0f\n", t * 410000, t * 21000; printf "aa:00:00:00:00:01|%.0f|%.0f\n", t * 52000, t * 9000 }' /proc/uptime
  printf '%s\n' "aa:00:00:00:00:03|5000|900" "aa:00:00:00:00:05|7000|100"
}

hosts() { echo "ca:00:00:00:00:01|Camera"; }
apply() { :; }
kick() { :; }
BUSY=$D/busy
FAILED=$D/failed
counters() { :; }
radio() { :; }
limits_ok() { :; }
limits_apply() { :; }
macs_of_ips() { :; }
net_ssid() { [ "$1" = main ] && echo Main-WiFi || echo Second-WiFi; }
net_locked() { [ -e "$D/net-$1" ]; }
net_macs() { cat "$D/net-$1"; }

on_air() {
  echo ba:00:00:00:00:01
  echo ba:00:00:00:00:02
  echo ba:00:00:00:00:04
}

air_lines() {
  printf '%s\n' "net|main|Main-WiFi" "net|xIoT|IoT-WiFi" "net|open|Second-WiFi" "on|xIoT|ca:00:00:00:00:01"
  on_air | sed 's/^/on|main|/'
  [ -e "$D/off" ] || {
    echo "net|guest|$WIFI_NAME"
    online | tr ' ' '\n' | sed 's/^/on|guest|/'
    echo "on|guest|ae:00:00:00:00:77"
  }
}

my_mac() { echo ba:00:00:00:00:02; }

device_change() {
  wifi_begin devices || return 1
  (
    sleep 5
    grep -vx "$3" "$D/net-$1" >"$D/net.new"
    [ "$2" = add ] && echo "$3" >>"$D/net.new"
    mv "$D/net.new" "$D/net-$1"
    rm -rf "$BUSY"
  ) >/dev/null 2>&1 </dev/null 9>&- &
}

speed_now() { cat "$D/speed" 2>/dev/null || echo "8|30"; }
speed_set() { echo "$1|$2" >"$D/speed"; }
wifi_now() { [ -e "$D/off" ] && echo off || echo on; }

wifi_begin() {
  [ -e "$BUSY" ] && return 1
  mkdir "$BUSY"
  echo "$1" >"$BUSY/want"
}

wifi_later() {
  (
    sleep 5
    [ "$(cat "$BUSY/want")" = off ] && : >"$D/off" || rm -f "$D/off"
    rm -rf "$BUSY"
  ) >/dev/null 2>&1 </dev/null 9>&- &
}

seed() {
  local visit=v$((NOW - 1500)) today month
  rm -rf "$D"
  mkdir -p "$D"
  echo 482913 >"$D/code"
  echo 705216 >"$D/master"
  {
    echo "aa:00:00:00:00:01|$MIDNIGHT|daily|$((NOW - 1500))|$(cat "$D/code")"
    echo "aa:00:00:00:00:02|$((MIDNIGHT + 5 * 86400))|$visit|$((NOW - 1380))"
    echo "aa:00:00:00:00:03|$((MIDNIGHT + 5 * 86400))|$visit|$((NOW - 1260))"
    echo "aa:00:00:00:00:04|$((MIDNIGHT + 2 * 86400))|daily|$((NOW - 90000))|730518"
    echo "aa:00:00:00:00:05|$((NOW + 6 * 86400))|master|$((NOW - 80000))"
  } >"$D/guests"
  echo "$visit|593027|$((MIDNIGHT + 5 * 86400))|Miller family" >"$D/visits"
  echo "v$((NOW - 200000))|318640|$FOREVER|Grandma" >>"$D/visits"
  echo "v$((NOW - 9000))|604215|$((MIDNIGHT + 3 * 86400))|Ate Joy|1|" >>"$D/visits"
  echo "v$((NOW - 80000))|870354|$((MIDNIGHT + 2 * 86400))|Anna|1|aa:00:00:00:00:01" >>"$D/visits"
  echo "222222|$((NOW - 90000))|Beth|1" >"$D/old"
  printf '%s\n' "aa:00:00:00:00:01|Anna iPhone" "aa:00:00:00:00:04|Jun laptop" "aa:00:00:00:00:05|My tablet" "aa:00:00:00:00:07|Neighbor phone" >"$D/names"
  {
    awk -F'|' -v OFS='|' '
      {
        print $1, $4, $4, 0, 1, $3, (substr($3, 1, 1) == "v" ? "Miller family" : "")
      }
    ' "$D/guests"
    echo "aa:00:00:00:00:08|$((NOW - 900000))|$((NOW - 9000))|$((NOW - 3600))|4"
    echo "aa:00:00:00:00:09|$((NOW - 200000))|$((NOW - 200000))|$((NOW - 150000))|1"
    echo "aa:00:00:00:00:10|$((NOW - 800000))|$((NOW - 790000))|$((NOW - 780000))|1"
  } >"$D/seen"
  printf '%s\n' ba:00:00:00:00:01 ba:00:00:00:00:02 ba:00:00:00:00:03 ba:00:00:00:00:04 >"$D/net-main"
  printf '%s\n' ba:00:00:00:00:05 ba:00:00:00:00:06 >"$D/net-open"
  printf '%s\n' "ba:00:00:00:00:01|Mac" "ba:00:00:00:00:02|iPhone" "ba:00:00:00:00:03|Watch" "ba:00:00:00:00:04|Old phone" "ba:00:00:00:00:05|iPhone" >"$D/devices"
  {
    today=$(date +%Y%m%d)
    month=$(date +%Y%m)
    echo "aa:00:00:00:00:01|$today|184000000|$month|184000000"
    echo "aa:00:00:00:00:02|$today|1430000000|$month|3900000000"
    echo "aa:00:00:00:00:03|$today|52000000|$month|760000000"
    echo "aa:00:00:00:00:05|$today|400000|$month|2100000000"
    echo "aa:00:00:00:00:08|$today|96000000|$month|640000000"
  } >"$D/use"
  echo "aa:00:00:00:00:08|Rose Android" >>"$D/names"
  echo "ba:00:00:00:00:04|10|main" >"$D/limits"
  echo "aa:00:00:00:00:07" >"$D/blocked"
  echo "aa:00:00:00:00:06|5|$((NOW - 300))" >"$D/fails"
}

DEMO=1
