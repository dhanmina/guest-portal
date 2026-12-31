# The real guests. GUEST_DIR is only used by the tests.
D=${GUEST_DIR:-/etc/guest-portal}
FAILS=${GUEST_DIR:-/tmp}/guest-fails-list
LOCK=${GUEST_DIR:-/tmp}/guest-lock
SESS=${GUEST_DIR:-/tmp}/guest-dash-sessions
PASS=$D/dash-password
DEMO=0

# Everything the router knows about the devices on the guest Wi-Fi.
guest_stations() {
  for port in "/sys/class/net/$GUEST_IF"/brif/*; do
    iw dev "${port##*/}" station dump 2>/dev/null
  done
}

online() { guest_stations | awk '/^Station/ { printf "%s ", $2 }'; }

# How much each guest received and sent since it connected. The page makes a speed of it.
traffic() { guest_stations | traffic_lines; }

hosts() {
  [ -e /tmp/dhcp.leases ] && awk '
    $4 != "*" {
      gsub(/[^A-Za-z0-9 ._-]/, "", $4)
      print $2 "|" substr($4, 1, 30)
    }
  ' /tmp/dhcp.leases
}

# Tell the firewall who is allowed online.
apply() {
  local macs
  [ -z "$GUEST_DIR" ] || return 0
  macs=$(awk -F'|' -v now="$NOW" '
    file == "blocked" {
      blocked[$1] = 1
      next
    }
    $2 > now && !($1 in blocked) {
      printf "%s%s", comma, $1
      comma = ", "
    }
  ' file=blocked "$D/blocked" file=guests "$D/guests")
  {
    echo "flush set inet fw4 guest_ok"
    [ -z "$macs" ] || echo "add element inet fw4 guest_ok { $macs }"
  } | nft -f - 2>/dev/null
  return 0
}

# Reads how much data was used, then starts counting from zero again.
counters() {
  [ -z "$GUEST_DIR" ] || [ -n "$COUNT_TEST" ] || return 0
  for set in guest_use_down guest_use_up; do
    nft list set inet fw4 $set && nft flush set inet fw4 $set
  done 2>/dev/null | tr ',' '\n' | awk '
    {
      for (i = 2; i < NF; i++) {
        if ($i == "counter") {
          bytes[$(i - 1)] += $(i + 4)
        }
      }
    }
    END {
      for (address in bytes) {
        printf "%s|%.0f\n", address, bytes[address]
      }
    }
  '
}

# Matches each IP address to a device. These devices are connected now, on all networks or on one.
neighbors() {
  ip neigh show ${1:+dev "$1"} 2>/dev/null | awk '
    {
      for (i = 2; i < NF; i++) {
        if ($i == "lladdr") {
          print $1 "|" $(i + 1)
        }
      }
    }
  '
}

# And these got their address from the router.
leases() { [ -e /tmp/dhcp.leases ] && awk '{ print $3 "|" $2 }' /tmp/dhcp.leases; }

# The last line of an address counts.
macs_of_ips() {
  neighbors "$GUEST_IF"
  leases
}

# Turn the guest Wi-Fi on or off.
BUSY=/tmp/guest-wifi-busy
FAILED=/tmp/guest-wifi-failed
# Reads the Wi-Fi settings, or a saved copy to be faster.
radio() { [ -n "$RADIO" ] && echo "$RADIO" || uci show wireless 2>/dev/null; }

# The parts of the Wi-Fi settings that belong to this network.
parts_of() {
  local line
  while IFS= read -r line; do
    case "$line" in *".network='$1'") echo "${line%.network=*}" ;; esac
  done <<PARTS
$(radio)
PARTS
}

guest_wifi() { parts_of "$GUEST_NET"; }

wifi_now() {
  local part state=""
  for part in $(guest_wifi); do
    if [ "$(uci -q get "$part.disabled")" = 1 ]; then
      state=${state:-off}
    else
      state=on
    fi
  done
  echo "$state"
}

# Counts the other Wi-Fi networks that are on.
others() {
  iw dev | sed -n 's/^[[:space:]]*ssid //p' | grep -vcxF "$(guest_ssids)"
}

guest_ssids() { for part in $(guest_wifi); do uci -q get "$part.ssid"; done | sort -u; }

# Loads the new Wi-Fi settings, then waits until everything is back.
# Needs the check to use, and how many times to try it, 3 seconds apart.
reload_wifi() {
  local tries=0
  uci commit wireless
  wifi reload
  sleep 10
  while ! "$1"; do
    [ $tries -lt "$2" ] || return
    sleep 3
    tries=$((tries + 1))
  done
}

