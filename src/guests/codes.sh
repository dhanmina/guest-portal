# The codes, and what happens after too many wrong ones.
WAIT=$LOCKOUT # How long a device waits after too many wrong codes.
MANY=100      # After this many wrong codes in a day, the master code stops until midnight.

six_digits() {
  case "$1" in
    *[!0-9]*) return 1 ;;
    ??????) return 0 ;;
  esac
  return 1
}

# Checks if a code is used now, or was used before.
taken() {
  [ "$1" = "$(saved code)" ] || [ "$1" = "$(saved master)" ] || {
    cut -d'|' -f2 "$D/visits"
    cut -d'|' -f1 "$D/old"
  } | grep -qx "$1"
}

# Puts a code that was never used in CODE.
pick_code() {
  while :; do
    CODE=$(LC_ALL=C tr -dc 0-9 </dev/urandom 2>/dev/null | head -c 6)
    taken "$CODE" || break
  done
}

new_daily_code() {
  local before
  pick_code
  before=$(saved code)
  echo "$CODE" >"$D/code.new" && {
    flush "$D/code"
    mv "$D/code.new" "$D/code"
  }
  six_digits "$before" && echo "$before|$NOW||" >>"$D/old"
  return 0
}

paused() { [ "$(cat "$FAILS.total" 2>/dev/null || echo 0)" -ge "$MANY" ]; }

forget_tries() {
  : >"$FAILS"
  rm -f "$FAILS.total"
}

# Make a new code, so a blocked device cannot use the one it knows.
change_known_codes() {
  local used
  for used in $(awk -F'|' -v macs=",$MACS," -v today=$((MIDNIGHT - 86400)) '
    !index(macs, "," $1 ",") {
      next
    }
    file == "guests" {
      print $3
    }
    file == "seen" {
      print ($6 == "daily" || $6 == "") && $3 < today ? "old" : $6
    }
  ' file=guests "$D/guests" file=seen "$D/seen" | sort -u); do
    case "$used" in
      daily)
        new_daily_code
        NOTE="$NOTE The daily code is new."
        ;;
      # Don't change visit codes. That would feel rude to family.
      v*) [ -z "$(visit "$used" id)" ] || NOTE="$NOTE $(visit "$used" name) keeps its code." ;;
      master) NOTE="$NOTE They used the master code, so change that too." ;;
    esac
  done
}
