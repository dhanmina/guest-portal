# Visits: a code for a family or a person, for as long as they stay.

# Gets one detail of a visit, for example: visit "$ID" name
visit() {
  local id code ends name one_device device earlier lost
  while IFS='|' read -r id code ends name one_device device earlier lost || [ -n "$id" ]; do
    [ "$id" = "$1" ] || continue
    case "$2" in
      id) echo "$id" ;;
      code) echo "$code" ;;
      ends) echo "$ends" ;;
      name) echo "$name" ;;
      one_device) echo "$one_device" ;;
      device) echo "$device" ;;
      earlier) echo "$earlier" ;;
      lost) echo "$lost" ;;
    esac
    return
  done <"$D/visits"
}

one_device() { [ "$(visit "$1" one_device)" = 1 ]; }

# Every new visit gets a new code. Old codes never come back.
add_visit() {
  local number=$NOW
  pick_code
  while [ -n "$(visit "v$number" id)" ]; do number=$((number + 1)); done
  NEW_ID=v$number
  echo "$NEW_ID|$CODE|$ENDS|$NAME|$ONE|||" >>"$D/visits"
}

# Ends visits. Their codes will say "expired" instead of "wrong".
retire() {
  awk -F'|' -v OFS='|' -v now="$NOW" -v id="$ID" "$1"' { print $2, now, $4, $5 }' "$D/visits" >>"$D/old"
  rewrite "$D/visits" -v id="$ID" "!($1)"
}

# Checks if another visit already has this name.
name_used() {
  awk -F'|' -v own="$1" -v groups_only="$2" -v name="$NAME" -v now="$NOW" '
    $3 > now && $1 != own && (!groups_only || $5 != 1) && tolower($4) == tolower(name) {
      found = 1
    }
    END {
      exit !found
    }
  ' "$D/visits" && ERROR="$NAME already has a visit. Use another name, or add to that visit."
}

# Turns 3 (days) or 1h (one hour) into an end time.
visit_end() {
  local hours
  if [ "$OPEN" = 1 ]; then
    ENDS=$FOREVER
    return
  fi
  case "$VALUE" in
    *h)
      hours=${VALUE%h}
      [ "${hours:-0}" -ge 1 ] && [ "$hours" -le 23 ] || fail "Pick 1 to 23 hours." || return
      ENDS=$((NOW + hours * 3600))
      ;;
    *)
      [ "$VALUE" -ge 0 ] && [ "$VALUE" -le 60 ] || fail "Pick 0 to 60 days." || return
      ENDS=$((MIDNIGHT + VALUE * 86400))
      ;;
  esac
}

# This code works on one device at a time. The new device gets it, the old one signs out.
# Needs a visit and a device. GONE is the device that has to leave.
hold() {
  local before
  GONE=""
  one_device "$1" || return 0
  before=$(visit "$1" device)
  [ "$before" != "$2" ] || return 0
  move_code "$1" "$2"
  if [ -n "$before" ]; then
    if grep -q "^$before|[0-9]*|$1|" "$D/guests"; then
      sed -i "/^$before|[0-9]*|$1|/d" "$D/guests"
      GONE=$before
      left "$before"
    fi
    # Phones can change their Wi-Fi address, so give the new address the old name.
    if ! grep -q "^$2|" "$D/names" && ! grep -q "^$before|" "$D/guests"; then
      same_phone "$before" "$2"
    fi
  fi
  grep -q "^$2|" "$D/names" || echo "$2|$(visit "$1" name)" >>"$D/names"
}

# When the first device takes its code back, the others cannot use it again.
move_code() {
  rewrite "$D/visits" -v id="$1" -v mac="$2" '
    function add(list, item) {
      return list (list == "" ? "" : " ") item
    }
    $1 == id {
      $6 = mac
      count = split($7, had, " ")
      $7 = ""
      for (i = 1; i <= count; i++) {
        if (back) {
          $8 = add($8, had[i])
        } else {
          $7 = add($7, had[i])
        }
        if (had[i] == mac) {
          back = 1
        }
      }
      if (!back) {
        $7 = add($7, mac)
      }
    }
    {
      print
    }
  '
}

# Gives everything we know about the first address to the second one.
same_phone() {
  local file
  for file in "$D/names" "$D/seen" "$USE"; do
    [ -e "$file" ] || continue
    rewrite "$file" -v before="$1" -v mac="$2" '
      $1 == mac {
        next
      }
      $1 == before {
        $1 = mac
      }
      {
        print
      }
    '
  done
}

# Checks if this device lost the code to its owner.
done_with() {
  case " $(visit "$1" lost) " in *" $2 "*) return 0 ;; esac
  return 1
}

# The code this device is using now. Only for 15 minutes after it joined, because someone
# could copy its Wi-Fi address later to see the code.
own_code() {
  awk -F'|' -v mac="$1" -v now="$NOW" '
    file == "guests" {
      if ($1 == mac && $2 > now && now - $4 < 900) {
        id = $3
      }
      next
    }
    $1 == id && $3 > now {
      print $2 ($5 != 1 ? " shared" : "")
      exit
    }
  ' file=guests "$D/guests" file=visits "$D/visits"
}
