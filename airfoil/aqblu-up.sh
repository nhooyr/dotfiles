#!/bin/sh
set -eu

usage() {
	printf 'Usage: aqblu-up.sh [--devices-only]\nConnect aqblu and restore the Studio Display XDR or MacBook Pro audio devices.\n  --devices-only  Set input and output without connecting Bluetooth.\n'
}

case "${1-}" in
-h | --help)
	usage
	exit 0
	;;
esac

script=$(realpath "$0")
. "${script%/*}/audio.sh"

if [ "$#" -eq 0 ]; then
	blueutil --connect 2c-81-bf-21-ef-8f
	if wait_for_audio_output -c aqblu; then
		select_audio_device output Speakers
	fi
elif [ "$#" -eq 1 ] && [ "$1" = '--devices-only' ]; then
	select_audio_device output Speakers
else
	usage >&2
	exit 2
fi

select_audio_device input Microphone
