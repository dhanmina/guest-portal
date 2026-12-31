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
[ "$STATE" = check ] || CODE=""
IFS='|' read -r RESULT BEFORE THEIR_CODE <<ANSWER
$(/usr/bin/guestctl page "$MAC" "$CODE")
ANSWER
if [ "$STATE" = check ]; then
  STATE=${RESULT% *}
  [ "$STATE" = connected ] || sleep 2
elif [ "${RESULT% *}" = here ]; then
  STATE=connected
  HERE=yes
elif [ "${RESULT% *}" != enter ]; then
  STATE=${RESULT% *}
fi
TRIES=${RESULT#* }
case "$STATE" in
  enter) KNOWN=$BEFORE ;;
  connected)
    OWN=$THEIR_CODE
    [ "$HERE" = yes ] || KNOWN=$BEFORE
    ;;
  blocked)
    WAIT=$TRIES
    TRIES=0
    ;;
esac

[ -n "$RESULT" ] || {
  STATE=wrong
  TRIES=5
}

DEVBAR=""
[ "$LET" = yes ] && STATE=connected
