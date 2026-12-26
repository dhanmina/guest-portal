# Undo works for one minute. It only puts back what was removed.
UNDO=${GUEST_DIR:-/tmp}/guest-undo

# Save what is about to change: the visit in ID, or else the devices in MACS.
undo_keep() {
  {
    echo "t|$NOW"
    echo "c|$(saved code)"
    awk -F'|' -v macs=",$MACS," -v id="$ID" '
      id != "" ? $3 == id : index(macs, "," $1 ",") {
        print "g|" $0
      }
    ' "$D/guests"
    if [ -n "$ID" ]; then
      awk -F'|' -v id="$ID" '$1 == id { print "v|" $0 }' "$D/visits"
    else
      echo "b|$MACS"
    fi
  } >"$UNDO"
}

undo_saved() { sed -n "s/^$1|//p" "$UNDO"; }

undo() {
  [ -s "$UNDO" ] && [ "$(undo_saved t)" = "$1" ] && [ $((NOW - $1)) -le 60 ] || {
    echo 'It is too late to undo that.'
    row 'Menu|m'
    return
  }
  undo_visit "$(undo_saved v)"
  undo_block "$(undo_saved b)"
  undo_guests
  rm -f "$UNDO"
  apply
  echo 'Undone. Everything is back.'
  echo 'A device can take a minute to reconnect.'
  row 'Menu|m'
}

undo_visit() {
  [ -n "$1" ] || return
  sed -i "/^$(echo "$1" | cut -d'|' -f2)|/d" "$D/old"
  echo "$1" >>"$D/visits"
}

# Blocking a device can change the daily code, so put the old code back too.
undo_block() {
  local code
  [ -n "$1" ] && grep -qx "$1" "$D/blocked" || return
  sed -i "/^$1$/d" "$D/blocked"
  code=$(undo_saved c)
  [ "$code" != "$(saved code)" ] || return
  sed -i "/^$code|/d" "$D/old"
  echo "$(saved code)|$NOW||" >>"$D/old"
  echo "$code" >"$D/code"
}

undo_guests() {
  undo_saved g | while IFS= read -r guest; do
    MACS=${guest%%|*}
    ! grep -q "^$MACS|" "$D/guests" || continue
    echo "$guest" >>"$D/guests"
    rewrite "$D/seen" -v mac="$MACS" '$1 == mac { $4 = 0 } { print }'
  done
}
