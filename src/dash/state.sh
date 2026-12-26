# Collects everything the dashboard shows.
nets() {
  S=""
  AIR=" $(on_air | tr '\n' ' ') "
  MINE=$(my_mac)
  for N in main open; do
    [ -n "$(net_ssid $N)" ] || continue
    L=0
    net_locked $N && L=1
    printf '%s{"id":"%s","name":"%s","locked":%s,"devices":[' "$S" $N "$(net_ssid $N | tr -d '"\\')" $L
    S=,
    {
      hosts | sed 's/^/h|/'
      sed 's/^/h|/' "$D/devices"
      sed 's/^/l|/' "$D/limits"
      [ $L = 1 ] && net_macs $N | sed 's/^/m|/'
    } | awk -F'|' -v air="$AIR" -v me="$MINE" '
      $1 == "h" {
        name[$2] = $3
        next
      }
      $1 == "l" {
        limit[$2] = $3
        next
      }
      $2 {
        printf "%s{\"mac\":\"%s\",\"name\":\"%s\",\"limit\":%d,\"online\":%d,\"me\":%d}", s, $2, name[$2], limit[$2], (index(air, " " $2 " ") ? 1 : 0), ($2 == me)
        s = ","
      }
    '
    printf ']}'
  done
}

air() {
  {
    hosts | sed 's/^/h|/'
    sed 's/^/h|/' "$D/devices"
    air_lines
  } | awk -F'|' '
    $1 == "h" {
      name[$2] = $3
      next
    }
    $1 == "net" {
      if (!($2 in title)) {
        title[$2] = $3
        order[++n] = $2
      }
      next
    }
    !(($2, $3) in seen) {
      seen[$2, $3] = 1
      list[$2] = list[$2] (list[$2] ? "," : "") sprintf("{\"mac\":\"%s\",\"name\":\"%s\"}", $3, name[$3])
    }
    END {
      for (i = 1; i <= n; i++) {
        k = order[i]
        t = title[k]
        gsub(/["\\]/, "", t)
        printf "%s{\"id\":\"%s\",\"name\":\"%s\",\"on\":[%s]}", (i > 1 ? "," : ""), k, t, list[k]
      }
    }
  '
}

# Read the Wi-Fi settings once, because they are used many times below.
state() {
  RADIO=$(radio)
  HOSTS=$(hosts)
  hosts() { echo "$HOSTS"; }
  P=0
  paused && P=1
  printf '{"error":"%s","note":"%s","demo":%s,"paused":%s,"used":%s,"speed":"%s","wifi":"%s","turning":"%s","failed":"%s","lock":%s,"now":%s,"midnight":%s,"code":"%s","master":"%s","guests":[' "$ERROR" "${NOTE# }" "$DEMO" "$P" "$(awk -F'|' -v day="$(date +%Y%m%d)" '
    $2 == day {
      n += $3
    }
    END {
      printf "%.0f", n
    }
  ' "$USE" 2>/dev/null || echo 0)" "$(speed_now)" "$(wifi_now)" "$(turning)" "$(cat $FAILED 2>/dev/null)" "$LOCKOUT" "$NOW" "$MIDNIGHT" "$(saved code)" "$(saved master)"
  [ -e "$USE" ] && DATA=$USE || DATA=/dev/null
  DAY=$(date +%Y%m%d)
  MONTH=$(date +%Y%m)
  {
    hosts
    cat "$D/names"
  } | awk -F'|' -v now="$NOW" -v day="$DAY" -v month="$MONTH" -v on=" $(online) " '
    f == 0 {
      if ($2 == day) {
        today[$1] = $3
      }
      if ($4 == month) {
        all[$1] = $5
      }
      next
    }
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
      printf "%s{\"code\":\"%s\",\"mac\":\"%s\",\"ends\":%d,\"via\":\"%s\",\"joined\":%d,\"online\":%d,\"group\":\"%s\",\"name\":\"%s\",\"today\":%.0f,\"month\":%.0f}", s, ($3 == "daily" ? $5 : code[$3]), $1, $2, $3, $4, (index(on, " " $1 " ") ? 1 : 0), group[$3], name[$1], today[$1], all[$1]
      s = ","
    }
  ' f=0 "$DATA" f=1 - f=2 "$D/visits" f=3 "$D/guests"
  printf '],"visits":['
  awk -F'|' -v now="$NOW" '
    f == 1 {
      if ($2 > now) {
        n[$3]++
      }
      next
    }
    $3 > now {
      printf "%s{\"id\":\"%s\",\"code\":\"%s\",\"ends\":%d,\"name\":\"%s\",\"count\":%d,\"one\":%d,\"mac\":\"%s\"}", s, $1, $2, $3, $4, n[$1], $5, $6
      s = ","
    }
  ' f=1 "$D/guests" f=2 "$D/visits"
  printf '],"past":['
  {
    hosts
    cat "$D/names"
  } | awk -F'|' -v now="$NOW" -v day="$DAY" -v month="$MONTH" '
    f == 0 {
      if ($2 == day) {
        today[$1] = $3
      }
      if ($4 == month) {
        all[$1] = $5
      }
      next
    }
    f == 1 {
      name[$1] = $2
      next
    }
    f == 2 {
      if ($2 > now) {
        skip[$1] = 1
      }
      next
    }
    f == 3 {
      skip[$1] = 1
      next
    }
    !($1 in skip) {
      printf "%s{\"mac\":\"%s\",\"last\":%d,\"out\":%d,\"visits\":%d,\"group\":\"%s\",\"name\":\"%s\",\"today\":%.0f,\"month\":%.0f}", s, $1, $3, $4, $5, $7, name[$1], today[$1], all[$1]
      s = ","
    }
  ' f=0 "$DATA" f=1 - f=2 "$D/guests" f=3 "$D/blocked" f=4 "$D/seen"
  printf '],"blocked":['
  {
    hosts
    cat "$D/names"
  } | awk -F'|' '
    f == 1 {
      name[$1] = $2
      next
    }
    $1 {
      printf "%s{\"mac\":\"%s\",\"name\":\"%s\"}", s, $1, name[$1]
      s = ","
    }
  ' f=1 - f=2 "$D/blocked"
  printf '],"locked":['
  {
    hosts
    cat "$D/names"
  } | awk -F'|' -v now="$NOW" -v wait="$WAIT" -v max="$MAX" '
    f == 1 {
      name[$1] = $2
      next
    }
    $2 >= max && now - $3 < wait {
      printf "%s{\"mac\":\"%s\",\"name\":\"%s\",\"wait\":%d}", s, $1, name[$1], wait - now + $3
      s = ","
    }
  ' f=1 - f=2 "$FAILS"
  printf '],"nets":['
  nets
  printf '],"air":['
  air
  printf ']'
  printf ',"waiting":['
  S=""
  for x in $(awk -F'|' -v now="$NOW" '
    now - $3 < 300 {
      print $4 "|" $1 "|" $2
    }
  ' "$KNOCK" 2>/dev/null); do
    m=${x##*|}
    l=${x#*|}
    n=$(who_is "$m")
    printf '%s{"number":"%s","let":"%s","mac":"%s","name":"%s"}' "$S" "${x%%|*}" "${l%|*}" "$m" "${n:-$(hosts | grep "^$m|" | head -n 1 | cut -d'|' -f2)}"
    S=,
  done
  printf ']'
  [ -n "$ASKED" ] && hosts | awk -F'|' -v m="$ASKED" -v n="$(who_is "$ASKED")" -v old="$(typed_by "$ASKED")" '
    $1 == m {
      h = $2
    }
    END {
      printf ",\"asked\":{\"mac\":\"%s\",\"host\":\"%s\",\"name\":\"%s\",\"old\":\"%s\"}", m, h, n, old
    }
  '
  printf '}\n'
}
