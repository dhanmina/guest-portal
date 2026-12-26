# What the buttons show. Each letter is one screen.
row() { echo "#KB $1"; }

# Puts two buttons on each row.
tile() {
  awk -F'|' '
    {
      printf "%s%s|%s", (NR % 2 ? (NR > 1 ? "\n" : "") "#KB " : "|"), $1, $2
    }
    END {
      if (NR) {
        print ""
      }
    }
  '
}

# Buttons for how long someone can stay.
time_choices() {
  echo "1 hour|$1:1h$2
Until tonight|$1:0$2
1 day|$1:1$2
3 days|$1:3$2
5 days|$1:5$2
7 days|$1:7$2" | tile
}

# The Back and Menu buttons.
back() {
  [ "$1" = m ] && row 'Menu|m' || row "Back|$1|Menu|m"
}

# Finds the device that is showing a QR.
find_let() {
  MAC=$(real_mac "$1")
  LET=""
  F=$(awk -F'|' -v m="${MAC:-x}" -v now="$NOW" '
    $2 == m && now - $3 < 300 {
      print $4 "|" $1
    }
  ' "$KNOCK" 2>/dev/null)
  P=${F%%|*}
  LET=${F#*|}
  [ -n "$LET" ] || {
    echo 'That device is not waiting anymore. Ask them to tap the QR again.'
    back m
    return 1
  }
}

# Finds a visit by its id.
which_visit() {
  ID=$1
  E=$(visit "$ID" 3)
  N=$(visit "$ID" 4)
  [ "${E:-0}" -gt "$NOW" ] || {
    echo 'That visit has ended.'
    back v
    return 1
  }
}

# Finds a device that is signed in.
which_device() {
  F=$(people | awk -F'|' -v m="$(real_mac "$1")" 'm != "" && $4 == m { print; exit }')
  [ -n "$F" ] || {
    echo 'That device is not signed in anymore.'
    back g
    return 1
  }
  IFS='|' read -r O E N MACS W <<ONE
$F
ONE
}

ask_name() { echo "$1|$NOW" >"$ASK"; }

# Asks how long this person can stay.
how_long() {
  S=$(flat "$MAC")
  F=$(family "$1" 1)
  if [ -n "$F" ]; then
    echo "<b>${F#*|}</b> is visiting, $(until_when "$(visit "${F%%|*}" 3)"). Add device $P?"
    row "Add it|a:$S:${F%%|*}"
    row "Another name|n:$S"
    back "w:$S"
    return
  fi
  echo "How long can <b>$1</b> stay?"
  time_choices "l:$S" ":$1"
  row "Another name|n:$S"
  back "w:$S"
}

main() {
  W=$(waiting)
  K=$(echo "$W" | grep -c .)
  G=$(people | grep -c .)
  V=$(awk -F'|' -v now="$NOW" '$3 > now { n++ } END { print n + 0 }' "$D/visits")
  X=$(grep -c . "$D/blocked")
  echo "<b>$WIFI_NAME</b>"
  echo "Daily code: <code>$(saved code)</code>"
  echo "$G signed in$([ "$K" = 0 ] || echo ", $K waiting")"
  muted && echo "QR alerts are off until $(date -d "@$(cat "$MUTE")" +'%I:%M %p' | sed 's/^0//')"
  if [ "$K" -gt 3 ]; then row "Waiting ($K)|W"; else echo "$W" | while IFS='|' read -r P LET; do
    [ -n "$P" ] || continue
    M=$(knocked)
    WHO=$(cut_name "$(who_is "$M")")
    row "Let in $P${WHO:+, $WHO}|w:$(flat "$M")"
  done; fi
  row "Signed in ($G)|g|Visits ($V)|v"
  row 'New visit|k|Message to send|s:daily'
  muted && U='Turn on QR alerts|h:0' || U='Mute 1 hour|h:1'
  [ "$X" = 0 ] && row "$U|Refresh|m" || {
    row "Blocked ($X)|p|$U"
    row 'Refresh|m'
  }
  X=$(awk -F'|' -v now="$NOW" -v wait="$WAIT" -v max="$MAX" '$2 >= max && now - $3 < wait' "$FAILS")
  { [ -n "$X" ] || paused; } && row 'Give tries back|x'
  return 0
}

visits_menu() {
  L=$(awk -F'|' -v now="$NOW" '$3 > now' "$D/visits")
  [ -n "$L" ] && echo '<b>Visits</b>' || echo 'No visits right now.'
  [ -z "$L" ] || echo "$L" | head -n 20 | awk -F'|' '{ print $4 "|v:" $1 }' | tile
  [ "$(echo "$L" | grep -c .)" -le 20 ] || echo 'The rest are in the dashboard.'
  row 'New visit|k'
  back m
}

online_menu() {
  L=$(people)
  [ -n "$L" ] || {
    echo 'Nobody is signed in.'
    back m
    return
  }
  guests
  echo "$L" | head -n 20 | while IFS='|' read -r _ _ N M _; do echo "$N|g:$(flat "$M")"; done | tile
  back m
}

blocked_menu() {
  [ -s "$D/blocked" ] || {
    echo 'Nobody is blocked.'
    back m
    return
  }
  echo '<b>Blocked</b>'
  echo 'Tap one to unblock it.'
  head -n 30 "$D/blocked" | while read -r M; do echo "$(name_of "$M")|u:$(flat "$M")"; done | tile
  back m
}

to_send() {
  echo "Wi-Fi: $WIFI_NAME"
  echo "Code: <code>$1</code>"
}

# Undo works for one minute. It only puts back what was removed.
UNDO=${GUEST_DIR:-/tmp}/guest-undo

# Save what is about to change.
undo_keep() {
  {
    echo "t|$NOW"
    echo "c|$(saved code)"
    awk -F'|' -v M=",$MACS," -v i="$ID" '
      i != "" ? $3 == i : index(M, "," $1 ",") {
        print "g|" $0
      }
    ' "$D/guests"
    [ -z "$ID" ] || awk -F'|' -v i="$ID" '$1 == i { print "v|" $0 }' "$D/visits"
    [ -n "$ID" ] || echo "b|$MACS"
  } >"$UNDO"
}

undo() {
  [ -s "$UNDO" ] && [ "$(sed -n 's/^t|//p' "$UNDO")" = "$1" ] && [ $((NOW - $1)) -le 60 ] || {
    echo 'It is too late to undo that.'
    row 'Menu|m'
    return
  }
  V=$(sed -n 's/^v|//p' "$UNDO")
  B=$(sed -n 's/^b|//p' "$UNDO")
  C=$(sed -n 's/^c|//p' "$UNDO")
  if [ -n "$V" ]; then
    C2=$(echo "$V" | cut -d'|' -f2)
    sed -i "/^$C2|/d" "$D/old"
    echo "$V" >>"$D/visits"
  fi
  if [ -n "$B" ] && grep -qx "$B" "$D/blocked"; then
    sed -i "/^$B$/d" "$D/blocked"
    if [ "$C" != "$(saved code)" ]; then
      sed -i "/^$C|/d" "$D/old"
      echo "$(saved code)|$NOW||" >>"$D/old"
      echo "$C" >"$D/code"
    fi
  fi
  sed -n 's/^g|//p' "$UNDO" | while IFS= read -r g; do
    m=${g%%|*}
    grep -q "^$m|" "$D/guests" || {
      echo "$g" >>"$D/guests"
      MACS=$m
      edit "$D/seen" 'index(M, "," $1 ",") { $4 = 0 } { print }'
    }
  done
  rm -f "$UNDO"
  apply
  echo 'Undone. Everything is back.'
  echo 'A device can take a minute to reconnect.'
  row 'Menu|m'
}

# Runs when a button is tapped.
tap() {
  rm -f "$ASK"
  # I am using this message now, so alerts must not change it.
  [ -z "$TAPPED" ] || [ "$TAPPED" != "$(cut -d'|' -f1 "$GROUP" 2>/dev/null)" ] || set_mode mine
  IFS=: read -r C A B Z <<TAP
$(printf '%s' "$1" | head -n 1 | tr -dc "A-Za-z0-9 '._:-" | cut -c 1-64)
TAP
  case "$C" in
    g)
      [ -n "$A" ] || {
        online_menu
        return
      }
      which_device "$A" || return
      [ "$O" = 1 ] && O=Connected || O=Disconnected
      echo "<b>$N</b>"
      echo "$O, $(until_when "$E")"
      echo "Signed in with: $W"
      [ ! -e "$USE" ] || awk -F'|' -v m="$MACS" -v day="$(date +%Y%m%d)" '
        $1 == m {
          b = ($2 == day) ? $3 : 0
          if (b >= 1e9) {
            printf "Data today: %.1f GB\n", b / 1e9
          } else {
            printf "Data today: %.0f MB\n", b / 1e6
          }
        }
      ' "$USE"
      row "Rename|r:$A|Move to a visit|j:$A"
      row "Sign out|o:$A|Block|b:$A"
      back g
      ;;
    o)
      which_device "$A" || return
      if [ "$B" = y ]; then
        ID=""
        undo_keep
        ACTION=signout
        act
        echo "$N is signed out."
        row "Undo|U:$NOW"
        back g
      else
        echo "Sign out <b>$N</b>? It needs a code to get back online."
        row "Yes, sign out|o:$A:y|No|g:$A"
        row 'Menu|m'
      fi
      ;;
    b)
      MACS=$(real_mac "$A") && ! grep -qx "$MACS" "$D/blocked" || {
        echo 'That device is blocked already.'
        back p
        return
      }
      N=$(name_of "$MACS")
      if [ "$B" = y ]; then
        ID=""
        undo_keep
        ACTION=block
        act
        echo "$N is blocked.$NOTE"
        row "Undo|U:$NOW|Blocked list|p"
        more
        return
      fi
      echo "Block <b>$N</b>? It cannot use $WIFI_NAME until you unblock it."
      NO=m
      grep -q "|$MACS|" "$KNOCK" 2>/dev/null && NO=q:$A
      grep -q "^$MACS|" "$D/guests" && NO=g:$A
      row "Yes, block|b:$A:y|No|$NO"
      [ $NO = m ] || row 'Menu|m'
      ;;
    u)
      MACS=$(real_mac "$A") || {
        blocked_menu
        return
      }
      ACTION=unblock
      act
      echo "$(name_of "$MACS") can use $WIFI_NAME again. It still needs a code."
      back p
      ;;
    p) blocked_menu ;;
    r)
      case "$A" in v*)
        which_visit "$A" || return
        ask_name "visit|$A"
        X=v:$A
        ;;
      *)
        which_device "$A" || return
        ask_name "device|$A"
        X=g:$A
        ;;
      esac
      echo "Type a new name for <b>$N</b> and send it."
      back "$X"
      ;;
    j)
      which_device "$A" || return
      NOW_IN=$(awk -F'|' -v m="$MACS" '$1 == m { print $3 }' "$D/guests")
      if [ -n "$B" ]; then
        WHO=$N
        which_visit "$B" || return
        TO=$ID
        NAME=""
        ACTION=move
        act
        [ -n "$ERROR" ] && echo "$ERROR" || echo "$WHO moved to $N, $(until_when "$E")."
        back "g:$A"
        return
      fi
      L=$(awk -F'|' -v now="$NOW" -v a="$A" -v i="$NOW_IN" '
        $3 > now && $1 != i {
          print $4 "|j:" a ":" $1
        }
      ' "$D/visits" | head -n 20)
      [ -n "$L" ] && {
        echo "Move <b>$N</b> to which visit?"
        echo 'It stays online, for as long as that visit.'
        echo "$L" | tile
      } || echo 'There is no other visit to move it to.'
      back "g:$A"
      ;;
    v)
      [ -n "$A" ] || {
        visits_menu
        return
      }
      which_visit "$A" || return
      echo "<b>$N</b>"
      echo "Code: <code>$(visit "$ID" 2)</code>"
      echo "$(until_when "$E" | sed 's/^u/U/; s/^n/N/')"
      one_device "$ID" && {
        echo 'Works on one device at a time'
        set -- $(visit "$ID" 7) $(visit "$ID" 8)
        [ $# -lt 2 ] || echo "Used on $# devices so far"
      }
      M=$(awk -F'|' -v i="$ID" -v now="$NOW" '$3 == i && $2 > now { print $1 }' "$D/guests")
      [ -n "$M" ] && {
        echo
        people | while IFS='|' read -r O _ N MAC _; do echo "$M" | grep -qx "$MAC" && { [ "$O" = 1 ] && echo "$N: connected" || echo "$N: disconnected"; }; done | head -n 20
      } || {
        echo
        echo 'No device yet'
      }
      row "Message to send|s:$ID"
      row "Change time|t:$ID|Rename|r:$ID"
      row "End visit|e:$ID"
      back v
      ;;
    s)
      if [ "$A" = daily ]; then X=$(saved code); else
        which_visit "$A" || return
        X=$(visit "$ID" 2)
      fi
      echo '#NEW'
      to_send "$X"
      ;;
    t)
      which_visit "$A" || return
      if [ -n "$B" ]; then
        VALUE=$B
        OPEN=""
        ACTION=visitdays
        act
        [ -n "$ERROR" ] && echo "$ERROR" || echo "<b>$N</b> can stay $(until_when "$E")."
        back "v:$ID"
      else
        echo "How long can <b>$N</b> stay, from now?"
        time_choices "t:$ID" ''
        back "v:$ID"
      fi
      ;;
    e)
      which_visit "$A" || return
      if [ "$B" = y ]; then
        MACS=""
        undo_keep
        ACTION=endvisit
        act
        echo "$N has ended."
        row "Undo|U:$NOW"
        back v
        return
      fi
      K=$(grep -c "|$ID|" "$D/guests")
      echo "End <b>$N</b>? The code stops working$([ "$K" = 0 ] || echo ", and $(some "$K" device) $([ "$K" = 1 ] && echo goes || echo go) offline")."
      row "Yes, end it|e:$ID:y|No|v:$ID"
      row 'Menu|m'
      ;;
    w)
      find_let "$A" || return
      WHO=$(cut_name "$(who_is "$MAC")")
      echo "Device <b>$P</b> is waiting. Who is it?"
      [ -z "$WHO" ] || row "$WHO|d:$A:$WHO"
      awk -F'|' -v now="$NOW" -v s="$A" -v w="$WHO" '
        $3 > now && $5 != 1 && tolower($4) != tolower(w) {
          print "Add to " $4 "|a:" s ":" $1
        }
      ' "$D/visits" | head -n 12 | tile
      row "Type a name|n:$A"
      back m
      ;;
    n)
      find_let "$A" || return
      ask_name "in|$A"
      echo "Type a name for device <b>$P</b> and send it."
      back "w:$A"
      ;;
    d) find_let "$A" && how_long "$(cut_name "$B")" ;;
    a)
      find_let "$A" && which_visit "$B" || return
      letting "$ID|$N"
      more
      ;;
    l)
      find_let "$A" || return
      VALUE=$B
      NAME=$(cut_name "$Z")
      letting "$(family "$NAME")"
      [ -n "$ERROR" ] || row "Message to send|s:$HOW"
      more
      ;;
    q)
      find_let "$A" || return
      qr_alert "$MAC"
      O=$(open_ones)
      if [ "$O" = "$MAC" ]; then
        [ "$TAPPED" != "$(cut -d'|' -f1 "$GROUP" 2>/dev/null)" ] || set_mode live
        row 'Menu|m'
      else row 'Back|W|Menu|m'; fi
      ;;
    W)
      L=$(awk -F'|' -v now="$NOW" 'now - $3 < 300 { print $2 }' "$KNOCK" 2>/dev/null)
      [ -n "$L" ] || {
        echo 'Nobody is waiting now.'
        row 'Menu|m'
        return
      }
      qr_list "$L"
      row 'Menu|m'
      [ "$TAPPED" != "$(cut -d'|' -f1 "$GROUP" 2>/dev/null)" ] || set_mode live
      ;;
    A)
      still "$A" || return
      set -- $L
      W=$#
      case "$B" in
        n)
          ask_name "all|$A"
          echo 'Type one name for all of them, like Miller, and send it.'
          back "A:$A"
          ;;
        v*)
          which_visit "$B" || return
          let_all "$ID"
          ;;
        *)
          echo "Let in <b>all $W</b>: $(numbers "$L")"
          echo 'Count them first. They share one visit and one code.'
          awk -F'|' -v now="$NOW" -v a="$A" '
            $3 > now && $5 != 1 {
              print "Add to " $4 "|A:" a ":" $1
            }
          ' "$D/visits" | head -n 12 | tile
          row "Type a name|A:$A:n"
          back W
          ;;
      esac
      ;;
    L)
      still "$A" || return
      VALUE=$B
      NAME=$(cut_name "$Z")
      let_all
      ;;
    Z)
      SET=$(awk -F'|' -v x="$A" '$1 == x { print $2 }' "$ALERTS.sets" 2>/dev/null | tr ',' ' ')
      [ -n "$SET" ] || {
        main
        return
      }
      for m in $SET; do not_now "$m"; done
      alert_over "$SET" no
      echo 'Not now. They only see "No answer yet."'
      echo 'No more alerts from them for a while.'
      more
      ;;
    U) undo "$A" ;;
    z) case "$A" in v*)
      which_visit "$A" || return
      echo "$N ends tonight."
      row 'Menu|m'
      ;;
    '')
      echo 'Ignored.'
      row 'Menu|m'
      ;;
    *)
      M=$(real_mac "$A") || {
        main
        return
      }
      not_now "$M"
      alert_over "$M" no
      echo 'Not now. They only see "No answer yet."'
      echo "No more alerts from this device $QUIET."
      row "Let in|w:$A"
      more
      ;;
    esac ;;
    y)
      MACS=$(real_mac "$A") || {
        main
        return
      }
      ACTION=tries
      act
      echo "$(name_of "$MACS") has $MAX tries again."
      row 'Menu|m'
      ;;
    h)
      [ "$A" = 1 ] && echo $((NOW + 3600)) >"$MUTE" || rm -f "$MUTE"
      main
      ;;
    k) case "$A" in g | 1)
      ask_name "new|$A"
      [ "$A" = 1 ] && echo 'Who is it for? Type the name and send it.' || echo 'Type a name for the group and send it.'
      back k
      ;;
    *)
      echo '<b>New visit</b>'
      echo 'A group shares one code. For one person, the code works on one device at a time.'
      row 'A group|k:g|One device|k:1'
      back m
      ;;
    esac ;;
    c)
      VALUE=${B:-0}
      NAME=$(cut_name "$Z")
      [ "$A" = 1 ] && ONE=1 || ONE=""
      I=""
      [ -n "$NAME" ] && new_visit
      [ -z "$I" ] || row "Message to send|s:v$I"
      row 'Menu|m'
      ;;
    x)
      forget_tries
      echo "Everyone has $MAX tries again."
      back m
      ;;
    *) main ;;
  esac
}

