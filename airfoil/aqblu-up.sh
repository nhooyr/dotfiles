#!/bin/sh
set -eu

usage() {
	printf '%s\n' \
		'Usage: aqblu-up.sh [--devices-only]' \
		'Connect aqblu over Bluetooth.' \
		'  --devices-only  Skip connecting. For about 10 seconds, restore the preferred speakers' \
		'                  and mic whenever aqblu takes over either one. If Airfoil is running,' \
		'                  sync aqblu and aqhom to the quietest available speaker once.'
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
elif [ "$#" -eq 1 ] && [ "$1" = '--devices-only' ]; then
	# Airfoil may discover aqblu after macOS switches routes.
	osascript "${script%/*}/lib.applescript" sync-aqblu &
	sync_pid=$!

	# macOS can switch the two routes independently and more than once.
	attempts=0
	while [ "$attempts" -lt 100 ]; do
		if [ "$(SwitchAudioSource -t output -c)" = aqblu ]; then
			select_audio_device output Speakers
		fi
		if [ "$(SwitchAudioSource -t input -c)" = aqblu ]; then
			select_audio_device input Microphone
		fi
		sleep 0.1
		attempts=$((attempts + 1))
	done
	wait "$sync_pid"
else
	usage >&2
	exit 2
fi
