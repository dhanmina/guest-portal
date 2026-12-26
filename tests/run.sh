#!/bin/sh
# How to use: sh tests/run.sh. It needs BusyBox 1.36 or newer, like the router.
cd "$(dirname "$0")/.." && sh build.sh && cd tests && exec python3 test_portal.py "$@"
