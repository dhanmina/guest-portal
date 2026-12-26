# The real guests. GUEST_DIR is only used by the tests.
D=${GUEST_DIR:-/etc/guest-portal}
FAILS=${GUEST_DIR:-/tmp}/guest-fails-list
LOCK=${GUEST_DIR:-/tmp}/guest-lock
SESS=${GUEST_DIR:-/tmp}/guest-dash-sessions
PASS=$D/dash-password
DEMO=0

online() {
  for i in "/sys/class/net/$GUEST_IF"/brif/*; do
    iw dev "${i##*/}" station dump 2>/dev/null
  done | awk '/^Station/ { printf "%s ", $2 }'
}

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
  [ -n "$GUEST_DIR" ] && return 0
  L=$(awk -F'|' -v now="$NOW" '
    f == 1 {
      bad[$1] = 1
      next
    }
    $2 > now && ! ($1 in bad) {
      printf "%s%s", s, $1
      s = ", "
    }
  ' f=1 "$D/blocked" f=2 "$D/guests")
  {
    echo "flush set inet fw4 guest_ok"
    [ -n "$L" ] && echo "add element inet fw4 guest_ok { $L }"
  } | nft -f - 2>/dev/null
  return 0
}

# Reads how much data was used, then starts counting from zero again.
counters() {
  [ -n "$GUEST_DIR" ] && [ -z "$COUNT_TEST" ] && return 0
  for x in guest_use_down guest_use_up; do
    nft list set inet fw4 $x && nft flush set inet fw4 $x
  done 2>/dev/null | tr ',' '\n' |
    awk '
      {
        for (i = 2; i < NF; i++) {
          if ($i == "counter") {
            n[$(i - 1)] += $(i + 4)
          }
        }
      }
      END {
        for (x in n) {
          printf "%s|%.0f\n", x, n[x]
        }
      }
    '
}

# Matches each IP address to a device.
macs_of_ips() {
  ip neigh show dev "$GUEST_IF" 2>/dev/null | awk '
    {
      for (i = 2; i < NF; i++) {
        if ($i == "lladdr") {
          print $1 "|" $(i + 1)
        }
      }
    }
  '
  [ -e /tmp/dhcp.leases ] && awk '{ print $3 "|" $2 }' /tmp/dhcp.leases
}

# Turn the guest Wi-Fi on or off.
BUSY=/tmp/guest-wifi-busy
FAILED=/tmp/guest-wifi-failed
# Reads the Wi-Fi settings, or a saved copy to be faster.
radio() { [ -n "$RADIO" ] && echo "$RADIO" || uci show wireless 2>/dev/null; }
guest_wifi() { radio | sed -n "s/^\(wireless\..*\)\.network='$GUEST_NET'$/\1/p"; }

wifi_now() {
  W=""
  for w in $(guest_wifi); do [ "$(uci -q get "$w.disabled")" = 1 ] && W=${W:-off} || W=on; done
  echo "$W"
}

# Counts the other Wi-Fi networks that are on.
others() {
  iw dev | sed -n 's/^[[:space:]]*ssid //p' | grep -vcxF "$(for w in $(guest_wifi); do uci -q get "$w.ssid"; done | sort -u)"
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

wifi_go() {
  trap '' HUP # Keep going even if this turns off my own connection.
  WANT=$(cat $BUSY/want)
  OFF=0
  [ "$WANT" = off ] && OFF=1
  sleep 2 # Let the dashboard get its answer first.
  HAD=$(others)
  cp /etc/config/wireless "$D/wireless.before"
  for w in $(guest_wifi); do uci set "$w.disabled=$OFF"; done
  uci commit wireless
  wifi reload
  sleep 10
  n=0
  while [ "$(others)" -lt "$HAD" ] && [ $n -lt 30 ]; do
    sleep 3
    n=$((n + 1))
  done
  # Another network did not come back, so undo the change.
  if [ "$(others)" -lt "$HAD" ]; then
    cat "$D/wireless.before" >/etc/config/wireless
    echo "$WANT" >$FAILED
    wifi
    sleep 10
  fi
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
  case "$1" in main) I=$HOME_NET ;; open) I=${SECOND_NET:-none} ;; *) return ;; esac
  radio | sed -n "s/^\(wireless\..*\)\.network='$I'$/\1/p"
}

net_first() { net_parts "$1" | head -n 1; }
net_ssid() { uci -q get "$(net_first "$1").ssid"; }
net_locked() { [ "$(uci -q get "$(net_first "$1").macfilter")" = allow ]; }
net_macs() { uci -q get "$(net_first "$1").maclist" | tr ' ' '\n' | tr 'A-F' 'a-f'; }

