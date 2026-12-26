# The messages that the bot sends by itself.
# Send one kind of message: group, outs, many, paused or ends.
notify() {
  trap '' HUP
  TOKEN=$(saved bot)
  ME=$(saved bot-owner)
  [ -n "$TOKEN" ] && [ -n "$ME" ] || exit 0
  case "$1" in
    group) group "$2" ;;
    *)
      A=$(news "$@")
      [ -n "$A" ] || exit 0
      for n in 1 2 3 4 5; do
        R=$(send sendMessage "$ME" "$A")
        [ "$(j "$R" '@.ok')" = true ] && break
        sleep "${TG_WAIT:-60}"
      done
      ;;
  esac
}

news() {
  case "$1" in
    outs)
      echo '<b>Someone may be guessing codes</b>'
      echo "Device: $(name_of "$2")"
      echo "$((MAX * 2)) wrong codes, locked out twice today"
      row "Block|b:$(flat "$2")|Give tries back|y:$(flat "$2")"
      row 'Ignore|z'
      ;;
    many)
      echo '<b>Someone may be guessing codes</b>'
      echo "30 wrong codes today, from $(some "$(cut -d'|' -f1 "$FAILS" | sort -u | grep -c .)" device). All codes still work."
      row 'Ignore|z|Menu|m'
      ;;
    paused)
      echo '<b>Someone is guessing codes</b>'
      echo "$MANY wrong codes today. The master and visit codes do not work until midnight. The daily code does, and people who are online stay online."
      row 'Give tries back|x|Menu|m'
      ;;
    ends)
      ID=$2
      N=$(visit "$ID" 4)
      [ -n "$N" ] || return
      ON=" $(online) "
      K=$(awk -F'|' -v i="$ID" -v on="$ON" '
        $3 == i && index(on, " " $1 " ") {
          n++
        }
        END {
          print n + 0
        }
      ' "$D/guests")
      echo "<b>$N</b> ends tonight. $(some "$K" device) $([ "$K" = 1 ] && echo is || echo are) connected."
      row "1 more day|t:$ID:1|3 more days|t:$ID:3"
      row "Let it end|z:$ID"
      ;;
  esac
}

# Send or update the list of people who are waiting. $1 is the device that changed.
group() {
  exec 7>"$GROUP.lock"
  flock 7
  # Lock 7 lets only one message go out at a time. Lock 9 protects the guest files.
  one_at_a_time
  NOW=$(date +%s)
  touch "$ALERTS" "$GROUP"
  IFS='|' read -r ID AT MODE <"$GROUP"
  L=$(open_ones)
  NEWS=$(grep -c '|open|[0-9]*|0|' "$ALERTS")
  RANG=$(awk -v now="$NOW" 'now - $1 < 600' "$GROUP.rang" 2>/dev/null)
  if [ -n "$L" ] && [ "$NEWS" -gt 0 ] && { [ "$MODE" != live ] || [ $((NOW - AT)) -ge 300 ]; } && [ "$(echo "$RANG" | grep -c .)" -lt 5 ]; then
    A=$(qr_list "$L")
    exec 9>&-
    I=$(j "$(send sendMessage "$ME" "$A" "$(night)")" '@.result.message_id')
    [ -n "$I" ] || exit 0 # No internet. It tries again in a minute.
    one_at_a_time
    for m in $L; do sed -i "s/^\($m|[^|]*|[^|]*|[^|]*|\).*/\11|$I/" "$ALERTS"; done
    {
      [ -z "$RANG" ] || echo "$RANG"
      echo "$NOW"
    } >"$GROUP.rang"
    echo "$I|$NOW|live" >"$GROUP"
    LATER=$(open_ones)
    [ "$LATER" = "$L" ] && A="" || A=$(shown "$I" "$LATER")
    exec 9>&- # Someone left while the message was being sent.
    [ -z "$A" ] || send editMessageText "$ME" "$A" "&message_id=$I" >/dev/null
    [ "$MODE" != live ] || send editMessageText "$ME" 'The list is in a newer message.
#KB Menu|m' "&message_id=$ID" >/dev/null
    return
  fi
  # An older message about this device.
  OTHER=$(grep "^${1:-x}|" "$ALERTS" | cut -d'|' -f6)
  # The message I tapped already shows its answer.
  if [ -n "$ID" ] && [ "$ID" != "$TAPPED" ]; then
    A=""
    case "$MODE" in
      live) A=$(shown "$ID" "$L") ;;
      closed) if [ -n "$L" ] && [ "$NEWS" = 0 ]; then A=$(shown "$ID" "$L"); elif [ "$OTHER" = "$ID" ]; then A=$(shown "$ID" ""); fi ;;
    esac
    exec 9>&-
    [ -z "$A" ] || send editMessageText "$ME" "$A" "&message_id=$ID" >/dev/null
  fi
  if [ -n "$OTHER" ] && [ "$OTHER" != "$ID" ] && [ "$OTHER" != "$TAPPED" ]; then
    A=$(results "$OTHER")
    exec 9>&-
    send editMessageText "$ME" "$A" "&message_id=$OTHER" >/dev/null
  fi
}

# The text of an old message, as it should look now.
shown() {
  if [ -n "$2" ]; then
    for m in $2; do sed -i "s/^\($m|[^|]*|[^|]*|[^|]*|[^|]*|\).*/\1$1/" "$ALERTS"; done
    qr_list "$2"
    set_mode live
  else
    set_mode closed
    results "$1"
  fi
}

