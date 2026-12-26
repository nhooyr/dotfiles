#!/bin/sh
set -eu

usage() {
	printf '%s\n' \
		'Usage: aqair-on-connect.sh' \
		'For about 10 seconds, restore the preferred mic when aqair connects.'
}

case "${1-}" in
-h | --help)
	usage
	exit 0
	;;
esac

# Make Homebrew commands available when launched from Shortcuts.
PATH="$PATH:/opt/homebrew/bin"

aqair_id='74-3f-8e-e9-b8-5b'

select_audio_device() {
	device="Studio Display XDR $2"
	if ! SwitchAudioSource -t "$1" -a | grep -Fxq "$device"; then
		device="MacBook Pro $2"
	fi
	if [ "$(SwitchAudioSource -t "$1" -c)" != "$device" ]; then
		SwitchAudioSource -t "$1" -s "$device"
	fi
}

# Bluetooth can take the mic back several times during one connection.
attempts=0
while [ "$attempts" -lt 100 ]; do
	if [ "$(SwitchAudioSource -t input -c)" = aqair ]; then
		select_audio_device input Microphone
	fi
	sleep 0.1
	attempts=$((attempts + 1))
done
