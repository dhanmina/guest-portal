# The files where everything is saved. Each line is one device, visit or code.
#
#   guests:   mac|online until|how|joined|daily code      (how: daily, master, you, or a visit's id)
#   names:    mac|name
#   seen:     mac|first visit|last sign-in|signed out|visits|how|visit name      (kept for 90 days)
#   visits:   id|code|ends|name|1 if for one device|device using it|devices before it|devices that lost it
#   old:      old code|when it ended|name|1 if for one device      (kept for 90 days)
#   notnow:   mac|how many times|last time|no alerts until      (kept for 7 days)
#   blocked:  mac
#   fails:    mac|wrong codes|last one

umask 077

# Read the clock once, so everything below agrees on the time and the day.
IFS=' :' read -r NOW HOUR MINUTE SECOND TODAY <<CLOCK
$(date '+%s %H:%M:%S %Y%m%d')
CLOCK
MONTH=${TODAY%??}
MIDNIGHT=$((NOW - ${HOUR#0} * 3600 - ${MINUTE#0} * 60 - ${SECOND#0} + 86400))
WEEK=604800
FOREVER=2147400000 # Means the visit has no end date.

start() {
  for file in \
    "$D/names" "$D/guests" "$D/blocked" "$D/seen" "$D/visits" "$D/devices" "$D/old" "$D/notnow" \
    "$D/limits" "$FAILS"; do
    [ -e "$file" ] || : >"$file"
  done
}

one_at_a_time() {
  exec 9>"$LOCK"
  flock 9
}

# Needs the characters to pick from, and how many.
random() { LC_ALL=C tr -dc "$1" </dev/urandom 2>/dev/null | head -c "$2"; }

# Repeats the text until it is 8 MB, so guessing a password from a stolen file takes very long.
slow_hash() {
  echo "$1" | awk '
    {
      while (length($0) < 65536) {
        $0 = $0 $0
      }
      for (i = 0; i < 128; i++) {
        printf "%s", $0
      }
    }
  ' | sha256sum | cut -c 1-64
}

# The first line of a file, or nothing. It starts no other program.
first_line() {
  local line=""
  [ ! -r "$1" ] || read -r line <"$1"
  [ -z "$line" ] || echo "$line"
}

saved() { first_line "$D/$1"; }

# Finish saving first, or a power cut could lose the file.
flush() {
  case "$1" in /etc/*) sync ;; esac
}

# Changes a file with a small awk program. It needs the file, then what awk needs.
rewrite() {
  local file=$1
  shift
  awk -F'|' -v OFS='|' -v now="$NOW" "$@" "$file" >"$file.new" && {
    flush "$file"
    mv "$file.new" "$file"
  }
}

# Removes the lines of the devices in MACS.
drop_devices() {
  rewrite "$1" -v macs=",$MACS," '!index(macs, "," $1 ",")'
}

each_mac() { echo "$MACS" | tr ',' ' '; }

# Says what went wrong. Use it like this: [ check ] || fail "Reason" || return
fail() {
  ERROR=$1
  return 1
}