all_back() { [ "$(others)" -ge "$others_before" ]; }

put_wifi_back() {
  cat "$D/wireless.before" >/etc/config/wireless
  echo "$1" >$FAILED
  wifi
  sleep 10
}

# Stops here if another change is still running.
wifi_begin() {
  [ -n "$(cat $BUSY/at 2>/dev/null)" ] && [ $((NOW - $(cat $BUSY/at))) -gt 300 ] && rm -rf $BUSY
  mkdir $BUSY 2>/dev/null || return 1
  echo "$NOW" >$BUSY/at
  echo "$1" >$BUSY/want
  rm -f $FAILED
}

wifi_later() { /usr/bin/guestctl wifi-go >/dev/null 2>&1 </dev/null 9>&- & }

# On turns back on only what off turned off. So a 5 GHz part that I turned off stays off.
switch_parts() {
  local part parts=""
  if [ "$1" = off ]; then
    for part in $(guest_wifi); do
      [ "$(uci -q get "$part.disabled")" = 1 ] || parts="$parts $part"
      uci set "$part.disabled=1"
    done
    echo "$parts" >"$D/wifi-parts"
    return
  fi
  for part in $(cat "$D/wifi-parts" 2>/dev/null); do
    guest_wifi | grep -qxF "$part" && parts="$parts $part"
  done
  for part in ${parts:-$(guest_wifi)}; do uci set "$part.disabled=0"; done
}

wifi_go() {
  local want others_before
  trap '' HUP # Keep going even if this turns off my own connection.
  want=$(cat $BUSY/want)
  sleep 2 # Let the dashboard get its answer first.
  others_before=$(others)
  cp /etc/config/wireless "$D/wireless.before"
  switch_parts "$want"
  # If another network does not come back, undo the change.
  reload_wifi all_back 30 || put_wifi_back "$want"
  if [ "$(wifi_now)" = on ] && ! ip -4 addr show "$GUEST_IF" | grep -q 'inet '; then
    ifup "$GUEST_NET"
    sleep 5
  fi
  apply
  rm -f "$D/wireless.before"
  rm -rf $BUSY
}

# Which of my devices can join the home Wi-Fi.
net_parts() {
  case "$1" in
    main) parts_of "$HOME_NET" ;;
    open) parts_of "${SECOND_NET:-none}" ;;
  esac
}

net_first() {
  local part
  read -r part <<PARTS
$(net_parts "$1")
PARTS
  echo "$part"
}

net_ssid() { uci -q get "$(net_first "$1").ssid"; }
net_locked() { [ "$(uci -q get "$(net_first "$1").macfilter")" = allow ]; }
net_macs() { uci -q get "$(net_first "$1").maclist" | tr ' ' '\n' | tr 'A-F' 'a-f'; }

radios() { iw dev | awk '$1 == "Interface" { print $2 }'; }

on_air() {
  for radio in $(radios); do
    iw dev "$radio" station dump
  done 2>/dev/null | awk '/^Station/ { print $2 }'
}

# Every network that is on, and the devices connected to it.
air_lines() {
  local home second guest radio name id
  home=$(net_ssid main)
  second=$(net_ssid open)
  guest=$(uci -q get "$(guest_wifi | head -n 1).ssid")
  iw dev 2>/dev/null | awk '
    $1 == "Interface" {
      radio = $2
    }
    sub(/^[ \t]*ssid /, "") {
      print radio "|" $0
    }
  ' | while IFS='|' read -r radio name; do
    case "$name" in
      "$home") id=main ;;
      "$second") id=open ;;
      "$guest") id=guest ;;
      *) id=x$(printf %s "$name" | tr -dc A-Za-z0-9) ;;
    esac
    echo "net|$id|$name"
    iw dev "$radio" station dump | awk -v id="$id" '/^Station/ { print "on|" id "|" $2 }'
  done 2>/dev/null
}

my_mac() {
  [ -n "$REMOTE_ADDR" ] && {
    leases
    neighbors
  } | awk -F'|' -v a="$REMOTE_ADDR" '
    $1 == a {
      print $2
      exit
    }
  '
}

# Add or remove one of my own devices.
device_change() {
  wifi_begin devices || return 1
  echo "$1|$2|$3" >$BUSY/job
  my_mac >$BUSY/me
  /usr/bin/guestctl devices-go >/dev/null 2>&1 </dev/null 9>&- &
}

