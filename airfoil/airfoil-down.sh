#!/bin/sh
set -eu
script=$(realpath "$0")
exec "${script%/*}/.build/airfoil-hud" down ${1:+"$@"}
