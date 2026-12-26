#!/bin/sh
# Made by build.sh. Change the files in src/bot/ instead.
# How to use: guestbot setup, off or run. The rest is used by the other scripts.
# A line with #NEW sends a new message. A line with #KB is a row of buttons.
@@SETTINGS@@
@@ENV@@
@@GUESTS@@
BOT=$D/bot
OWNER=$D/bot-owner
OFFSET=${GUEST_DIR:-/tmp}/guest-bot-offset
# Remembers which name the bot is waiting for me to type.
ASK=${GUEST_DIR:-/tmp}/guest-bot-ask
API=${TG_API:-https://api.telegram.org}
@@BOT telegram@@
@@BOT words@@
@@BOT alerts@@
@@BOT buttons@@
@@BOT devices@@
@@BOT visits@@
@@BOT letin@@
@@BOT undo@@
@@BOT commands@@
@@BOT service@@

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
    TOKEN=$(saved bot)
    ME=$(saved bot-owner)
    bot_on && [ -n "$TOKEN" ] && [ -n "$ME" ] || exit 0
    set_command_list
    listen
    ;;
  setup) setup ;;
  off) turn_off ;;
  *)
    echo 'guestbot setup | off | answer "/code"'
    exit 1
    ;;
esac
