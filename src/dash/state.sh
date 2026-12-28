# Collects everything the dashboard shows, and prints it as JSON.
state() {
  # Read these once, because they are used many times below.
  RADIO=$(radio)
  HOSTS=$(hosts)
  hosts() { echo "$HOSTS"; }
  [ -e "$USE" ] && DATA=$USE || DATA=/dev/null
  DAY=$(date +%Y%m%d)
  MONTH=$(date +%Y%m)

  printf '{'
  basics_json
  printf ',"guests":[%s]' "$(guests_json)"
  printf ',"visits":[%s]' "$(visits_json)"
  printf ',"past":[%s]' "$(past_json)"
  printf ',"blocked":[%s]' "$(blocked_json)"
  printf ',"locked":[%s]' "$(locked_json)"
  printf ',"nets":[%s]' "$(nets_json)"
  printf ',"air":[%s]' "$(air_json)"
  printf ',"waiting":[%s]' "$(waiting_json)"
  [ -z "$ASKED" ] || asked_json
  printf '}\n'
}

text_field() { printf '"%s":"%s",' "$1" "$2"; }
number_field() { printf '"%s":%s,' "$1" "$2"; }

# Names from the router first, then the ones I gave.
all_names() {
  hosts
  cat "$D/names"
}

basics_json() {
  text_field error "$ERROR"
  text_field note "${NOTE# }"
  number_field demo "$DEMO"
  number_field paused "$(paused && echo 1 || echo 0)"
  number_field used "$(awk -F'|' -v day="$DAY" '$2 == day { bytes += $3 } END { printf "%.0f", bytes }' "$DATA")"
  text_field speed "$(speed_now)"
  text_field wifi "$(wifi_now)"
  text_field turning "$(turning)"
  text_field failed "$(cat "$FAILED" 2>/dev/null)"
  number_field lock "$LOCKOUT"
  number_field now "$NOW"
  number_field midnight "$MIDNIGHT"
  text_field code "$(saved code)"
  printf '"master":"%s"' "$(saved master)"
}

guests_json() {
  all_names | awk -F'|' -v now="$NOW" -v day="$DAY" -v month="$MONTH" -v online=" $(online) " '
    file == "data" {
      today[$1] = ($2 == day) ? $3 : 0
      this_month[$1] = ($4 == month) ? $5 : 0
      next
    }
    file == "names" {
      name[$1] = $2
      next
    }
    file == "visits" {
      visit[$1] = $4
      code[$1] = $2
      next
    }
    $2 > now {
      printf "%s{", comma
      printf "\"code\":\"%s\",", ($3 == "daily" ? $5 : code[$3])
      printf "\"mac\":\"%s\",\"ends\":%d,\"via\":\"%s\",\"joined\":%d,", $1, $2, $3, $4
      printf "\"online\":%d,", (index(online, " " $1 " ") ? 1 : 0)
      printf "\"group\":\"%s\",\"name\":\"%s\",", visit[$3], name[$1]
      printf "\"today\":%.0f,\"month\":%.0f}", today[$1], this_month[$1]
      comma = ","
    }
  ' file=data "$DATA" file=names - file=visits "$D/visits" file=guests "$D/guests"
}

visits_json() {
  awk -F'|' -v now="$NOW" '
    file == "guests" {
      if ($2 > now) {
        count[$3]++
      }
      next
    }
    $3 > now {
      printf "%s{", comma
      printf "\"id\":\"%s\",\"code\":\"%s\",\"ends\":%d,\"name\":\"%s\",", $1, $2, $3, $4
      printf "\"count\":%d,\"one\":%d,\"mac\":\"%s\"}", count[$1], $5, $6
      comma = ","
    }
  ' file=guests "$D/guests" file=visits "$D/visits"
}

# Everyone who was here before, but not the ones who are online or blocked.
past_json() {
  all_names | awk -F'|' -v now="$NOW" -v day="$DAY" -v month="$MONTH" '
    file == "data" {
      today[$1] = ($2 == day) ? $3 : 0
      this_month[$1] = ($4 == month) ? $5 : 0
      next
    }
    file == "names" {
      name[$1] = $2
      next
    }
    file == "guests" {
      if ($2 > now) {
        skip[$1] = 1
      }
      next
    }
    file == "blocked" {
      skip[$1] = 1
      next
    }
    !($1 in skip) {
      printf "%s{", comma
      printf "\"mac\":\"%s\",\"last\":%d,\"out\":%d,\"visits\":%d,", $1, $3, $4, $5
      printf "\"group\":\"%s\",\"name\":\"%s\",", $7, name[$1]
      printf "\"today\":%.0f,\"month\":%.0f}", today[$1], this_month[$1]
      comma = ","
    }
  ' file=data "$DATA" file=names - file=guests "$D/guests" file=blocked "$D/blocked" file=seen "$D/seen"
}