devices_go() {
  local net change mac me list part item others_before
  trap '' HUP
  IFS='|' read -r net change mac <$BUSY/job
  me=$(cat $BUSY/me)
  sleep 2
  others_before=$(others)
  on_air | grep -qx "${me:-none}" || me="" # Only wait for my device if it is on the Wi-Fi now.
  list=$(net_macs "$net" | grep -vx "$mac")
  [ "$change" != add ] || list="$list $mac"
  list=$(echo $list)
  # An empty list would keep everyone out.
  if [ -z "$list" ]; then
    echo devices >$FAILED
    rm -rf $BUSY
    return
  fi
  cp /etc/config/wireless "$D/wireless.before"
  for part in $(net_parts "$net"); do
    uci -q delete "$part.maclist"
    for item in $list; do uci add_list "$part.maclist=$item"; done
  done
  if reload_wifi all_and_me_back 35; then
    [ "$change" != drop ] || disconnect "$mac" 1000 $(radios)
  else
    # A network or my device did not come back, so undo the change.
    put_wifi_back devices
  fi
  apply
  rm -f "$D/wireless.before"
  rm -rf $BUSY
}

all_and_me_back() { all_back && { [ -z "$me" ] || on_air | grep -qx "$me"; }; }

# Drops a device from the Wi-Fi, and keeps it off for some milliseconds.
disconnect() {
  local mac=$1 time=$2 radio
  shift 2
  for radio; do
    ubus call "hostapd.$radio" del_client \
      "{\"addr\":\"$mac\",\"reason\":1,\"deauth\":true,\"ban_time\":$time}" >/dev/null 2>&1
  done
}

# Speed limits in Mbps: one for each guest, and one for all guests together.
CAP=/etc/nftables.d/20-guest-cap.nft

# The limits that are set now, as: each|all. Older files only have the one for all.
speed_now() {
  local limits total
  [ -e $CAP ] || return 0
  limits=$(sed -n 's/^# each=\([0-9]*\) all=\([0-9]*\)$/\1|\2/p' $CAP)
  if [ -z "$limits" ]; then
    total=$(sed -n 's/^[^#]*[^0-9]\([0-9][0-9]*\) kbytes\/second.*/\1/p' $CAP | head -n 1)
    limits="|${total:+$(((total * 2 + 125) / 250))}"
  fi
  echo "$limits"
}

rate() {
  local burst=$(($1 * 125 / 4))
  [ $burst -ge 100 ] || burst=100
  echo "limit rate over $(($1 * 125)) kbytes/second burst $burst kbytes"
}

# Writes the firewall file with the limits.
speed_file() {
  cat <<NFT
# Made by the guest dashboard. Speed limits in Mbps:
# each=$1 all=$2
set guest_down { type ipv4_addr; size 1024; flags dynamic,timeout; timeout 10m; }
set guest_up { type ipv4_addr; size 1024; flags dynamic,timeout; timeout 10m; }
chain guest_cap {
	type filter hook forward priority filter - 5; policy accept;
	oifname "$GUEST_IF" update @guest_down { ip daddr $(rate "$1") } counter drop
	iifname "$GUEST_IF" update @guest_up { ip saddr $(rate "$1") } counter drop
	oifname "$GUEST_IF" $(rate "$2") counter drop
	iifname "$GUEST_IF" $(rate "$2") counter drop
}
NFT
}

# Keeps the old limits if the firewall does not accept the new ones.
speed_set() {
  local result=0
  cp $CAP "$D/cap.before"
  speed_file "$1" "$2" >"$D/cap.new"
  cat "$D/cap.new" >$CAP
  reload_firewall || {
    cat "$D/cap.before" >$CAP
    result=1
  }
  rm -f "$D/cap.new" "$D/cap.before"
  return $result
}

# Uses the new rules only if there is no mistake in them.
reload_firewall() {
  fw4 check >/dev/null 2>&1 || return
  /etc/init.d/firewall reload >/dev/null 2>&1 8>&- 9>&-
  return 0
}

# Guests use AdGuard. If one of its servers stops working, use the other one.
DNS=${DNS_FILE:-/etc/nftables.d/50-guest-dns.nft}
asks() { nslookup adguard-dns.io "$1" >/dev/null 2>&1 8>&-; }

