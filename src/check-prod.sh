MAC=$(ip neigh show "$REMOTE_ADDR" dev "$GUEST_IF" 2>/dev/null | sed -n 's/.*lladdr \([0-9a-f:]*\).*/\1/p')
# The QR: make one, check if the guest was let in, then show the result.
case "$INPUT" in
  knock)
    L=$(/usr/bin/guestctl knock "$MAC")
    plain "${L:+$LOGIN_URL?let=${L% *}|${L#* }}"
    ;;
  leave)
    /usr/bin/guestctl leave "$MAC"
    plain ""
    ;;
  # Someone scanned a QR. Only phones on the home Wi-Fi go to the dashboard.
  let=*)
    case "$REMOTE_ADDR" in "${HOME_IP%.*}".*)
      printf 'Status: 302 Found\r\nLocation: http://%s:%s/dashboard#let=%s\r\nCache-Control: no-store\r\n\r\n' "$HOME_IP" "$DASH_PORT" "$(printf %s "${INPUT#let=}" | tr -dc a-f0-9 | cut -c 1-32)"; exit 0
      ;;
    esac
    ;;
  waiting) plain "$(/usr/bin/guestctl inside "$MAC")" ;;
  in) [ "$(/usr/bin/guestctl inside "$MAC")" = in ] && LET=yes && OWN=$(/usr/bin/guestctl mycode "$MAC") ;;
esac
if [ "$STATE" = check ]; then
  RESULT=$(/usr/bin/guestctl try "$MAC" "$CODE")
  STATE=${RESULT% *}
  if [ "$STATE" = connected ]; then
    OWN=$(/usr/bin/guestctl mycode "$MAC")
    KNOWN=$(/usr/bin/guestctl known "$MAC" 300)
  else sleep 2; fi # The page asks twice, so it counts as new for 5 minutes.
else
  RESULT=$(/usr/bin/guestctl look "$MAC")
  [ "${RESULT% *}" = enter ] || STATE=${RESULT% *}
  [ "$STATE" = here ] && {
    STATE=connected
    HERE=yes
    OWN=$(/usr/bin/guestctl mycode "$MAC")
  }
fi
TRIES=${RESULT#* }
[ "$STATE" = enter ] && KNOWN=$(/usr/bin/guestctl known "$MAC")
[ "$STATE" = blocked ] && {
  WAIT=$TRIES
  TRIES=0
}

[ -n "$RESULT" ] || {
  STATE=wrong
  TRIES=5
}

DEVBAR=""
[ "$LET" = yes ] && STATE=connected
