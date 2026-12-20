#!/bin/sh
set -eu

usage() {
	printf '%s\n' \
		'Usage: aqblu-up.sh [--mic-only]' \
		'Connect aqblu and restore the Studio Display XDR or MacBook Pro speakers.' \
		'  --mic-only  For about 10 seconds, restore the preferred mic whenever aqblu takes over.'
}

case "${1-}" in
-h | --help)
	usage
	exit 0
	;;
esac

script=$(realpath "$0")
. "${script%/*}/lib.sh"

if [ "$#" -eq 0 ]; then
	blueutil --connect "$aqblu_id"
	if wait_for_audio_device output -c aqblu; then
		select_audio_device output Speakers
	fi
elif [ "$#" -eq 1 ] && [ "$1" = '--mic-only' ]; then
	restore_microphone aqblu
else
	usage >&2
	exit 2
fi
