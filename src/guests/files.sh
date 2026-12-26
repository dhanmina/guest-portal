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

NOW=$(date '+%s %H:%M:%S')
clock=${NOW#* }
NOW=${NOW% *}
hours=${clock%%:*}
seconds=${clock##*:}
minutes=${clock#*:}
minutes=${minutes%:*}
MIDNIGHT=$((NOW - ${hours#0} * 3600 - ${minutes#0} * 60 - ${seconds#0} + 86400))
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

saved() { cat "$D/$1" 2>/dev/null; }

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
