# Collects everything the dashboard shows, and prints it as JSON.
state() {
  # Read these once, because they are used many times below.
  RADIO=$(radio | grep '\.network=')
  AIR=$(air_lines)
  HOSTS=$(hosts)
  hosts() { echo "$HOSTS"; }
  [ -e "$USE" ] && DATA=$USE || DATA=/dev/null

  printf '{'
  basics_json
  people_json
  printf ',"nets":[%s]' "$(nets_json)"
  printf ',"air":[%s]' "$(air_json)"
  printf ',"waiting":[%s]' "$(waiting_json)"
  [ -z "$ASKED" ] || asked_json
  printf '}\n'
}

text_field() { printf '"%s":"%s",' "$1" "$2"; }
number_field() { printf '"%s":%s,' "$1" "$2"; }

basics_json() {
  text_field error "$ERROR"
  text_field note "${NOTE# }"
  number_field demo "$DEMO"
  number_field slow "$(too_many && echo 1 || echo 0)"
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

# Guests, visits, past guests, and devices that are blocked or out of tries. Reads each file once.
people_json() {
  awk -F'|' -v now="$NOW" -v day="$TODAY" -v month="$MONTH" -v online=" $(online) " \
    -v wait="$WAIT" -v max="$MAX" '
    function add(list, item) {
      return list (list == "" ? "" : ",") "{" item "}"
    }
    function text(field, value) {
      return "\"" field "\":\"" value "\","
    }
    function number(field, value) {
      return sprintf("\"%s\":%d,", field, value)
    }
    function data_used(mac) {
      return sprintf("\"today\":%.0f,\"month\":%.0f", today[mac], this_month[mac])
    }
    file == "data" {
      if ($2 == day) {
        today[$1] = $3
        total += $3
      }
      if ($4 == month) {
        this_month[$1] = $5
      }
      next
    }
    # Names from the router come first, then the ones I gave.
    file == "names" {
      name[$1] = $2
      next
    }
    file == "visits" {
      code[$1] = $2
      title[$1] = $4
      if ($3 > now) {
        open_visit[++open_count] = $0
      }
      next
    }
    file == "guests" {
      if ($2 > now) {
        is_here[$1] = 1
        count[$3]++
        guests = add(guests, text("code", $3 == "daily" ? $5 : code[$3]) text("mac", $1) \
          number("ends", $2) text("via", $3) number("joined", $4) \
          number("online", index(online, " " $1 " ") > 0) \
          text("group", title[$3]) text("name", name[$1]) data_used($1))
      }
      next
    }
    file == "blocked" {
      if ($1) {
        is_blocked[$1] = 1
        blocked = add(blocked, text("mac", $1) "\"name\":\"" name[$1] "\"")
      }
      next
    }
    file == "fails" {
      if ($2 >= max && now - $3 < wait) {
        locked = add(locked, text("mac", $1) text("name", name[$1]) "\"wait\":" wait - now + $3)
      }
      next
    }
    # Everyone who was here before.
    !($1 in is_here) && !($1 in is_blocked) {
      past = add(past, text("mac", $1) number("last", $3) number("out", $4) number("visits", $5) \
        text("group", $7) text("name", name[$1]) data_used($1))
    }
    END {
      for (i = 1; i <= open_count; i++) {
        split(open_visit[i], visit, "|")
        visits = add(visits, text("id", visit[1]) text("code", visit[2]) number("ends", visit[3]) \
          text("name", visit[4]) number("count", count[visit[1]]) number("one", visit[5]) \
          "\"mac\":\"" visit[6] "\"")
      }
      printf ",\"used\":%.0f,\"guests\":[%s],\"visits\":[%s]", total, guests, visits
      printf ",\"past\":[%s],\"blocked\":[%s],\"locked\":[%s]", past, blocked, locked
    }
  ' file=data "$DATA" file=names - "$D/names" file=visits "$D/visits" file=guests "$D/guests" \
    file=blocked "$D/blocked" file=fails "$FAILS" file=seen "$D/seen" <<HOSTS
$HOSTS
HOSTS
}

# My own networks, and which of my devices may join them.
nets_json() {
  local net name locked comma="" connected mine
  connected=" $(echo "$AIR" | awk -F'|' '$1 == "on" { printf "%s ", $3 }')"
  mine=$(my_mac)
  for net in main open; do
    name=$(net_ssid $net)
    [ -n "$name" ] || continue
    locked=0
    ! net_locked $net || locked=1
    printf '%s{"id":"%s","name":"%s","locked":%s,' "$comma" $net "$(echo "$name" | tr -d '"\\')" $locked
    printf '"devices":[%s]}' "$([ $locked = 0 ] || net_devices_json $net)"
    comma=,
  done
}

net_devices_json() {
  # Names have two fields, and the devices of this network only one.
  {
    echo "$HOSTS"
    cat "$D/devices"
    net_macs "$1"
  } | awk -F'|' -v connected="$connected" -v mine="$mine" '
    file == "limits" {
      limit[$1] = $2
      next
    }
    NF > 1 {
      name[$1] = $2
      next
    }
    $1 {
      printf "%s{\"mac\":\"%s\",\"name\":\"%s\",\"limit\":%d,", comma, $1, name[$1], limit[$1]
      printf "\"online\":%d,\"me\":%d}", (index(connected, " " $1 " ") ? 1 : 0), ($1 == mine)
      comma = ","
    }
  ' file=limits "$D/limits" file=rest -
}

# Every Wi-Fi network that is on, and who is connected to it.
air_json() {
  {
    echo "$HOSTS"
    cat "$D/devices"
    echo "$AIR"
  } | awk -F'|' '
    $1 == "net" {
      if (!($2 in title)) {
        title[$2] = $3
        order[++count] = $2
      }
      next
    }
    $1 != "on" {
      name[$1] = $2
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
