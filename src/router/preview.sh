#!/bin/sh
# Runs on the router. Sets up the preview pages.
set -e
N=/tmp/guest-preview
. $N/web.sh
sh $N/make-settings
. /usr/lib/guest-portal/settings
P=/usr/lib/guest-portal/preview
put login $P/pages/login 755
put dashboard $P/pages/dashboard 755
put qr.js $P/qr.js 644
put make-settings /usr/lib/guest-portal/make-settings 755
web guest_dev "0.0.0.0:${DEV_PORT:-2081}" $P login dashboard
web_done
rm -rf $N /www-guest-dev # The second folder is from older versions.
