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

# Goes on only when this browser is signed in.
check_login() {
  local secret
  [ -s "$PASS" ] || reply '{"need":"setup"}'
  [ "$ACTION" != login ] || sign_in
  secret=$(printf '%s' "$HTTP_COOKIE" | tr ';' '\n' | sed -n 's/^ *guestdash=//p' | head -n 1 |
    tr -dc a-f0-9 | cut -c 1-64)
  [ "${#secret}" = 64 ] && [ -e "$SESS/$secret" ] || reply '{"need":"login"}'
  [ $((NOW - $(cat "$SESS/$secret"))) -lt $MONTH_LONG ] || {
    rm -f "${SESS:?}/${secret:?}"
    reply '{"need":"login"}'
  }
  [ "$ACTION" != logout ] || {
    rm -f "${SESS:?}/${secret:?}"
    reply '{"need":"login"}' none 0
  }
}

sign_in() {
  local from salt expected given secret
  WRONG="$SESS-wrong" # Each line is: address|wrong passwords|last one
  [ -e "$WRONG" ] || : >"$WRONG"
  from=$(printf %s "$REMOTE_ADDR" | tr -dc '0-9a-f.:')
  [ "$(wrong_passwords "$from")" -lt 10 ] ||
    reply '{"need":"login","error":"Too many wrong passwords. Try again in 15 minutes."}'
  IFS='|' read -r salt expected <"$PASS"
  given=$(printf '%s%s' "$salt" "$(only a-f0-9 "$PASSWORD")" | sha256sum | cut -c 1-64)
  [ "$given" = "$expected" ] || {
    count_password "$from" wrong
    sleep 2
    reply '{"need":"login","error":"Wrong password."}'
  }
  count_password "$from"
  secret=$(LC_ALL=C tr -dc a-f0-9 </dev/urandom 2>/dev/null | head -c 64)
  mkdir -p "$SESS"
  echo "$NOW" >"$SESS/$secret"
  reply '{"need":"reload"}' "$secret" $MONTH_LONG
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