on_air() {
  for i in $(iw dev | awk '$1 == "Interface" { print $2 }'); do
    iw dev "$i" station dump
  done 2>/dev/null | awk '/^Station/ { print $2 }'
}

# Every network that is on, and the devices connected to it.
air_lines() {
  A=$(net_ssid main)
  B=$(net_ssid open)
  G=$(uci -q get "$(guest_wifi | head -n 1).ssid")
  for i in $(iw dev | awk '$1 == "Interface" { print $2 }'); do
    s=$(iw dev "$i" info | sed -n 's/^[[:space:]]*ssid //p')
    [ -n "$s" ] || continue
    case "$s" in
      "$A") k=main ;;
      "$B") k=open ;;
      "$G") k=guest ;;
      *) k=x$(printf %s "$s" | tr -dc A-Za-z0-9) ;;
    esac
    echo "net|$k|$s"
    iw dev "$i" station dump | awk -v k="$k" '/^Station/ { print "on|" k "|" $2 }'
  done 2>/dev/null
}

my_mac() {
  [ -n "$REMOTE_ADDR" ] && macs_everywhere | awk -F'|' -v a="$REMOTE_ADDR" '
    $1 == a {
      print $2
      exit
    }
  '
}

macs_everywhere() {
  [ -e /tmp/dhcp.leases ] && awk '{ print $3 "|" $2 }' /tmp/dhcp.leases
  ip neigh show 2>/dev/null | awk '
    {
      for (i = 2; i < NF; i++) {
        if ($i == "lladdr") {
          print $1 "|" $(i + 1)
        }
      }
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
  trap '' HUP
  IFS='|' read -r N OP M <$BUSY/job
  ME=$(cat $BUSY/me)
  sleep 2
  HAD=$(others)
  # Only wait for my device if it is on the Wi-Fi now.
  on_air | grep -qx "${ME:-none}" || ME=""
  LIST=$(net_macs "$N" | grep -vx "$M")
  [ "$OP" = add ] && LIST="$LIST $M"
  LIST=$(echo $LIST)
  if [ -z "$LIST" ]; then
    echo devices >$FAILED
    rm -rf $BUSY
    return
  fi
  cp /etc/config/wireless "$D/wireless.before"
  for w in $(net_parts "$N"); do
    uci -q delete "$w.maclist"
    for x in $LIST; do uci add_list "$w.maclist=$x"; done
  done
  uci commit wireless
  wifi reload
  sleep 10
  back() {
    [ "$(others)" -ge "$HAD" ] && { [ -z "$ME" ] || on_air | grep -qx "$ME"; }
  }
  n=0
  while ! back && [ $n -lt 35 ]; do
    sleep 3
    n=$((n + 1))
  done
  if back; then
    [ "$OP" = drop ] && for i in $(iw dev | awk '$1 == "Interface" { print $2 }'); do
      ubus call "hostapd.$i" del_client "{\"addr\":\"$M\",\"reason\":1,\"deauth\":true,\"ban_time\":1000}" >/dev/null 2>&1
    done
  else # A network or my device did not come back, so undo the change.
    cat "$D/wireless.before" >/etc/config/wireless
    echo devices >$FAILED
    wifi
    sleep 10
  fi
  apply
  rm -f "$D/wireless.before"
  rm -rf $BUSY
}

# Speed limits in Mbps: one for each guest, and one for all guests together.
CAP=/etc/nftables.d/20-guest-cap.nft

# The limits that are set now.
speed_now() {
  [ -e $CAP ] || return 0
  E=$(sed -n 's/^# each=\([0-9]*\) all=\([0-9]*\)$/\1|\2/p' $CAP)
  echo "${E:-|$(sed -n 's/^[^#]*[^0-9]\([0-9][0-9]*\) kbytes\/second.*/\1/p' $CAP | head -n 1 | awk '
    {
      print int($1 / 125 + 0.5)
    }
  ')}"
}

rate() {
  B=$(($1 * 125 / 4))
  [ $B -lt 100 ] && B=100
  echo "limit rate over $(($1 * 125)) kbytes/second burst $B kbytes"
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
  cp $CAP "$D/cap.before"
  speed_file "$1" "$2" >"$D/cap.new"
  cat "$D/cap.new" >$CAP
  OK=0
  if fw4 check >/dev/null 2>&1; then /etc/init.d/firewall reload >/dev/null 2>&1 9>&-; else
    cat "$D/cap.before" >$CAP
    OK=1
  fi
  rm -f "$D/cap.new" "$D/cap.before"; return $OK
}

# Guests use AdGuard. If one of its servers stops working, use the other one.
DNS=${DNS_FILE:-/etc/nftables.d/50-guest-dns.nft}
asks() { nslookup adguard-dns.io "$1" >/dev/null 2>&1 8>&-; }

dns_check() {
  [ -e "$DNS" ] || return 0
  exec 8>/tmp/guest-dns-lock
  flock -n 8 || return 0
  A=$DNS_1
  B=$DNS_2
  grep -qF "$DNS_1" "$DNS" || {
    A=$DNS_2
    B=$DNS_1
  }
  grep -qF "$A" "$DNS" || return 0
  asks $A && return 0
  sleep 5
  asks $A && return 0
  # Neither one works, so the internet is down. Changing would not help.
  asks $B || return 0
  cp "$DNS" "$D/dns.before"
  sed "s/$(echo $A | sed 's/\./\\./g')/$B/g" "$D/dns.before" >"$DNS"
  if fw4 check >/dev/null 2>&1; then
    /etc/init.d/firewall reload >/dev/null 2>&1 8>&- 9>&-
    logger -t guest "AdGuard $A did not answer, now using $B" 2>/dev/null
  else cat "$D/dns.before" >"$DNS"; fi
  rm -f "$D/dns.before"
  return 0
}

# Disconnect a device for 5 seconds. An iPhone needs that long to show the login page again.
kick() {
  [ -n "$GUEST_DIR" ] && return 0
  BAN=$(saved ban | tr -dc 0-9)
  BAN=${BAN:-5000}
  for i in "/sys/class/net/$GUEST_IF"/brif/*; do
    for c in $(echo "$1" | tr ',' ' '); do
      ubus call "hostapd.${i##*/}" del_client "{\"addr\":\"$c\",\"reason\":1,\"deauth\":true,\"ban_time\":$BAN}" >/dev/null 2>&1
    done
  done
  return 0
}

# Speed limits for my own devices. The router can only slow down what it sends, so uploads need an extra step.
LIMITER=speed-limit

bridge_of() {
  case "$1" in
    main) uci -q get "network.$HOME_NET.device" ;;
    open) uci -q get "network.${SECOND_NET:-none}.device" ;;
  esac
}

