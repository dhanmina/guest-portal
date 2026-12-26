# The part that keeps listening to Telegram, and the setup.
FAILED_TEXT='That did not work. Try the dashboard.'

# Gets the next message or tap, and puts it in UPDATE. Waits up to 50 seconds for one.
next_update() {
  local number
  UPDATE=$(api getUpdates "timeout=50&limit=1&allowed_updates=$(encode '["message","callback_query"]')&offset=$(cat "$OFFSET" 2>/dev/null || echo 0)")
  [ "$(json "$UPDATE" '@.ok')" = true ] || {
    sleep "${TG_WAIT:-20}"
    return 1
  }
  number=$(update update_id)
  [ -n "$number" ] || return
  # Save this first, so the same message is never handled twice.
  echo $((number + 1)) >"$OFFSET"
}

update() { json "$UPDATE" "@.result[0].$1"; }

# Only answer me, and only in our private chat.
from_me() { [ "$(update "$1.from.id")" = "$ME" ] && [ "$(update "$2.chat.id")" = "$ME" ]; }

listen() {
  while :; do
    next_update || continue
    if [ -n "$(update callback_query.id)" ]; then
      ! from_me callback_query callback_query.message || handle_tap
    else
      ! from_me message message || handle_message
    fi
  done
}

handle_tap() {
  local message text
  message=$(update callback_query.message.message_id)
  # Telegram refuses very old taps, so skip them.
  if [ "$(json "$(api answerCallbackQuery "callback_query_id=$(encode "$(update callback_query.id)")")" '@.ok')" = true ]; then
    text=$(TAPPED=$message "$0" tap "$(update callback_query.data)")
  else
    text='That tap came too late. Nothing changed.
#KB Menu|m'
  fi
  case "$text" in
    '#NEW'*) say "$text" ;;
    *) change_message "$message" "${text:-$FAILED_TEXT}" ;;
  esac
}

handle_message() {
  local sent_at text
  sent_at=$(update message.date)
  if [ $(($(date +%s) - ${sent_at:-0})) -gt 300 ]; then
    say 'The router was offline when you sent that. Send it again.'
    return
  fi
  text=$("$0" answer "$(update message.text)")
  say "${text:-$FAILED_TEXT}"
}

stop_setup() {
  echo "$1"
  exit 1
}

setup() {
  local name secret
  [ "$TELEGRAM" = 1 ] ||
    stop_setup 'Telegram is off in /etc/config/guest-portal. Set telegram to 1, then run guestctl settings.'
  command -v jsonfilter >/dev/null && command -v uclient-fetch >/dev/null ||
    stop_setup 'jsonfilter or uclient-fetch is missing on the router.'
  printf 'Bot token (it stays hidden): '
  read -rs TOKEN
  echo
  TOKEN=$(printf '%s' "$TOKEN" | tr -dc 'A-Za-z0-9:_-')
  name=$(json "$(api getMe "")" '@.result.username')
  [ -n "$name" ] ||
    stop_setup 'Telegram did not accept that token, or the router cannot reach Telegram. Nothing changed.'
  [ -n "$TG_API" ] || /etc/init.d/guestbot stop >/dev/null 2>&1
  secret=$(LC_ALL=C tr -dc 0-9 </dev/urandom 2>/dev/null | head -c 6)
  echo "Found @$name."
  echo
  echo "Now send this to @$name in Telegram, within 5 minutes:"
  echo
  echo "    /start $secret"
  echo
  find_owner "$secret"
  [ -n "$ME" ] || stop_setup 'No message came. Nothing changed. Run it again when you are ready.'
  echo "$TOKEN" >"$BOT"
  echo "$ME" >"$OWNER"
  echo "$SETUP_OFFSET" >"$OFFSET"
  chmod 600 "$BOT" "$OWNER"
  set_command_list
  say "Connected to your router. Only you can use this.
$("$0" answer /menu)"
  [ -n "$TG_API" ] || {
    /etc/init.d/guestbot enable
    /etc/init.d/guestbot start
  }
  echo 'READY. Look at the bot in Telegram.'
}

# Whoever sends the secret number is the owner.
find_owner() {
  local number from end=$((NOW + 300))
  ME=""
  SETUP_OFFSET=0
  while [ -z "$ME" ] && [ "$(date +%s)" -lt "$end" ]; do
    UPDATE=$(api getUpdates "timeout=20&limit=1&allowed_updates=%5B%22message%22%5D&offset=$SETUP_OFFSET")
    [ "$(json "$UPDATE" '@.ok')" = true ] || {
      sleep 3
      continue
    }
    number=$(update update_id)
    [ -n "$number" ] || continue
    SETUP_OFFSET=$((number + 1))
    from=$(update message.from.id)
    [ "$(update message.text)" != "/start $1" ] || [ "$from" != "$(update message.chat.id)" ] || ME=$from
  done
}

turn_off() {
  /etc/init.d/guestbot stop
  /etc/init.d/guestbot disable
  rm -f "$BOT" "$OWNER" "$OFFSET" "$ASK"
  echo 'The bot is off, and its token is deleted from the router.'
}
