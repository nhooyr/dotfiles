#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec osascript ./lib.applescript down
