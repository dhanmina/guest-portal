j() { jsonfilter -s "$1" -e "$2" 2>/dev/null; }

# Makes text safe to put in a web address.
enc() {
  printf '%s' "$1" | hexdump -v -e '1/1 "%02x "' | tr ' ' '\n' | awk '
    BEGIN {
      for (i = 48; i < 123; i++) {
        if (i < 58 || (i > 64 && i < 91) || i > 96) {
          c[sprintf("%02x", i)] = sprintf("%c", i)
        }
      }
    }
    $1 != "" {
      printf "%s", ($1 in c) ? c[$1] : "%" $1
    }
  '
}

# Sends one request to Telegram.
api() {
  uclient-fetch -q -T 70 -O - "$API/bot$TOKEN/$1?$2" 2>/dev/null
}

# Turns the #KB lines into Telegram buttons.
keys() {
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

# Sends a message, or changes one.
send() {
  K=$(keys "$3")
  api "$1" "chat_id=$2$4&parse_mode=HTML&text=$(enc "$(printf '%s\n' "$3" | grep -v '^#KB \|^#NEW')")${K:+&reply_markup=$(enc "{\"inline_keyboard\":[$K]}")}"
}

say() { send sendMessage "$1" "$2" >/dev/null; }

# The list Telegram shows when I type a slash.
menu() {
  api setMyCommands "commands=$(enc '[{"command":"menu","description":"Everything, with buttons"},{"command":"code","description":"The daily code"}]')" >/dev/null
}
