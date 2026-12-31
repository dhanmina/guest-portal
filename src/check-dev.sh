# Only for the preview. It has fake codes and never lets anyone online.
# The firewall keeps guests away from here. If it ever does not, this does.
case "${REMOTE_ADDR#::ffff:}" in "${GUEST_IP%.*}".*)
  printf 'Status: 403 Forbidden\r\nContent-Type: text/plain\r\n\r\n'
  exit 0
  ;;
esac
FAILS=/tmp/guest-dev-fails
[ "$QUERY_STRING" = reset ] && rm -f "$FAILS"
T=0
[ -s "$FAILS" ] && T=$(cat "$FAILS")
WAIT=$LOCKOUT
[ "$T" -ge "$MAX" ] && WAIT=$((LOCKOUT - $(date +%s) + $(date -r "$FAILS" +%s)))
[ "$WAIT" -gt 0 ] || {
  rm -f "$FAILS"
  T=0
  WAIT=$LOCKOUT
}

# This page and the dev dashboard use the same fake guests.
G=/tmp/guest-dash-dev
M=aa:00:00:00:00:31

inside() {
  awk -F'|' -v m=$M -v now="$(date +%s)" '
    $1 == m && $2 > now {
      f = 1
    }
    END {
      exit ! f
    }
  ' $G/guests 2>/dev/null
}

case "$INPUT" in
  knock)
    mkdir -p $G
    [ -e $G/guests ] && sed -i "/^$M|/d" $G/guests
    L=$(LC_ALL=C tr -dc a-f0-9 </dev/urandom 2>/dev/null | head -c 12)
    echo "$L|$M|$(date +%s)|47" >$G/knock
    plain "http://${HTTP_HOST:-$HOME_IP:$DEV_PORT}/login?let=$L|47"
    ;;
  leave)
    rm -f $G/knock
    plain ""
    ;;
  let=*)
    printf 'Status: 302 Found\r\nLocation: /dashboard#let=%s\r\nCache-Control: no-store\r\n\r\n' "$(printf %s "${INPUT#let=}" | tr -dc a-f0-9 | cut -c 1-32)"; exit 0
    ;;
  waiting)
    inside && plain in
    plain ""
    ;;
  in) inside && LET=yes && OWN=$(awk -F'|' -v m=$M '
    f == 1 {
      if ($1 == m) {
        v = $3
      }
      next
    }
    $1 == v {
      print $2 ($5 == 1 ? "" : " shared")
    }
  ' f=1 $G/guests f=2 $G/visits) ;;
esac
if [ "$STATE" = check ]; then
  if [ "$T" -ge "$MAX" ]; then
    STATE=blocked
  elif [ "$CODE" = 123456 ]; then
    STATE=connected
  elif [ "$CODE" = 111111 ]; then
    sleep 2
    STATE=taken
  elif [ "$CODE" = 222222 ]; then
    sleep 2
    STATE=expired
  else
    sleep 2
    T=$((T + 1))
    echo "$T" >"$FAILS"
    STATE=wrong
  fi
fi
[ "$T" -ge "$MAX" ] && [ "$STATE" != connected ] && STATE=blocked
TRIES=$((MAX - T))
[ "$LET" = yes ] && STATE=connected
# Remember the time and holiday that were picked.
PICK=/tmp/guest-dev-scene
TIME=now
HOLIDAY=now
SCREEN=""
[ -s "$PICK" ] && read -r TIME HOLIDAY <"$PICK"
IFS_OLD=$IFS
IFS='&'
for x in $QUERY_STRING; do
  case "$x" in
    time=now | time=day | time=sunset | time=night) TIME=${x#time=} ;;
    holiday=now | holiday=none | holiday=christmas | holiday=newyear) HOLIDAY=${x#holiday=} ;;
    state=enter | state=short | state=wrong | state=blocked | state=connected | \
      state=elsewhere | state=banned | state=taken | state=expired)
      STATE=${x#state=}
      SCREEN=$STATE
      ;;
    state=here)
      STATE=connected
      HERE=yes
      OWN=870354
      SCREEN=here
      ;;
    state=back)
      KNOWN=yes
      STATE=enter
      SCREEN=back
      ;;
    state=wrong1)
      STATE=wrong
      TRIES=4
      SCREEN=wrong1
      ;;
    state=wrong3)
      STATE=wrong
      TRIES=2
      SCREEN=wrong3
      ;;
    state=wrong4)
      STATE=wrong
      TRIES=1
      SCREEN=wrong4
      ;;
  esac
done
IFS=$IFS_OLD
[ -n "$SCREEN" ] || SCREEN=$STATE # Show the result after a code is typed.
echo "$TIME $HOLIDAY" >"$PICK"
case "$TIME" in day) H=12 ;; sunset) H=17 ;; night) H=20 ;; esac
case "$HOLIDAY" in none) MD=0715 ;; christmas) MD=1225 ;; newyear) MD=1231 ;; esac
[ "$STATE" = blocked ] && TRIES=0
[ "$STATE" = expired ] && {
  mkdir -p $G
  echo "$M|Beth|$(date +%s)" >$G/knock-old
}

# Makes one dropdown menu.
menu() {
  printf '<span class="pick"><span>%s</span><select name="%s" aria-label="%s" onchange="this.form.submit()">' "$2" "$1" "$2"
  P=$3; shift 3
  for o in "$@"; do
    S=""
    [ "${o%%:*}" = "$P" ] && S=' selected="selected"'
    printf '<option value="%s"%s>%s</option>' "${o%%:*}" "$S" "${o#*:}"
  done
  printf '</select></span>'
}

DEVBAR="<form class=\"dev\" action=\"/login\" method=\"get\">
$(menu time Time "$TIME" 'now:Real time' day:Day sunset:Sunset night:Night)
$(menu holiday Holiday "$HOLIDAY" 'now:Real date' none:None christmas:Christmas 'newyear:New Year')
$(menu state Screen "$SCREEN" 'enter:Enter code' 'back:Welcome back' 'wrong1:Wrong 1' 'wrong3:Wrong 3' 'wrong4:Wrong 4' wrong:Wrong 'taken:Used by another' expired:Expired 'blocked:Out of tries' banned:Unauthorized connected:Connected 'here:Online already' elsewhere:Elsewhere)
<p>Dev preview. Test code is 123456. 111111 is in use on another device, 222222 has expired. <a href=\"?reset\">Reset tries</a></p>
</form>"
