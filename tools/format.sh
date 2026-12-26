#!/bin/sh
# Fixes the spacing in all the code. The HTML files are done by hand.
set -e
cd "$(dirname "$0")/.."
git ls-files | grep -E '\.sh$|\.init$|guest-(allow|code)$|make-settings$' | xargs shfmt -ln posix -i 2 -ci -w
prettier --print-width 100 --write src/style.css src/dash/dash.css src/dash/page/*.js src/web/qr.js
ruff format --line-length 100 tests tools
