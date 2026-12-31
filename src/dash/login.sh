# The dashboard's password. After signing in, the browser keeps a secret for 30 days.
MONTH_LONG=2592000

# Answers the page and stops. It can also give the browser a secret to keep, and for how long.
reply() {
  json_header
  [ -z "$2" ] ||
    printf 'Set-Cookie: guestdash=%s; Path=/; HttpOnly; SameSite=Strict; Max-Age=%s\r\n' "$2" "$3"
  printf '\r\n%s\n' "$1"
  exit 0
}

# Puts the secret of this browser in SECRET. Runs every 2 seconds, so it starts no other program.
read_cookie() {
  SECRET="; $HTTP_COOKIE"
  case "$SECRET" in *'; guestdash='*) SECRET=${SECRET#*; guestdash=} ;; *) SECRET="" ;; esac
  SECRET=${SECRET%%;*}
  case "$SECRET" in *[!a-f0-9]*) SECRET="" ;; esac
}

# Goes on only when this browser is signed in.
check_login() {
  local since=0
  [ -s "$PASS" ] || reply '{"need":"setup"}'
  [ "$ACTION" != login ] || sign_in
  read_cookie
  [ "${#SECRET}" = 64 ] && [ -e "$SESS/$SECRET" ] || reply '{"need":"login"}'
  read -r since <"$SESS/$SECRET"
  [ $((NOW - ${since:-0})) -lt $MONTH_LONG ] || {
    rm -f "${SESS:?}/${SECRET:?}"
    reply '{"need":"login"}'
  }
  [ "$ACTION" != logout ] || {
    rm -f "${SESS:?}/${SECRET:?}"
    reply '{"need":"login"}' none 0
  }
}

sign_in() {
  local from salt expected kind given secret
  WRONG="$SESS-wrong" # Each line is: address|wrong passwords|last one
  [ -e "$WRONG" ] || : >"$WRONG"
  from=$(printf %s "$REMOTE_ADDR" | tr -dc '0-9a-f.:')
  [ "$(wrong_passwords "$from")" -lt 10 ] ||
    reply '{"need":"login","error":"Too many wrong passwords. Try again in 15 minutes."}'
  IFS='|' read -r salt expected kind <"$PASS"
  PASSWORD=$(only a-f0-9 "$PASSWORD")
  if [ "$kind" = slow ]; then
    given=$(slow_hash "$salt$PASSWORD")
  else
    given=$(printf '%s' "$salt$PASSWORD" | sha256sum | cut -c 1-64)
  fi
  [ "$given" = "$expected" ] || {
    count_password "$from" wrong
    sleep 2
    reply '{"need":"login","error":"Wrong password."}'
  }
  count_password "$from"
  [ "$kind" = slow ] || save_slowly
  secret=$(random a-f0-9 64)
  mkdir -p "$SESS"
  echo "$NOW" >"$SESS/$secret"
  reply '{"need":"reload"}' "$secret" $MONTH_LONG
}

# Older versions saved the password in a way that is easier to guess, so save it again.
save_slowly() {
  salt=$(random a-f0-9 32)
  echo "$salt|$(slow_hash "$salt$PASSWORD")|slow" >"$PASS.new" && {
    flush "$PASS"
    mv "$PASS.new" "$PASS"
  }
}

# From this address, in the last 15 minutes.
wrong_passwords() {
  awk -F'|' -v from="$1" -v now="$NOW" '
    $1 == from && now - $3 < 900 {
      count = $2
    }
    END {
      print count + 0
    }
  ' "$WRONG"
}

# Adds one wrong password, or forgets them all when it was right.
count_password() {
  (
    flock 9
    rewrite "$WRONG" -v from="$1" -v wrong="$2" '
      $1 == from {
        if (now - $3 < 900) {
          count = $2
        }
        next
      }
      now - $3 < 900 {
        print
      }
      END {
        if (wrong) {
          print from, count + 1, now
        }
      }
    '
  ) 9>"$WRONG-lock"
}