dns_check() {
  local now=$DNS_1 other=$DNS_2
  [ -e "$DNS" ] || return 0
  exec 8>/tmp/guest-dns-lock
  flock -n 8 || return 0
  if ! grep -qF "$DNS_1" "$DNS"; then
    now=$DNS_2
    other=$DNS_1
  fi
  grep -qF "$now" "$DNS" || return 0
  ! asks "$now" || return 0
  sleep 5
  ! asks "$now" || return 0
  # Neither one works, so the internet is down. Changing would not help.
  asks "$other" || return 0
  cp "$DNS" "$D/dns.before"
  sed "s/$(echo "$now" | sed 's/\./\\./g')/$other/g" "$D/dns.before" >"$DNS"
  if reload_firewall; then
    logger -t guest "AdGuard $now did not answer, now using $other" 2>/dev/null
  else
    cat "$D/dns.before" >"$DNS"
  fi
  rm -f "$D/dns.before"
  return 0
}

# Disconnect a device for 5 seconds. An iPhone needs that long to show the login page again.
kick() {
  local time mac port ports=""
  [ -z "$GUEST_DIR" ] || return 0
  time=$(saved ban | tr -dc 0-9)
  for port in "/sys/class/net/$GUEST_IF"/brif/*; do ports="$ports ${port##*/}"; done
  for mac in $(echo "$1" | tr ',' ' '); do disconnect "$mac" "${time:-5000}" $ports; done
  return 0
}

# Speed limits for my own devices. The router can only slow down what it sends,
# so uploads need an extra step.
LIMITER=speed-limit

bridge_of() {
  case "$1" in
    main) uci -q get "network.$HOME_NET.device" ;;
    open) uci -q get "network.${SECOND_NET:-none}.device" ;;
  esac
}

# Checks if the limits are still there. A network restart removes them.
limits_ok() {
  local net wanted bridge classes filters
  for net in main open; do
    bridge=$(bridge_of $net)
    [ -n "$bridge" ] || continue
    wanted=$(grep -c "|$net$" "$D/limits")
    classes=$(tc class show dev "$bridge" 2>/dev/null | grep -c '^class htb 7a:')
    filters=$(tc filter show dev "$bridge" parent ffff: 2>/dev/null | grep -c "$LIMITER")
    [ "$classes|$filters" = "$wanted|$wanted" ] || return 1
  done
}

has_limits() { tc qdisc show dev "$1" | grep -q 'htb 7a:'; }

limits_apply() {
  local bridge number=0
  limits_remove
  [ -s "$D/limits" ] || return 0
  ip link add $LIMITER type ifb && ip link set $LIMITER up &&
    tc qdisc add dev $LIMITER root handle 7a: htb || return 1
  while IFS='|' read -r mac speed net; do
    bridge=$(bridge_of "$net")
    [ -n "$bridge" ] || continue
    number=$((number + 1))
    limit_one "$bridge" "$mac" "$speed" "7a:$(printf %x $number)" || return 1
  done <"$D/limits"
}

limits_remove() {
  local net bridge
  for net in main open; do
    bridge=$(bridge_of $net)
    [ -n "$bridge" ] || continue
    if grep -q "|$net$" "$D/limits" || has_limits "$bridge"; then
      tc qdisc del dev "$bridge" root
      tc qdisc del dev "$bridge" ingress
    fi 2>/dev/null
  done
  ip link del $LIMITER 2>/dev/null
}

# Needs the bridge, the device, the speed in Mbps, and a number that no other limit has.
limit_one() {
  local device
  has_limits "$1" || {
    tc qdisc add dev "$1" root handle 7a: htb && tc qdisc add dev "$1" handle ffff: ingress
  } || return
  for device in "$1" $LIMITER; do
    tc class add dev "$device" parent 7a: classid "$4" htb rate "${3}mbit" quantum 3028 || return
    # Keeps calls smooth while something is downloading.
    tc qdisc add dev "$device" parent "$4" fq_codel 2>/dev/null
  done
  # Downloads to the device, its uploads, and the step that sends its uploads through the limiter.
  tc filter add dev "$1" parent 7a: protocol all prio 1 flower dst_mac "$2" classid "$4" &&
    tc filter add dev $LIMITER parent 7a: protocol all prio 1 flower src_mac "$2" classid "$4" &&
    tc filter add dev "$1" parent ffff: protocol all prio 1 flower src_mac "$2" \
      action mirred egress redirect dev $LIMITER
}
