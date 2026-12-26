# The files where everything is saved. Each line is one device, visit or code.
#
#   guests:   mac|online until|how|joined|daily code      (how: daily, master, you, or a visit's id)
#   names:    mac|name
#   seen:     mac|first visit|last sign-in|signed out|visits|how|visit name      (kept for 90 days)
#   visits:   id|code|ends|name|1 if for one device|device using it|devices before it|devices that lost it
#   old:      old code|when it ended|name|1 if for one device      (kept for 90 days)
#   notnow:   mac|how many times|last time|no alerts until      (kept for 7 days)
#   blocked:  mac
#   fails:    mac|wrong codes

NOW=$(date '+%s %H:%M:%S')
hms=${NOW#* }
NOW=${NOW% *}
h=${hms%%:*}
s=${hms##*:}
m=${hms#*:}
m=${m%:*}
MIDNIGHT=$((NOW - ${h#0} * 3600 - ${m#0} * 60 - ${s#0} + 86400))
WEEK=604800
FOREVER=2147400000 # Means the visit has no end date.
# How long a device waits after too many wrong codes.
WAIT=$LOCKOUT
MANY=100 # After this many wrong codes in a day, the master code stops until midnight.
ERROR=""
NOTE=""
ASKED=""
GONE=""
KNOCK=${GUEST_DIR:-/tmp}/guest-knock
# Devices showing a QR. Each line is: secret|mac|time|number
[ "$DEMO" = 1 ] && KNOCK=$D/knock

waiting() {
  awk -F'|' -v now="$NOW" 'now - $3 < 300 { print $4 "|" $1 }' "$KNOCK" 2>/dev/null
}

knocked() {
  awk -F'|' -v l="$LET" -v now="$NOW" '
    l != "" && $1 == l && now - $3 < 600 {
      print $2
    }
  ' "$KNOCK" 2>/dev/null
}

# Everyone who is waiting goes in one message, so a family is one alert and not five.
#
#   alerts:   mac|since|open, in, gone, no or blocked|number|1 if I was told|message id
#   group:    message id|last alert|live, mine or closed      (mine: I am using it now)
ALERTS=${GUEST_DIR:-/tmp}/guest-alerts
GROUP=${GUEST_DIR:-/tmp}/guest-group
TOLD=${GUEST_DIR:-/tmp}/guest-told
MUTE=${GUEST_DIR:-/tmp}/guest-mute
bot_on() { [ "$TELEGRAM" = 1 ] && [ "$DEMO" = 0 ] && [ -s "$D/bot" ]; }

# Send the message, but don't wait for it.
tell() {
  bot_on || return 0
  ("${GUEST_BOT:-/usr/bin/guestbot}" notify "$@" >/dev/null 2>&1 </dev/null 9>&- &)
}

# Checks if we already said this today, so it is only said once.
told() {
  grep -qxF "$1|$(date +%Y%m%d)" "$TOLD" 2>/dev/null && return 0
  echo "$1|$(date +%Y%m%d)" >>"$TOLD"; return 1
}

muted() { [ "$(cat "$MUTE" 2>/dev/null || echo 0)" -gt "$NOW" ]; }

# A device is showing a QR, so tell me.
alert() {
  bot_on || return 0
  touch "$ALERTS"
  L=$(grep "^$1|" "$ALERTS")
  WAS=$(echo "$L" | cut -d'|' -f3)
  AT=$(echo "$L" | cut -d'|' -f2)
  HEARD=0
  [ "$WAS" = open ] && return 0
  muted && return 0
  # I said "Not now", so stay quiet.
  [ "$(awk -F'|' -v m="$1" '
    $1 == m {
      q = $4
    }
    END {
      print q + 0
    }
  ' "$D/notnow")" -le "$NOW" ] || return 0
  # It came back within 15 minutes, so no new alert.
  [ "$WAS" = gone ] && [ $((NOW - AT)) -lt 900 ] && HEARD=$(echo "$L" | cut -d'|' -f5) || AT=$NOW
  sed -i "/^$1|/d" "$ALERTS"
  echo "$1|$AT|open|$2|$HEARD|" >>"$ALERTS"
  tell group
}

# These devices stopped waiting. The reason is in, gone, no or blocked.
alert_over() {
  SAID=" " # Update each message only once.
  for a in $(echo "$1" | tr ',' ' '); do
    case "$2" in in | blocked) [ ! -s "$D/notnow" ] || sed -i "/^$a|/d" "$D/notnow" ;; esac
    [ -s "$ALERTS" ] || continue
    W=$(grep "^$a|" "$ALERTS" | cut -d'|' -f3)
    case "$W$2" in open* | noin | noblocked) ;; *) continue ;; esac
    sed -i "s/^\($a|[0-9]*|\)$W|/\1$2|/" "$ALERTS"
    W=$(grep "^$a|" "$ALERTS" | cut -d'|' -f6)
    case "$SAID" in *" ${W:-none} "*) ;; *)
      SAID="$SAID${W:-none} "
      [ -n "$HOLD" ] || tell group "$a"
      ;;
    esac
  done
  return 0
}

TYPED=$KNOCK-old # Devices that typed an old code, so we can guess their name.

typed_by() {
  awk -F'|' -v m="$1" -v now="$NOW" '
    $1 == m && now - $3 < 900 {
      n = $2
    }
    END {
      print n
    }
  ' "$TYPED" 2>/dev/null
}

# The best name we have for this device.
who_is() {
  N=$(typed_by "$1")
  [ -n "$N" ] && echo "$N" || awk -F'|' -v m="$1" '$1 == m { print $2; exit }' "$D/names"
}

umask 077

start() {
  for F in \
    "$D/names" "$D/guests" "$D/blocked" "$D/seen" "$D/visits" "$D/devices" "$D/old" "$D/notnow" \
    "$D/limits" "$FAILS"; do
    [ -e "$F" ] || : >"$F"
  done
}

one_at_a_time() {
  exec 9>"$LOCK"
  flock 9
}

# Changes a file with a small awk program.
edit() {
  awk -F'|' -v OFS='|' -v M=",$MACS," -v V="$VALUE" -v now="$NOW" "$2" "$1" >"$1.new" && {
    flush "$1"
    mv "$1.new" "$1"
  }
}

# Finish saving first, or a power cut could lose the file.
flush() {
  case "$1" in /etc/*) sync ;; esac
}

saved() { cat "$D/$1" 2>/dev/null; }

taken() {
  [ "$1" = "$(saved code)" ] || [ "$1" = "$(saved master)" ] || {
    cut -d'|' -f2 "$D/visits"
    cut -d'|' -f1 "$D/old"
  } | grep -qx "$1"
}

fresh() {
  while :; do
    C=$(LC_ALL=C tr -dc 0-9 </dev/urandom 2>/dev/null | head -c 6)
    taken "$C" || break
  done
}

six_digits() {
  case "$1" in *[!0-9]*) return 1 ;; ??????) return 0 ;; esac
  return 1
}

new_code() {
  fresh
  C1=$(saved code)
  echo "$C" >"$D/code.new" && {
    flush "$D/code"
    mv "$D/code.new" "$D/code"
  }
  six_digits "$C1" && echo "$C1|$NOW||" >>"$D/old"; return 0
}

# Ends visits. Their codes will say "expired" instead of "wrong".
retire() {
  awk -F'|' -v OFS='|' -v now="$NOW" -v i="$ID" "$1"' { print $2, now, $4, $5 }' "$D/visits" >>"$D/old"
  awk -F'|' -v now="$NOW" -v i="$ID" "!($1)" "$D/visits" >"$D/visits.new" && {
    flush "$D/visits"
    mv "$D/visits.new" "$D/visits"
  }
}

one_device() { [ "$(visit "$1" 5)" = 1 ]; }

# This code works on one device at a time. The new device gets it, the old one signs out.
hold() {
  GONE=""
  one_device "$1" || return 0
  O=$(visit "$1" 6)
  [ "$O" != "$2" ] || return 0
  # When the first device takes its code back, the others cannot use it again.
  awk -F'|' -v OFS='|' -v i="$1" -v m="$2" '
    $1 == i {
      $6 = m
      n = split($7, had, " ")
      $7 = ""
      for (k = 1; k <= n; k++) {
        if (back) {
          $8 = $8 ($8 == "" ? "" : " ") had[k]
        } else {
          $7 = $7 ($7 == "" ? "" : " ") had[k]
        }
        if (had[k] == m) {
          back = 1
        }
      }
      if (! back) {
        $7 = $7 ($7 == "" ? "" : " ") m
      }
    }
    {
      print
    }
  ' "$D/visits" >"$D/visits.new" && mv "$D/visits.new" "$D/visits"
  if [ -n "$O" ]; then
    if grep -q "^$O|[0-9]*|$1|" "$D/guests"; then
      sed -i "/^$O|[0-9]*|$1|/d" "$D/guests"
      GONE=$O
      KEEP=$MACS
      MACS=$O
      left
      MACS=$KEEP
    fi
    # Phones can change their Wi-Fi address, so give the new address the old name.
    if ! grep -q "^$2|" "$D/names" && ! grep -q "^$O|" "$D/guests"; then
      for F in "$D/names" "$D/seen" "$USE"; do
        [ -e "$F" ] || continue
        awk -F'|' -v OFS='|' -v o="$O" -v m="$2" '
          $1 == m {
            next
          }
          $1 == o {
            $1 = m
          }
          {
            print
          }
        ' "$F" >"$F.new" && mv "$F.new" "$F"
      done
    fi
  fi
  grep -q "^$2|" "$D/names" || echo "$2|$(visit "$1" 4)" >>"$D/names"
}

done_with() {
  case " $(visit "$1" 8) " in *" $2 "*) return 0 ;; esac
  return 1
}

# The code this device is using now.
own_code() {
  awk -F'|' -v m="$1" -v now="$NOW" '
    f == 1 {
      if ($1 == m && $2 > now) {
        v = $3
      }
      next
    }
    $1 == v && $3 > now {
      print $2 ($5 != 1 ? " shared" : "")
      exit
    }
  ' f=1 "$D/guests" f=2 "$D/visits"
}

# Gets one detail of a visit.
visit() {
  awk -F'|' -v i="$1" -v n="$2" '$1 == i { print $n }' "$D/visits"
}

paused() { [ "$(cat "$FAILS.total" 2>/dev/null || echo 0)" -ge "$MANY" ]; }

forget_tries() {
  : >"$FAILS"
  rm -f "$FAILS.total"
}

# Saves who signed in. The same code within 2 minutes is still the same visit.
arrived() {
  for c in $(echo "$MACS" | tr ',' ' '); do
    awk -F'|' -v OFS='|' -v m="$c" -v now="$NOW" -v how="$HOW" -v v="$(visit "$HOW" 4)" '
      $1 == m {
        if (now - $3 > 120 || $6 != how) {
          $5 += 1
        }
        $3 = now
        $6 = how
        $7 = v
        f = 1
      }
      {
        print
      }
      END {
        if (! f) {
          print m, now, now, 0, 1, how, v
        }
      }
    ' "$D/seen" >"$D/seen.new" && mv "$D/seen.new" "$D/seen"
  done
}

# Make a new code, so a blocked device cannot use the one it knows.
change_known_codes() {
  for h in $(awk -F'|' -v M=",$MACS," -v today=$((MIDNIGHT - 86400)) '
    f == 1 && index(M, "," $1 ",") {
      print $3
    }
    f == 2 && index(M, "," $1 ",") {
      print ($6 == "daily" || $6 == "") && $3 < today ? "old" : $6
    }
  ' f=1 "$D/guests" f=2 "$D/seen" | sort -u); do
    case "$h" in
      daily)
        new_code
        NOTE="$NOTE The daily code is new."
        ;;
      # Don't change visit codes. That would feel rude to family.
      v*) [ -n "$(visit "$h" 1)" ] && NOTE="$NOTE $(visit "$h" 4) keeps its code." ;;
      master) NOTE="$NOTE They used the master code, so change that too." ;;
    esac
  done
}

# These devices signed out.
left() {
  edit "$D/seen" 'index(M, "," $1 ",") { $4 = now } { print }'
}

# Every new visit gets a new code. Old codes never come back.
add_visit() {
  fresh
  I=$NOW
  while [ -n "$(visit "v$I" 1)" ]; do I=$((I + 1)); done
  echo "v$I|$C|$E|$NAME|$ONE|||" >>"$D/visits"
}

# Checks if another visit already has this name.
name_used() {
  awk -F'|' -v i="$1" -v only="$2" -v n="$NAME" -v now="$NOW" '
    $3 > now && $1 != i && (! only || $5 != 1) && tolower($4) == tolower(n) {
      f = 1
    }
    END {
      exit ! f
    }
  ' "$D/visits" && ERROR="$NAME already has a visit. Use another name, or add to that visit."
}

# Turns 3 (days) or 1h (one hour) into an end time.
visit_end() {
  if [ "$OPEN" = 1 ]; then
    E=$FOREVER
    return
  fi
  case "$VALUE" in *h)
    H=${VALUE%h}
    [ "${H:-0}" -ge 1 ] && [ "$H" -le 23 ] || {
      ERROR="Pick 1 to 23 hours."
      return 1
    }
    E=$((NOW + H * 3600)); return
    ;;
  esac
  if [ "$VALUE" -ge 0 ] && [ "$VALUE" -le 60 ]; then
    E=$((MIDNIGHT + VALUE * 86400))
  else
    ERROR="Pick 0 to 60 days."
    return 1
  fi
}

# How much data each device used. Saved once an hour, so the router's storage lasts longer.
USE=${GUEST_DIR:-/tmp}/guest-use
[ "$DEMO" = 1 ] && USE=$D/use

# Add what was used since the last minute.
count_data() {
  [ -e "$USE" ] || cat "$D/use" >"$USE" 2>/dev/null || : >"$USE"
  counters >"$USE.now"
  macs_of_ips | awk -F'|' -v OFS='|' -v day="$(date +%Y%m%d)" -v month="$(date +%Y%m)" '
    f == 1 {
      mac[$1] = $2
      next
    }
    f == 2 {
      if ($1 in mac) {
        add[mac[$1]] += $2
      }
      next
    }
    {
      t = ($2 == day) ? $3 : 0
      m = ($4 == month) ? $5 : 0
      t += add[$1]
      m += add[$1]
      delete add[$1]
      if (m > 0) {
        printf "%s|%s|%.0f|%s|%.0f\n", $1, day, t, month, m
      }
    }
    END {
      for (x in add) {
        if (add[x] > 0) {
          printf "%s|%s|%.0f|%s|%.0f\n", x, day, add[x], month, add[x]
        }
      }
    }
  ' f=1 - f=2 "$USE.now" f=3 "$USE" >"$USE.new" && mv "$USE.new" "$USE"
  [ "$(date +%M)" = 00 ] && cp "$USE" "$D/use"
  return 0
}

name_device() {
  edit "$D/devices" '!index(M, "," $1 ",")'
  [ -n "$1" ] && echo "$MACS|$1" >>"$D/devices"
}

# Add, remove, rename or limit one of my own devices.
device() {
  case "$NET" in main | open) ;; *) return ;; esac
  case "$MACS" in ??:??:??:??:??:??) ;; *)
    ERROR="That is not a Wi-Fi address. It looks like 1a:2b:3c:4d:5e:6f."
    return
    ;;
  esac
  case "$MACS" in ?[13579bdf]:* | 00:00:00:00:00:00)
    ERROR="That address cannot belong to a device. Check it again."
    return
    ;;
  esac
  HERE=0
  net_macs "$NET" | grep -qx "$MACS" && HERE=1
  if [ "$ACTION" = namedevice ]; then
    [ $HERE = 1 ] && name_device "$NAME"; return
  fi
  if [ "$ACTION" = limit ]; then # The speed in Mbps. 0 means no limit.
    case "$VALUE" in '' | *[!0-9]* | ?????*) VALUE=-1 ;; esac
    [ $HERE = 1 ] && [ "$VALUE" -ge 0 ] && [ "$VALUE" -le 1000 ] || {
      ERROR="Pick 1 to 1000 Mbps."
      return
    }
    cp "$D/limits" "$D/limits.before"
    edit "$D/limits" '!index(M, "," $1 ",")'
    [ "$VALUE" = 0 ] || echo "$MACS|$VALUE|$NET" >>"$D/limits"
    if ! { limits_apply && limits_ok; } 2>/dev/null; then
      mv "$D/limits.before" "$D/limits"
      limits_apply 2>/dev/null
      ERROR="The router did not accept that limit. Nothing changed."
    fi
    rm -f "$D/limits.before"
    return
  fi
  net_locked "$NET" || {
    ERROR="$(net_ssid "$NET") is not locked."; return
  }
  if [ "$ACTION" = adddevice ]; then
    [ -n "$NAME" ] || {
      ERROR="Give the device a name."
      return
    }
    [ $HERE = 0 ] || {
      name_device "$NAME"
      NOTE="It was already on the list."
      return
    }
    device_change "$NET" add "$MACS" && name_device "$NAME" || ERROR="The Wi-Fi is still changing. Try again in a minute."
  else
    [ $HERE = 1 ] || return
    [ "$(net_macs "$NET" | grep -c :)" -gt 1 ] || {
      ERROR="This is the last device. The list cannot be empty."
      return
    }
    [ "$(my_mac)" != "$MACS" ] || {
      ERROR="You are using this device right now, so it cannot be removed from here."
      return
    }
    device_change "$NET" drop "$MACS" || {
      ERROR="The Wi-Fi is still changing. Try again in a minute."
      return
    }
    grep -q "^$MACS|" "$D/limits" && {
      edit "$D/limits" '!index(M, "," $1 ",")'
      limits_apply 2>/dev/null
    }
    return 0
  fi
}

# Shows if a Wi-Fi change is still being saved.
turning() {
  [ -e "$BUSY/want" ] && [ $((NOW - $(cat "$BUSY/at" 2>/dev/null || echo "$NOW"))) -le 300 ] && cat "$BUSY/want"
}

act() {
  case "$ACTION" in
    knocked)
      ASKED=$(knocked)
      [ -n "$ASKED" ] || ERROR="That QR is too old. Open a new one on the device."; return
      ;;
    letin | move) # Let in a device from its QR, or move the ones I ticked.
      if [ "$ACTION" = letin ]; then
        MACS=$(knocked)
        [ -n "$MACS" ] || {
          ERROR="That QR is too old. Open a new one on the device."
          return
        }
      else
        MACS=$(for c in $(echo "$MACS" | tr ',' ' '); do cat "$D/guests" "$D/seen" | grep -q "^$c|" && echo "$c"; done | tr '\n' ',' | sed 's/,$//')
        [ -n "$MACS" ] || {
          ERROR="Pick a device first."
          return
        }
      fi
      for c in $(echo "$MACS" | tr ',' ' '); do grep -qx "$c" "$D/blocked" && {
        ERROR="You blocked this device. Unblock it first."
        return
      }; done
      case "$MACS" in *,*)
        SEVERAL=1
        NAME2=""
        ;;
      *)
        SEVERAL=0
        NAME2=$PHONE
        ;;
      esac
      # Empty means its own code, "new" means a new group. Anything else is a visit to join.
      case "$TO" in
        v*)
          E=$(awk -F'|' -v i="$TO" -v now="$NOW" '$1 == i && $3 > now { print $3 }' "$D/visits")
          [ -n "$E" ] || {
            ERROR="That visit has ended. Pick another one."
            return
          }
          HOW=$TO
          # This visit was for one device. Now it takes more, so nobody goes offline.
          [ $SEVERAL = 0 ] || NAME=""
          awk -F'|' -v OFS='|' -v i="$HOW" -v m="$MACS" -v n=$SEVERAL '
            $1 == i && $5 == 1 && (n || $6 != "" && $6 != m) {
              $5 = $6 = $7 = $8 = ""
            }
            {
              print
            }
          ' "$D/visits" >"$D/visits.new" && mv "$D/visits.new" "$D/visits"
          ;;
        new)
          [ -n "$NAME" ] || {
            ERROR="Give the visit a name."
            return
          }
          name_used && return
          visit_end || return
          ONE=""
          add_visit
          HOW=v$I
          NAME=$NAME2
          ;;
        *)
          [ -n "$NAME" ] && [ $SEVERAL = 0 ] || {
            ERROR="Give the device a name first."
            return
          }
          name_used "" shared && return
          visit_end || return
          # Use the code this device already has, if there is one.
          HOW=$(awk -F'|' -v m="$MACS" -v n="$NAME" -v now="$NOW" '
            $5 == 1 && $3 > now && $6 == m {
              a = $1
            }
            $5 == 1 && $3 > now && tolower($4) == tolower(n) {
              b = $1
            }
            END {
              print a ? a : b
            }
          ' "$D/visits")
          if [ -z "$HOW" ]; then
            ONE=1
            add_visit
            HOW=v$I
          fi
          awk -F'|' -v OFS='|' -v i="$HOW" -v e="$E" -v n="$NAME" '
            $1 == i {
              $3 = e
              $4 = n
              $7 = ""
              $8 = ""
            }
            {
              print
            }
          ' "$D/visits" >"$D/visits.new" && mv "$D/visits.new" "$D/visits"
          ;;
      esac
      GONE=""
      [ $SEVERAL = 1 ] || hold "$HOW" "$MACS"
      edit "$D/guests" '!index(M, "," $1 ",")'
      for c in $(echo "$MACS" | tr ',' ' '); do echo "$c|$E|$HOW|$NOW" >>"$D/guests"; done
      [ -z "$NAME" ] || {
        edit "$D/names" '!index(M, "," $1 ",")'
        echo "$MACS|$NAME" >>"$D/names"
      }
      arrived
      NOTE="Their code is $(visit "$HOW" 2)"
      [ -z "$GONE" ] || NOTE="Another device with that name went offline. $NOTE"
      edit "$FAILS" '!index(M, "," $1 ",")'
      [ ! -e "$KNOCK" ] || edit "$KNOCK" '!index(M, "," $2 ",")'
      [ ! -e "$TYPED" ] || edit "$TYPED" '!index(M, "," $1 ",")'
      ;;
    adddevice | dropdevice | namedevice | limit)
      device
      return
      ;;
    signout)
      edit "$D/guests" '!index(M, "," $1 ",")'
      left
      ;;
    forget)
      edit "$D/seen" '!index(M, "," $1 ",")'
      edit "$D/names" '!index(M, "," $1 ",")'
      [ -e "$USE" ] && edit "$USE" '!index(M, "," $1 ",")'
      ;;
    block)
      change_known_codes
      edit "$D/guests" '!index(M, "," $1 ",")'
      edit "$D/blocked" '!index(M, "," $1 ",")'
      echo "$MACS" | tr ',' '\n' >>"$D/blocked"
      left
      ;;
    unblock) edit "$D/blocked" '!index(M, "," $1 ",")' ;;
    tries) edit "$FAILS" '!index(M, "," $1 ",")' ;;
    alltries) forget_tries ;;
    name)
      edit "$D/names" '!index(M, "," $1 ",")'
      [ -n "$VALUE" ] && echo "$MACS|$VALUE" >>"$D/names"
      ;;
    newcode) new_code ;;
    master)
      case "$VALUE" in [0-9][0-9][0-9][0-9][0-9][0-9]) ;; *)
        ERROR="The master code needs 6 digits."
        return
        ;;
      esac
      [ "$VALUE" = "$(saved master)" ] || { taken "$VALUE" && {
        ERROR="That code is already in use. Pick a different one."
        return
      }; }
      echo "$VALUE" >"$D/master"
      ;;
    visitname)
      O=$(visit "$ID" 4)
      [ -n "$NAME" ] && [ -n "$O" ] || {
        ERROR="Give the visit a name."
        return
      }
      name_used "$ID" && return
      awk -F'|' -v OFS='|' -v i="$ID" -v n="$NAME" '
        $1 == i {
          $4 = n
        }
        {
          print
        }
      ' "$D/visits" >"$D/visits.new" && mv "$D/visits.new" "$D/visits"
      # The device was named after its visit, so rename it too.
      for c in $(awk -F'|' -v i="$ID" '$3 == i { print $1 }' "$D/guests"); do
        awk -F'|' -v OFS='|' -v m="$c" -v o="$O" -v n="$NAME" '
          $1 == m && $2 == o {
            $2 = n
          }
          {
            print
          }
        ' "$D/names" >"$D/names.new" && mv "$D/names.new" "$D/names"
      done
      ;;
    newvisit)
      [ -n "$NAME" ] || {
        ERROR="Give the visit a name."
        return
      }
      name_used && return
      visit_end || return
      add_visit
      ;;
    visitdays)
      visit_end || return
      for F in visits guests; do
        awk -F'|' -v OFS='|' -v i="$ID" -v f=$F -v e="$E" '
          f == "visits" && $1 == i {
            $3 = e
          }
          f == "guests" && $3 == i {
            $2 = e
          }
          {
            print
          }
        ' "$D/$F" >"$D/$F.new" && mv "$D/$F.new" "$D/$F"
      done
      ;;
    endvisit)
      MACS=$(awk -F'|' -v i="$ID" '$3 == i { printf "%s,", $1 }' "$D/guests")
      MACS=${MACS%,}
      [ -n "$ID" ] && retire '$1 == i'
      [ -n "$MACS" ] && {
        edit "$D/guests" '!index(M, "," $1 ",")'
        left
      }
      ;;
    speed)
      [ -n "$(speed_now)" ] || {
        ERROR="The speed limit file was not found."
        return
      }
      [ "$VALUE" -ge 1 ] && [ "$VALUE" -le 100 ] && [ "$TOTAL" -ge 1 ] && [ "$TOTAL" -le 100 ] || {
        ERROR="Pick 1 to 100 Mbps."
        return
      }
      [ "$VALUE" -le "$TOTAL" ] || {
        ERROR="The limit for everyone must be the bigger number."
        return
      }
      speed_set "$VALUE" "$TOTAL" || ERROR="The router did not accept that. The old limits are still on."
      ;;
    wifi)
      case "$VALUE" in on | off) ;; *) return ;; esac
      [ "$(wifi_now)" = "$VALUE" ] && return
      if wifi_begin "$VALUE"; then
        wifi_later
      else
        ERROR="$WIFI_NAME is still changing. Try again in a minute."
      fi
      return
      ;;
    "") return ;;
    *)
      ERROR="Unknown action."
      return
      ;;
  esac
  apply
  case "$ACTION" in
    signout | block | endvisit) kick "$MACS" ;;
    letin | move) [ -z "$GONE" ] || kick "$GONE" ;;
  esac
  case "$ACTION" in letin) alert_over "$MACS" in ;; block) alert_over "$MACS" blocked ;; esac
}
