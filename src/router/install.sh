#!/bin/sh
# Runs on the router. deploy.sh sends it there.
set -e
N=/tmp/guest-new
APP=/usr/lib/guest-portal
DATA=/etc/guest-portal

stop() {
  echo "STOP: $1 Nothing was changed."
  exit 1
}

. $N/web.sh
# Try the new version in an empty folder first.
T=/tmp/guest-try
rm -rf $T
mkdir -p $T
echo 135790 >$T/code
date +%Y%m%d >$T/code.day
: >$T/guests
: >$T/seen
: >$T/guest-fails-list
g() { GUEST_DIR=$T GUEST_SETTINGS=$T/settings sh $N/guestctl "$@"; }
[ ! -e /etc/config/guest-portal ] || cp /etc/config/guest-portal $T/
GUEST_CONFIG=$T/guest-portal GUEST_SETTINGS=$T/settings sh $N/make-settings && grep -q '^GUEST_IP=' $T/settings || stop 'The settings could not be read.'
# The login page needs these firewall rules. Without them anyone can go online.
NET=$(sed -n "s/^GUEST_NET='\(.*\)'$/\1/p" $T/settings)
[ -n "$(uci -q get "network.${NET:-guest}.ipaddr")" ] || stop "There is no network called ${NET:-guest}. See Before you install in the README."
nft list set inet fw4 guest_ok >/dev/null 2>&1 || stop 'The firewall rules for guests are missing. See Before you install in the README.'
echo 'MAX=5; LOCKOUT=900' >>$T/settings
[ "$(g look aa:bb:cc:dd:ee:ff)" = "enter 5" ] || stop 'guestctl look failed.'
[ "$(g try aa:bb:cc:dd:ee:ff 000000)" = "wrong 4" ] || stop 'guestctl refused to count a wrong code.'
[ "$(g try aa:bb:cc:dd:ee:ff 135790)" = "connected 4" ] || stop 'guestctl refused the right code.'
[ "$(cut -d'|' -f1,5,6 $T/seen)" = "aa:bb:cc:dd:ee:ff|1|daily" ] || stop 'guestctl did not record the visit.'
: >$T/code
g tick
[ "$(g code | grep -c '^[0-9]\{6\}$')" = 1 ] || stop 'guestctl did not replace a lost code.'
echo 135790 >$T/code
E=$({
  g tick
  g try aa:bb:cc:dd:ee:ff 135790
} 2>&1 >/dev/null)
[ -z "$E" ] || stop "guestctl printed an error: $E."
[ "$(g inside aa:bb:cc:dd:ee:ff)$(g inside aa:bb:cc:dd:ee:00)" = in ] || stop 'guestctl does not know who is inside.'
[ "$(g knock aa:bb:cc:dd:ee:ff | grep -c '^[a-f0-9]\{12\} [1-9][1-9]$')" = 1 ] || stop 'guestctl could not make a QR.'
b() { GUEST_DIR=$T GUEST_SETTINGS=$T/settings sh $N/guestbot "$@"; }
b answer /code | grep -q '^<code>135790</code>$' || stop 'guestbot could not answer.'
b tap m | grep -q '^#KB New visit|k|' || stop 'The buttons of guestbot do not work.'
GUEST_SETTINGS=$T/settings REQUEST_URI=/login REQUEST_METHOD=GET sh $N/login 2>/dev/null | grep -q '<h1>' || stop 'The login page did not open.'
[ "$(printf x | sha256sum | cut -c 1-8)" = 2d711642 ] || stop 'sha256sum is missing.'
[ "$(printf aB | hexdump -v -e '1/1 "%02x"')" = 6142 ] || stop 'hexdump is missing.'

# Add the data counter, and stop if the firewall does not accept it.
W=0
IF=$(sed -n "s/^GUEST_IF='\(.*\)'$/\1/p" $T/settings)
sed -i "s/@GUEST_IF@/${IF:-br-guest}/" $N/40-guest-use.nft
if ! cmp -s $N/40-guest-use.nft /etc/nftables.d/40-guest-use.nft; then
  cp $N/40-guest-use.nft /etc/nftables.d/40-guest-use.nft
  fw4 check >/dev/null 2>&1 || {
    rm -f /etc/nftables.d/40-guest-use.nft
    stop 'The firewall refused the data counter.'
  }
  W=1
fi

# Save the old version, for sh deploy.sh rollback.
LIST=""
for f in \
  www-guest www-guest-dash usr/lib/guest-portal usr/bin/guestctl usr/bin/guestbot \
  etc/init.d/guestbot usr/bin/guest-code usr/bin/guest-allow etc/guest/restore.sh \
  etc/guest-portal/restore.sh etc/crontabs/root etc/config/uhttpd etc/config/guest-portal \
  etc/sysupgrade.conf www/index.html; do
  [ -e "/$f" ] && LIST="$LIST $f"