open_ones() { awk -F'|' '$3 == "open" { print $1 }' "$ALERTS" 2>/dev/null; }
set_mode() { [ ! -s "$GROUP" ] || sed -i "s/|[a-z]*$/|$1/" "$GROUP"; }

number_of() {
  awk -F'|' -v m="$1" '
    f == 1 && $1 == m {
      n = $4
    }
    f == 2 && $2 == m {
      n = $4
    }
    END {
      print n
    }
  ' f=1 "$ALERTS" f=2 "$KNOCK" 2>/dev/null
}

# The message for one waiting device.
qr_alert() {
  S=$(flat "$1")
  echo '<b>Someone wants to get online</b>'
  echo "Number on their screen: <b>$(number_of "$1")</b>"
  echo "Device: $(call_it "$1")"
  T=$(awk -F'|' -v m="$1" '$1 == m { print $2 }' "$D/notnow")
  case "$T" in
    '' | 0) ;;
    1) echo 'You said Not now once before' ;;
    *) echo "You said Not now $T times before" ;;
  esac
  row "Let in|w:$S|Not now|z:$S"
  row "Block|b:$S"
}

# The message for many waiting devices.
qr_list() {
  set -- $1
  [ $# -gt 1 ] || {
    qr_alert "$1"
    return
  }
  X=$(($(tail -n 1 "$ALERTS.sets" 2>/dev/null | cut -d'|' -f1) + 1))
  [ $X -gt 1 ] || X=$NOW # Remember which devices the "all" buttons are for.
  echo "$X|$(echo "$*" | tr ' ' ',')" >>"$ALERTS.sets"
  echo "<b>$# devices want to get online</b>"
  for m in "$@"; do echo "<b>$(number_of "$m")</b>: $(call_it "$m")"; done | head -n 30
  row "Let in all $#|A:$X"
  for m in "$@"; do echo "$(number_of "$m")|q:$(flat "$m")"; done | head -n 30 | tile
  row "Not now|Z:$X"
}

# Shows what happened to everyone in that message.
results() {
  awk -F'|' -v i="$1" '
    $6 == i {
      print $1 "|" $3 "|" $4
    }
  ' "$ALERTS" | head -n 30 | while IFS='|' read -r M W P; do
    N=$(call_it "$M")
    case "$W" in
      in) echo "$N is online. ($P)" ;;
      gone) echo "$N is no longer waiting. ($P)" ;;
      blocked) echo "$N is blocked. ($P)" ;;
      no) echo "$N: Not now. ($P)" ;;
      *) echo "$N is still waiting. ($P)" ;;
    esac
  done
  row 'Menu|m'
}

# Who else is waiting, and the menu button.
more() {
  K=$(open_ones | grep -c .)
  [ "$K" = 0 ] && row 'Menu|m' || row "Waiting ($K)|W|Menu|m"
  [ -z "$TAPPED" ] || [ "$TAPPED" != "$(cut -d'|' -f1 "$GROUP" 2>/dev/null)" ] || set_mode closed
}

# The first time it stays quiet for an hour, the second time until midnight.
not_now() {
  L=$(grep "^$1|" "$D/notnow")
  IFS='|' read -r _ T AT Q <<NOT
$L
NOT
  if [ "${Q:-0}" -le "$NOW" ]; then
    Q=$((NOW + 3600))
    [ "${AT:-0}" -lt $((MIDNIGHT - 86400)) ] || Q=$MIDNIGHT
    sed -i "/^$1|/d" "$D/notnow"
    echo "$1|$((${T:-0} + 1))|$NOW|$Q" >>"$D/notnow"
  fi
  [ "$Q" = "$MIDNIGHT" ] && QUIET='until midnight' || QUIET='for 1 hour'
}

# Finds which devices in a saved group are still waiting.
still() {
  SET=$(awk -F'|' -v x="$1" '$1 == x { print $2 }' "$ALERTS.sets" 2>/dev/null | tr ',' ' ')
  L=""
  for m in $SET; do
    grep -qx "$m" "$D/blocked" || L="$L$(awk -F'|' -v m="$m" -v now="$NOW" '
      $2 == m && now - $3 < 300 {
        print " " m
      }
    ' "$KNOCK" 2>/dev/null)"
  done
  L=${L# }
  [ -n "$L" ] || {
    echo 'They are not waiting anymore. Ask them to tap the QR again.'
    back m
    return 1
  }
}

numbers() {
  for m in $1; do number_of "$m"; done | tr '\n' ',' | sed 's/,$//; s/,/, /g'
}

# Let in everyone who is waiting, under one name.
let_all() {
  VISIT=$1
  K=0
  HOLD=1
  for m in $L; do
    LET=$(awk -F'|' -v m="$m" '$2 == m { print $1 }' "$KNOCK")
    TO=${VISIT:-new}
    PHONE=""
    [ -z "$VISIT" ] || NAME=""
    OPEN=""
    ACTION=letin
    act
    [ -z "$ERROR" ] || {
      echo "$ERROR"
      more
      return
    }
    VISIT=$HOW
    K=$((K + 1))
  done
  HOLD=""
  tell group "$m"
  echo "<b>$(visit "$VISIT" 4)</b>: $(some $K device) online, $(until_when "$(visit "$VISIT" 3)")"
  echo "Their code: <code>$(visit "$VISIT" 2)</code>"
  set -- $SET
  [ $# = $K ] || echo "$(some $(($# - K)) device) stopped waiting."
  row "Message to send|s:$VISIT"
  more
}
