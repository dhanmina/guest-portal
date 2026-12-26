WAIT=${WAIT:-0}
WIFI=$WIFI_NAME
# Keep "Guest WiFi" on one line.
case "$WIFI" in *" "*) WIFI="${WIFI%% *}&#160;${WIFI#* }" ;; esac
# Say it in different ways, but always mean the same. Never mention how many tries were used or how long someone can stay.
LUCK=$(($(date +%s) + $$))

one_of() {
  shift $((LUCK % $#))
  echo "$1"
}

END="You can close this page."
case "$STATE" in
  taken)
    STATE=wrong
    MORE=" taken"
    T="This code is in use on another device. Here's a QR instead."
    ;;
  expired)
    STATE=wrong
    MORE=" expired"
    T="This code has expired. Here's a QR instead."
    ;; # The page opens the QR by itself.
  short) T="The code has 6 numbers." ;;
  wrong) case "$TRIES" in
    3) T=$(one_of "Still not it. Check each number." "Not that one. Check each number." "Not yet. Check each number again.") ;;
    2) T=$(one_of "Not that one either. You can tap the QR instead." "Still no luck. Tap the QR and show it to $HOST_NAME.") ;;
    1) T=$(one_of "One try left. Not sure? Tap the QR." "Last try for now. Not sure? Tap the QR.") ;;
    *) T=$(one_of "That code didn't work. Check it and try again." "Hmm, that's not it. Check the code and try again." "Not quite. Check the numbers and try again.") ;;
  esac ;;
  blocked)
    TITLE="Break time"
    LEFT="$((WAIT / 60)) min $((WAIT % 60)) sec" # The page counts down from this.
    [ "$WAIT" -ge "$LOCKOUT" ] && LEFT="$((LOCKOUT / 60)) min"
    T="Try again in $LEFT, or tap the QR."
    ;;
  banned)
    TITLE="Unauthorized"
    T="This device can't connect to $WIFI."
    STATE=blocked
    MORE=" denied"
    TRIES=""
    WAIT=0
    ;;
  connected)
    TITLE="Connected"
    if [ "$HERE" = yes ]; then
      T=$(one_of "You're online. $END" "You're already online. $END" "All good, you're online. $END")
    elif [ "$KNOWN" = yes ]; then
      T=$(one_of "Welcome back! You're online. $END" "Good to have you back! You're online. $END" "Hello again! You're online. $END")
    else T=$(one_of "Welcome! You're online. $END" "You're in! Enjoy the internet. $END" "You're online! Have fun. $END"); fi
    case "$OWN" in "") ;;
      *" shared") T="$(one_of "You're online!" "You're in!" "All set!") Your code is ${OWN% shared}." ;;
      *) T="$(one_of "You're online!" "You're in!" "All set!") Your code is $OWN. It works on one device at a time." ;;
    esac
    ;;
  elsewhere)
    TITLE="Join $WIFI_NAME"
    T="Your code is right! Now join $WIFI."
    ;;
  *)
    case "$H" in
      0[5-9] | 1[01]) HELLO="Good morning!" ;;
      1[2-7]) HELLO="Good afternoon!" ;;
      *) HELLO="Good evening!" ;;
    esac
    HELLO=$(one_of "$HELLO" "Hello there!" "$HELLO" "${GREETING:-$HELLO}" "Nice to see you!")
    [ -n "$KNOWN" ] && HELLO=$(one_of "Welcome back!" "Hello again!" "Good to see you again!")
    T="$HELLO Enter your code, or tap the QR and show it to $HOST_NAME."
    ;;
esac
if [ -n "$TITLE" ]; then
  BLOCKS="<h2>$TITLE</h2>"
  BUTTON=""
fi
# The terminal and the angry robot.
[ "$MORE" = " denied" ] && BLOCKS="$BLOCKS<div class=\"term\" aria-hidden=\"true\"></div><i class=\"wild\"></i>"
# The QR button. Blocked devices do not get one.
QR='<button type="button" id="qr" class="qr" aria-label="Use a QR"><svg viewBox="0 0 9 9" aria-hidden="true"><path d="M0 0h4v4h-4zM1 1v2h2v-2zM5 0h4v4h-4zM6 1v2h2v-2zM0 5h4v4h-4zM1 6v2h2v-2zM5 5h2v2h-2zM7 7h2v2h-2zM8 5h1v1h-1zM5 8h1v1h-1z" /></svg></button>'
case "$STATE" in connected | elsewhere) QR="" ;; blocked) [ "$WAIT" = 0 ] && QR="" ;; esac
