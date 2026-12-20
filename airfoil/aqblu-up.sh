#!/bin/sh
set -eu

usage() {
	printf 'Usage: aqblu-up.sh [--devices-only]\nConnect aqblu and restore the Studio Display XDR or MacBook Pro audio devices.\n  --devices-only  Set input and output without connecting Bluetooth.\n'
}

case "$#:${1-}" in
0:)
	blueutil --connect 2c-81-bf-21-ef-8f
	i=0
	until SwitchAudioSource -c | grep -qF 'aqblu'; do
		i=$((i + 1))
		if [ "$i" -ge 100 ]; then exit 0; fi
		sleep 0.1
	done
	;;
1:--devices-only) ;;
1:-h | 1:--help)
	usage
	exit 0
	;;
*)
	usage >&2
	exit 2
	;;
esac

select_audio_device() {
	device="Studio Display XDR $2"
	if ! SwitchAudioSource -t "$1" -a | grep -Fxq "$device"; then
		device="MacBook Pro $2"
	fi
	if [ "$(SwitchAudioSource -t "$1" -c)" != "$device" ]; then
		SwitchAudioSource -t "$1" -s "$device"
	fi
}

select_audio_device output Speakers
select_audio_device input Microphone
