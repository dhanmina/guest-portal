# Talks to Telegram.

# Gets one value out of an answer.
json() { jsonfilter -s "$1" -e "$2" 2>/dev/null; }

# Makes text safe to put in a web address.
encode() {
  printf '%s' "$1" | hexdump -v -e '1/1 "%02x "' | tr ' ' '\n' | awk '
    BEGIN {
      for (i = 48; i < 123; i++) {
        if (i < 58 || (i > 64 && i < 91) || i > 96) {
          plain[sprintf("%02x", i)] = sprintf("%c", i)
        }
      }
    }
    $1 != "" {
      printf "%s", ($1 in plain) ? plain[$1] : "%" $1
    }
  '
}

# Sends one request to Telegram.
api() {
  uclient-fetch -q -T 70 -O - "$API/bot$TOKEN/$1?$2" 2>/dev/null
}

# Turns the #KB lines into Telegram buttons.
keyboard() {
  printf '%s\n' "$1" | sed -n 's/^#KB //p' | tr -d '"\\' | awk -F'|' '
    {
      printf "%s[", (NR > 1 ? "," : "")
      for (i = 1; i < NF; i += 2) {
        printf "%s{\"text\":\"%s\",\"callback_data\":\"%s\"}", (i > 1 ? "," : ""), $i, $(i + 1)
      }
      printf "]"
    }
  '
}

# Sends a message, or changes one. Needs: sendMessage or editMessageText, the chat, the text, and more fields.
send() {
  local text buttons
  text=$(printf '%s\n' "$3" | grep -v '^#KB \|^#NEW')
  buttons=$(keyboard "$3")
  [ -z "$buttons" ] || buttons="&reply_markup=$(encode "{\"inline_keyboard\":[$buttons]}")"
  api "$1" "chat_id=$2$4&parse_mode=HTML&text=$(encode "$text")$buttons"
}

say() { send sendMessage "$ME" "$1" >/dev/null; }

# The list Telegram shows when I type a slash.
set_command_list() {
  api setMyCommands "commands=$(encode '[
{"command":"menu","description":"Everything, with buttons"},
{"command":"code","description":"The daily code"}
]')" >/dev/null
}
