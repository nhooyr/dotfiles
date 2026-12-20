#!/bin/sh
set -eu

usage() {
	printf '%s\n' \
		'Usage: aqblu-up.sh [--devices-only | --mic-only]' \
		'Connect aqblu and restore the Studio Display XDR or MacBook Pro speakers.' \
		'  --devices-only  Restore speakers and microphone without connecting Bluetooth.' \
		'  --mic-only      Restore the preferred mic if aqblu takes over input within 10 seconds.'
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
	if wait_for_audio_device output -c aqblu; then
		select_audio_device output Speakers
	fi
elif [ "$#" -eq 1 ] && [ "$1" = '--devices-only' ]; then
	select_audio_device output Speakers
	select_audio_device input Microphone
elif [ "$#" -eq 1 ] && [ "$1" = '--mic-only' ]; then
	wait_for_audio_device input -c aqblu || exit 0
	select_audio_device input Microphone
else
	usage >&2
	exit 2
fi
