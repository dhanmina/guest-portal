# Who was here before, and how much data they used.

# Saves who signed in. The same code within 2 minutes is still the same visit.
arrived() {
  rewrite "$D/seen" -v macs="$MACS" -v how="$HOW" -v visit_name="$(visit "$HOW" name)" '
    BEGIN {
      count = split(macs, mac, ",")
      for (i = 1; i <= count; i++) {
        if (mac[i] != "") {
          is_new[mac[i]] = 1
        }
      }
    }
    index("," macs ",", "," $1 ",") {
      if (now - $3 > 120 || $6 != how) {
        $5 += 1
      }
      $3 = now
      $6 = how
      $7 = visit_name
      delete is_new[$1]
    }
    {
      print
    }
    END {
      for (i = 1; i <= count; i++) {
        if (mac[i] in is_new) {
          print mac[i], now, now, 0, 1, how, visit_name
          delete is_new[mac[i]]
        }
      }
    }
  '
}

# These devices signed out. Without an argument, the ones in MACS.
left() {
  rewrite "$D/seen" -v macs=",${1:-$MACS}," '
    index(macs, "," $1 ",") {
      $4 = now
    }
    {
      print
    }
  '
}

# How much data each device used. Saved once an hour, so the router's storage lasts longer.
USE=${GUEST_DIR:-/tmp}/guest-use
[ "$DEMO" = 1 ] && USE=$D/use

# Add what was used since the last minute.
count_data() {
  [ -e "$USE" ] || cat "$D/use" >"$USE" 2>/dev/null || : >"$USE"
  counters >"$USE.now"
  macs_of_ips | awk -F'|' -v OFS='|' -v day="$TODAY" -v month="$MONTH" '
    file == "addresses" {
      mac[$1] = $2
      next
    }
    file == "counters" {
      if ($1 in mac) {
        added[mac[$1]] += $2
      }
      next
    }
    {
      today = ($2 == day ? $3 : 0) + added[$1]
      this_month = ($4 == month ? $5 : 0) + added[$1]
      delete added[$1]
      if (this_month > 0) {
        printf "%s|%s|%.0f|%s|%.0f\n", $1, day, today, month, this_month
      }
    }
    END {
      for (device in added) {
        if (added[device] > 0) {
          printf "%s|%s|%.0f|%s|%.0f\n", device, day, added[device], month, added[device]
        }
      }
    }
  ' file=addresses - file=counters "$USE.now" file=use "$USE" >"$USE.new" && mv "$USE.new" "$USE"
  [ "$MINUTE" = 00 ] && cp "$USE" "$D/use"
  return 0
}
