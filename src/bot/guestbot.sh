#!/bin/sh
# Made by build.sh. Change the files in src/bot/ instead.
# How to use: guestbot setup, off or run. The rest is used by the other scripts.
# A line with #NEW sends a new message. A line with #KB is a row of buttons.
@@SETTINGS@@
@@ENV@@
@@CTL@@
BOT=$D/bot
OWNER=$D/bot-owner
OFFSET=${GUEST_DIR:-/tmp}/guest-bot-offset
# Remembers which name the bot is waiting for me to type.
ASK=${GUEST_DIR:-/tmp}/guest-bot-ask
API=${TG_API:-https://api.telegram.org}
@@BOT telegram@@
@@BOT words@@
@@BOT alerts@@
@@BOT commands@@
@@BOT screens@@
case "$1" in
  answer)
    start
    one_at_a_time
    answer "$2"
    ;;
  tap)
    start
    one_at_a_time
    tap "$2"
    ;;
  notify)
    shift
    start
    notify "$@"
    ;;
  run)
    bot_on || exit 0
    TOKEN=$(saved bot)
    ME=$(saved bot-owner)
    [ -n "$TOKEN" ] && [ -n "$ME" ] || exit 0
    menu
    while :; do
      N=$(cat "$OFFSET" 2>/dev/null)
      R=$(api getUpdates "timeout=50&limit=1&allowed_updates=$(enc '["message","callback_query"]')&offset=${N:-0}")
      [ "$(j "$R" '@.ok')" = true ] || {
        sleep "${TG_WAIT:-20}"; continue
      }
      N=$(j "$R" '@.result[0].update_id')
      [ -n "$N" ] || continue
      # Save this first, so the same message is never handled twice.
      echo $((N + 1)) >"$OFFSET"
      Q=$(j "$R" '@.result[0].callback_query.id')
      if [ -n "$Q" ]; then # A button was tapped.
        [ "$(j "$R" '@.result[0].callback_query.from.id')" = "$ME" ] && [ "$(j "$R" '@.result[0].callback_query.message.chat.id')" = "$ME" ] || continue
        # Telegram refuses very old taps, so skip them.
        if [ "$(j "$(api answerCallbackQuery "callback_query_id=$(enc "$Q")")" '@.ok')" = true ]; then
          A=$(TAPPED=$(j "$R" '@.result[0].callback_query.message.message_id') "$0" tap "$(j "$R" '@.result[0].callback_query.data')")
        else A="That tap came too late. Nothing changed.
#KB Menu|m"; fi
        case "$A" in '#NEW'*)
          say "$ME" "$A"
          continue
          ;;
        esac
        send editMessageText "$ME" "${A:-That did not work. Try the dashboard.}" "&message_id=$(j "$R" '@.result[0].callback_query.message.message_id')" >/dev/null; continue
      fi
      # Only answer me, and only in our private chat.
      [ "$(j "$R" '@.result[0].message.from.id')" = "$ME" ] && [ "$(j "$R" '@.result[0].message.chat.id')" = "$ME" ] || continue
      T=$(j "$R" '@.result[0].message.date')
      if [ $(($(date +%s) - ${T:-0})) -gt 300 ]; then
        say "$ME" 'The router was offline when you sent that. Send it again.'
        continue
      fi
      A=$("$0" answer "$(j "$R" '@.result[0].message.text')")
      say "$ME" "${A:-That did not work. Try the dashboard.}"
    done
    ;;
  setup)
    [ "$TELEGRAM" = 1 ] || {
      echo 'Telegram is off in /etc/config/guest-portal. Set telegram to 1, then run guestctl settings.'; exit 1
    }
    command -v jsonfilter >/dev/null && command -v uclient-fetch >/dev/null || {
      echo 'jsonfilter or uclient-fetch is missing on the router.'
      exit 1
    }
    printf 'Bot token (it stays hidden): '
    read -rs TOKEN
    echo
    TOKEN=$(printf '%s' "$TOKEN" | tr -dc 'A-Za-z0-9:_-')
    R=$(api getMe "")
    U=$(j "$R" '@.result.username')
    [ -n "$U" ] || {
      echo 'Telegram did not accept that token, or the router cannot reach Telegram. Nothing changed.'
      exit 1
    }
    [ -n "$TG_API" ] || /etc/init.d/guestbot stop >/dev/null 2>&1
    P=$(LC_ALL=C tr -dc 0-9 </dev/urandom 2>/dev/null | head -c 6)
    echo "Found @$U."
    echo
    echo "Now send this to @$U in Telegram, within 5 minutes:"
    echo
    echo "    /start $P"
    echo
    N=0
    END=$((NOW + 300))
    ME=""
    while [ -z "$ME" ] && [ "$(date +%s)" -lt "$END" ]; do
      R=$(api getUpdates "timeout=20&limit=1&allowed_updates=%5B%22message%22%5D&offset=$N")
      [ "$(j "$R" '@.ok')" = true ] || {
        sleep 3
        continue
      }
      I=$(j "$R" '@.result[0].update_id')
      [ -n "$I" ] || continue
      N=$((I + 1))
      F=$(j "$R" '@.result[0].message.from.id')
      [ "$(j "$R" '@.result[0].message.text')" = "/start $P" ] && [ "$F" = "$(j "$R" '@.result[0].message.chat.id')" ] && ME=$F
    done
    [ -n "$ME" ] || {
      echo 'No message came. Nothing changed. Run it again when you are ready.'
      exit 1
    }
    echo "$TOKEN" >"$BOT"
    echo "$ME" >"$OWNER"
    echo "$N" >"$OFFSET"
    chmod 600 "$BOT" "$OWNER"
    menu
    say "$ME" "Connected to your router. Only you can use this.
$("$0" answer /menu)"
    [ -n "$TG_API" ] || {
      /etc/init.d/guestbot enable
      /etc/init.d/guestbot start
    }
    echo 'READY. Look at the bot in Telegram.'
    ;;
  off)
    /etc/init.d/guestbot stop
    /etc/init.d/guestbot disable
    rm -f "$BOT" "$OWNER" "$OFFSET" "$ASK"
    echo 'The bot is off, and its token is deleted from the router.'
    ;;
  *)
    echo 'guestbot setup | off | answer "/code"'
    exit 1
    ;;
esac