# Runs when I type a name that the bot asked for.
typed() {
  # Answer in a new message, so alerts can use the old one again.
  grep -q '|mine$' "$GROUP" 2>/dev/null && set_mode closed
  X=""
  A=""
  AT=""
  [ ! -e "$ASK" ] || IFS='|' read -r X A AT <"$ASK"
  rm -f "$ASK"
  N=$(cut_name "$1")
  [ -n "$AT" ] && [ $((NOW - AT)) -lt 600 ] || {
    main
    return
  }
  [ -n "$N" ] || {
    ask_name "$X|$A"
    echo 'Use letters and numbers for the name. Type it again.'
    back m
    return
  }
  case "$X" in
    in) find_let "$A" && how_long "$N" ;;
    all)
      still "$A" || return
      F=$(family "$N" 1)
      if [ -n "$F" ]; then
        echo "<b>${F#*|}</b> is visiting, $(until_when "$(visit "${F%%|*}" 3)"). Add these devices: $(numbers "$L")?"
        row "Add them|A:$A:${F%%|*}"
      else
        echo "How long can <b>$N</b> stay?"
        time_choices "L:$A" ":$N"
      fi
      row "Another name|A:$A:n"
      back "A:$A"
      ;;
    device)
      NAME=$N
      which_device "$A" || return
      ACTION=name
      VALUE=$NAME
      act
      echo "$N is now <b>$NAME</b>."
      back "g:$A"
      ;;
    visit)
      NAME=$N
      which_visit "$A" || return
      ACTION=visitname
      act
      [ -z "$ERROR" ] || {
        ask_name "$X|$A"
        echo "$NAME already has a visit. Type another name."
        back "v:$A"
        return
      }
      echo "$N is now <b>$NAME</b>. The code is the same."
      back "v:$A"
      ;;
    *)
      NAME=$N
      name_used && {
        ask_name "$X|$A"
        echo "$N already has a visit. Type another name."
        back k
        return
      }
      echo "How long can <b>$N</b> stay?"
      time_choices "c:$A" ":$N"
      back k
      ;;
  esac
}
