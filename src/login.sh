#!/bin/sh
# Made by build.sh. Change the files in src/ instead.
@@SETTINGS@@
LOGIN_URL="@@LOGIN_URL@@"
case "$REQUEST_URI" in
  /login* | /cgi-bin/login* | /pages/login*) ;; # The old address still works.
  *)
    printf 'Status: 302 Found\r\nLocation: %s\r\nCache-Control: no-store\r\n\r\n' "$LOGIN_URL"
    exit 0
    ;;
esac

STATE=enter
CODE=""
if [ "$REQUEST_METHOD" = POST ]; then
  case "$CONTENT_LENGTH" in "" | *[!0-9]*) N=0 ;; ? | ??) N=$CONTENT_LENGTH ;; *) N=64 ;; esac
  INPUT=$(head -c "$N")
else
  INPUT=$QUERY_STRING
fi

plain() {
  printf 'Status: 200 OK\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\n\r\n%s' "$1"
  exit 0
}

LET=""
OWN=""
MORE=""
HERE=""
case "$INPUT" in
  code=[0-9][0-9][0-9][0-9][0-9][0-9])
    CODE=${INPUT#code=}
    STATE=check
    ;;
  code=*) STATE=short ;;
esac

MD=$(date '+%H%m%d')
H=${MD%????}
MD=${MD#??}
KNOWN=""
@@CHECK@@
# A device that has to wait asks this again and again, to know when it can try.
[ "$INPUT" = peek ] && plain "$STATE"
# Pick day or night, Christmas (December 1 to January 6) or New Year.
SCENE=""
case "$H" in 05 | 17) SCENE=" dusk" ;; 18 | 19 | 2? | 0[0-4]) SCENE=" night" ;; esac
case "$MD" in 12?? | 010[1-6]) SCENE="$SCENE xmas" ;; esac
case "$MD" in 1231 | 0101) SCENE="$SCENE newyear" ;; esac

BLOCKS='<div class="blocks empty"><i class="lit"></i><label for="code">Code</label><input id="code" name="code" type="text" inputmode="numeric" maxlength="6" autocomplete="off" aria-describedby="text" /></div>'
BUTTON='<button type="submit">Connect</button>'
TITLE=""
@@MESSAGES@@

printf 'Status: 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n\r\n'
[ -n "$MORE" ] && SCENE="$SCENE mood1"
# The robot gets sadder after each wrong code.
[ "$STATE$MORE" = wrong ] && case "$TRIES" in 4) SCENE="$SCENE mood1" ;; 1) SCENE="$SCENE mood3" ;; esac
cat <<HTML
@@PAGE@@
HTML