done
mkdir -p /root/portal-backups
# Keep the last 5 backups.
for k in all used-all guest-list; do
  ls /root/portal-backups/$k-*.tar.gz 2>/dev/null | sort -r | sed 1,4d | while read -r f; do
    rm -f "$f"
  done
done
WHEN=$(date +%Y%m%d-%H%M%S)
tar -czf "/root/portal-backups/all-$WHEN.tar.gz" -C / $LIST
[ -L /etc/guest ] || [ ! -d /etc/guest ] || OLD=1
# Rollback does not use this one.
[ -z "$OLD" ] && [ ! -d $DATA ] || tar -czf "/root/portal-backups/guest-list-$WHEN.tar.gz" -C / "$([ -n "$OLD" ] && echo etc/guest || echo etc/guest-portal)"

# Keep these files when the router is updated.
K=/etc/sysupgrade.conf
touch $K
for f in \
  $DATA/ /etc/guest $APP/ /etc/nftables.d/ /etc/init.d/guestbot /etc/rc.d/S99guestbot \
  /usr/bin/guestctl /usr/bin/guestbot /usr/bin/guest-code /usr/bin/guest-allow /www/index.html; do
  grep -qxF "$f" $K || echo "$f" >>$K
done
sed -i '/^\/www-guest/d' $K

# Older versions used /etc/guest, so keep a link with that name.
if [ -n "$OLD" ]; then
  [ ! -e $DATA ] || stop "$DATA exists already."
  (
    flock 9
    mv /etc/guest $DATA && ln -s guest-portal /etc/guest
  ) 9>/tmp/guest-lock # Wait if a guest is signing in right now.
fi
mkdir -p $DATA
chmod 700 $DATA
[ -e /etc/guest ] || ln -s guest-portal /etc/guest
SEEN=1
[ -e $DATA/seen ] || SEEN=0

put make-settings $APP/make-settings 755
$APP/make-settings
. $APP/settings
for f in guestctl guestbot; do
  put $f $APP/$f 755
  ln -sf $APP/$f /usr/bin/$f.new
  mv /usr/bin/$f.new /usr/bin/$f
done
put guestbot.init /etc/init.d/guestbot 755
put guest-code /usr/bin/guest-code 755
put guest-allow /usr/bin/guest-allow 755
[ -e $DATA/code.day ] || date +%Y%m%d >$DATA/code.day
if [ ! -e $DATA/guests ]; then
  : >$DATA/guests
  guestctl import
fi
echo '/usr/bin/guestctl apply' >$DATA/restore.sh
put login $APP/guest/pages/login 755
put qr.js $APP/guest/qr.js 644
# The dashboard has its own folder, so guests can never open it.
put dashboard $APP/admin/pages/dashboard 755
web guest "$GUEST_IP:${LOGIN_PORT:-2080} $HOME_IP:${LOGIN_PORT:-2080}" $APP/guest login
web guest_dash "0.0.0.0:${DASH_PORT:-2082}" $APP/admin dashboard
web_done
rm -rf /www-guest /www-guest-dash
[ ! -s $DATA/bot ] || /etc/init.d/guestbot restart >/dev/null 2>&1 || true
C=/etc/crontabs/root
touch $C
if ! grep -q 'guestctl tick' $C; then
  sed -i '/guest-code/d; /guest-allow/d' $C
  echo '* * * * * /usr/bin/guestctl tick' >>$C
  /etc/init.d/cron restart
fi
# The dashboard's name opens the dashboard. Other names open the router's own page.
if [ -n "$DASH_NAME" ]; then
  if [ "$(uci -q get uhttpd.main.redirect_https)" != 1 ] && grep -q 'cgi-bin/luci' /www/index.html 2>/dev/null; then
    [ -e /root/index.html.before ] || cp /www/index.html /root/index.html.before
    sed -i "s/@DASH_NAME@/$DASH_NAME/g; s/@DASH_PORT@/$DASH_PORT/g" $N/index.html
    put index.html /www/index.html 644
    echo "ADDRESS: http://$DASH_NAME"
  else echo "ADDRESS: use http://$DASH_NAME:$DASH_PORT"; fi
fi
[ $W = 0 ] || /etc/init.d/firewall reload >/dev/null 2>&1
[ $SEEN = 1 ] || guestctl remember
guestctl mend
guestctl tick
guestctl apply
rm -rf $T
echo "INSTALLED. Guests signed in: $(wc -l <$DATA/guests)"