blocked_json() {
  all_names | awk -F'|' '
    file == "names" {
      name[$1] = $2
      next
    }
    $1 {
      printf "%s{\"mac\":\"%s\",\"name\":\"%s\"}", comma, $1, name[$1]
      comma = ","
    }
  ' file=names - file=blocked "$D/blocked"
}

# Devices that have no tries left.
locked_json() {
  all_names | awk -F'|' -v now="$NOW" -v wait="$WAIT" -v max="$MAX" '
    file == "names" {
      name[$1] = $2
      next
    }
    $2 >= max && now - $3 < wait {
      printf "%s{\"mac\":\"%s\",\"name\":\"%s\",\"wait\":%d}", comma, $1, name[$1], wait - now + $3
      comma = ","
    }
  ' file=names - file=fails "$FAILS"
}

# My own networks, and which of my devices may join them.
nets_json() {
  local net locked comma="" connected mine
  connected=" $(on_air | tr '\n' ' ') "
  mine=$(my_mac)
  for net in main open; do
    [ -n "$(net_ssid $net)" ] || continue
    locked=0
    ! net_locked $net || locked=1
    printf '%s{"id":"%s","name":"%s","locked":%s,' "$comma" $net "$(net_ssid $net | tr -d '"\\')" $locked
    printf '"devices":[%s]}' "$([ $locked = 0 ] || net_devices_json $net)"
    comma=,
  done
}

net_devices_json() {
  {
    hosts | sed 's/^/name|/'
    sed 's/^/name|/' "$D/devices"
    sed 's/^/limit|/' "$D/limits"
    net_macs "$1" | sed 's/^/device|/'
  } | awk -F'|' -v connected="$connected" -v mine="$mine" '
    $1 == "name" {
      name[$2] = $3
      next
    }
    $1 == "limit" {
      limit[$2] = $3
      next
    }
    $2 {
      printf "%s{\"mac\":\"%s\",\"name\":\"%s\",\"limit\":%d,", comma, $2, name[$2], limit[$2]
      printf "\"online\":%d,\"me\":%d}", (index(connected, " " $2 " ") ? 1 : 0), ($2 == mine)
      comma = ","
    }
  '
}

# Every Wi-Fi network that is on, and who is connected to it.
air_json() {
  {
    hosts | sed 's/^/name|/'
    sed 's/^/name|/' "$D/devices"
    air_lines
  } | awk -F'|' '
    $1 == "name" {
      name[$2] = $3
      next
    }
    $1 == "net" {
      if (!($2 in title)) {
        title[$2] = $3
        order[++count] = $2
      }
      next
    }
    !(($2, $3) in seen) {
      seen[$2, $3] = 1
      device = sprintf("{\"mac\":\"%s\",\"name\":\"%s\"}", $3, name[$3])
      devices[$2] = devices[$2] (devices[$2] ? "," : "") device
    }
    END {
      for (i = 1; i <= count; i++) {
        net = order[i]
        gsub(/["\\]/, "", title[net])
        printf "%s{\"id\":\"%s\",\"name\":\"%s\",\"on\":[%s]}", (i > 1 ? "," : ""), net, title[net], devices[net]
      }
    }
  '
}

# The router counts what it hears, so "rx" is what the guest sent.
traffic_lines() {
  awk '
    /^Station/ { mac = $2 }
    $1 == "rx" && $2 == "bytes:" { sent[mac] = $3 }
    $1 == "tx" && $2 == "bytes:" { print mac "|" $3 "|" sent[mac] + 0 }
  '
}

traffic_json() {
  traffic | awk -F'|' '
    $1 {
      printf "%s\"%s\":[%.0f,%.0f]", comma, $1, $2, $3
      comma = ","
    }
  '
}

host_name() { hosts | awk -F'|' -v mac="$1" '$1 == mac { print $2; exit }'; }

# Guests who are showing a QR now.
waiting_json() {
  local name comma=""
  awk -F'|' -v now="$NOW" 'now - $3 < 300' "$KNOCK" 2>/dev/null | while IFS='|' read -r secret mac _ number; do
    name=$(who_is "$mac")
    printf '%s{"number":"%s","let":"%s","mac":"%s","name":"%s"}' \
      "$comma" "$number" "$secret" "$mac" "${name:-$(host_name "$mac")}"
    comma=,
  done
}

# The device whose QR I just scanned.
asked_json() {
  printf ',"asked":{"mac":"%s","host":"%s","name":"%s","old":"%s"}' \
    "$ASKED" "$(host_name "$ASKED")" "$(who_is "$ASKED")" "$(typed_by "$ASKED")"
}
