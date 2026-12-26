# My own devices: who may join my Wi-Fi, their names and their speed limits.

name_device() {
  drop_devices "$D/devices"
  [ -z "$1" ] || echo "$MACS|$1" >>"$D/devices"
}

# Checks the device, and puts 1 in LISTED if it may already join.
check_device() {
  case "$NET" in
    main | open) ;;
    *) return 1 ;;
  esac
  case "$MACS" in
    ?[13579bdf]:??:??:??:??:?? | 00:00:00:00:00:00)
      fail "That address cannot belong to a device. Check it again." || return
      ;;
    ??:??:??:??:??:??) ;;
    *) fail "That is not a Wi-Fi address. It looks like 1a:2b:3c:4d:5e:6f." || return ;;
  esac
  LISTED=0
  net_macs "$NET" | grep -qx "$MACS" && LISTED=1
  return 0
}

change_device() {
  check_device || return
  case "$ACTION" in
    namedevice) [ $LISTED = 0 ] || name_device "$NAME" ;;
    limit) limit_device ;;
    *)
      net_locked "$NET" || fail "$(net_ssid "$NET") is not locked." || return
      case "$ACTION" in
        adddevice) add_device ;;
        dropdevice) remove_device ;;
      esac
      ;;
  esac
}

add_device() {
  [ -n "$NAME" ] || fail "Give the device a name." || return
  if [ $LISTED = 1 ]; then
    name_device "$NAME"
    NOTE="It was already on the list."
    return
  fi
  device_change "$NET" add "$MACS" || fail "The Wi-Fi is still changing. Try again in a minute." || return
  name_device "$NAME"
}

remove_device() {
  [ $LISTED = 1 ] || return
  [ "$(net_macs "$NET" | grep -c :)" -gt 1 ] ||
    fail "This is the last device. The list cannot be empty." || return
  [ "$(my_mac)" != "$MACS" ] ||
    fail "You are using this device right now, so it cannot be removed from here." || return
  device_change "$NET" drop "$MACS" || fail "The Wi-Fi is still changing. Try again in a minute." || return
  if grep -q "^$MACS|" "$D/limits"; then
    drop_devices "$D/limits"
    limits_apply 2>/dev/null
  fi
}

# The speed in Mbps is in VALUE. 0 means no limit.
limit_device() {
  case "$VALUE" in '' | *[!0-9]* | ?????*) VALUE=-1 ;; esac
  [ $LISTED = 1 ] && [ "$VALUE" -ge 0 ] && [ "$VALUE" -le 1000 ] || fail "Pick 1 to 1000 Mbps." || return
  cp "$D/limits" "$D/limits.before"
  drop_devices "$D/limits"
  [ "$VALUE" = 0 ] || echo "$MACS|$VALUE|$NET" >>"$D/limits"
  if ! { limits_apply && limits_ok; } 2>/dev/null; then
    mv "$D/limits.before" "$D/limits"
    limits_apply 2>/dev/null
    ERROR="The router did not accept that limit. Nothing changed."
  fi
  rm -f "$D/limits.before"
}
