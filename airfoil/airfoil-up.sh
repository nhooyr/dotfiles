#!/bin/sh
set -eux
cd "$(dirname "$0")"
exec osascript ./lib.applescript up
