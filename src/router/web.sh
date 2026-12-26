# Sets up one web page. Any wrong address also opens it.
web() {
  S=uhttpd.$1
  uci -q get "$S" >/dev/null || {
    uci set "$S=uhttpd"
    for a in $2; do uci add_list "$S.listen_http=$a"; done
  }
  [ "$(uci -q get "$S.home")|$(uci -q get "$S.error_page")|$(uci -q get "$S.max_requests")|$(uci -q get "$S.no_dirlists")" != "$3|/pages/$4|12|1" ] || return 0
  uci set "$S.no_dirlists=1"
  uci set "$S.home=$3"
  uci set "$S.cgi_prefix=/pages"
  uci set "$S.error_page=/pages/$4"
  uci -q delete "$S.alias" || true
  uci add_list "$S.alias=/$4"
  [ -z "$5" ] || uci add_list "$S.alias=/$5"
  for p in $4 $5; do
    uci add_list "$S.alias=/cgi-bin/$p"
    mkdir -p "$3/pages/cgi-bin"
    ln -sf "../$p" "$3/pages/cgi-bin/$p"
  done
  uci set "$S.max_requests=12"
  WEB=1 # The normal limit is 3 visitors at a time, too few for a party.
}

web_done() {
  [ -z "$WEB" ] || {
    uci commit uhttpd
    /etc/init.d/uhttpd restart || true
    sleep 2
  }
}

put() {
  mkdir -p "${2%/*}"
  cp "$N/$1" "$2.new"
  chmod "$3" "$2.new"
  mv "$2.new" "$2"
}