# Checks if the limits are still there. A network restart removes them.
limits_ok() {
  for n in main open; do
    W=$(grep -c "|$n$" "$D/limits")
    B=$(bridge_of $n)
    [ -n "$B" ] || continue
    [ "$(tc class show dev "$B" 2>/dev/null | grep -c '^class htb 7a:')|$(tc filter show dev "$B" parent ffff: 2>/dev/null | grep -c "$LIMITER")" = "$W|$W" ] || return 1
  done
}

limits_apply() {
  for n in main open; do
    B=$(bridge_of $n)
    [ -n "$B" ] || continue
    if grep -q "|$n$" "$D/limits" || tc qdisc show dev "$B" | grep -q 'htb 7a:'; then
      tc qdisc del dev "$B" root
      tc qdisc del dev "$B" ingress
    fi 2>/dev/null
  done
  ip link del $LIMITER 2>/dev/null
  [ -s "$D/limits" ] || return 0
  ip link add $LIMITER type ifb && ip link set $LIMITER up && tc qdisc add dev $LIMITER root handle 7a: htb || return 1
  i=0
  while IFS='|' read -r m v n; do
    B=$(bridge_of "$n")
    [ -n "$B" ] || continue
    i=$((i + 1))
    c=7a:$(printf %x $i)
    tc qdisc show dev "$B" | grep -q 'htb 7a:' || { tc qdisc add dev "$B" root handle 7a: htb && tc qdisc add dev "$B" handle ffff: ingress; } || return 1
    for d in "$B" $LIMITER; do
      tc class add dev "$d" parent 7a: classid $c htb rate "${v}mbit" quantum 3028 || return 1
      # Keeps calls smooth while something is downloading.
      tc qdisc add dev "$d" parent $c fq_codel 2>/dev/null
    done
    tc filter add dev "$B" parent 7a: protocol all prio 1 flower dst_mac "$m" classid $c && tc filter add dev $LIMITER parent 7a: protocol all prio 1 flower src_mac "$m" classid $c &&
      tc filter add dev "$B" parent ffff: protocol all prio 1 flower src_mac "$m" action mirred egress redirect dev $LIMITER || return 1
  done <"$D/limits"
}
