# The normal settings. /etc/config/guest-portal on the router can change them.
HOST_NAME="your host"
HOST_HIM=them
WIFI_NAME="Guest WiFi"
GREETING=""
GUEST_NET=guest
GUEST_IF=br-guest
GUEST_IP=192.168.50.1
HOME_NET=lan
HOME_IP=192.168.1.1
SECOND_NET=""
LOGIN_PORT=2080
DASH_PORT=2082
DEV_PORT=2081
DASH_NAME=""
MAX=5
LOCKOUT=900
TELEGRAM=1
DNS_1=94.140.14.15
DNS_2=94.140.15.16
SETTINGS=${GUEST_SETTINGS:-/usr/lib/guest-portal/settings}
[ ! -r "$SETTINGS" ] || . "$SETTINGS"
