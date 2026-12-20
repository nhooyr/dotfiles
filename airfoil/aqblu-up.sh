#!/bin/sh
set -eu

blueutil --connect 2c-81-bf-21-ef-8f
i=0
found=false
while [ "$i" -lt 100 ]; do
	if SwitchAudioSource -c | grep -qF 'aqblu'; then
		found=true
		break
	fi
	sleep 0.1
	i=$((i + 1))
done

if [ "$found" = true ]; then
	if SwitchAudioSource -a | grep -qF 'Studio Display XDR'; then
		SwitchAudioSource -s "Studio Display XDR Speakers"
		SwitchAudioSource -t input -s "Studio Display XDR Microphone"
	else
		SwitchAudioSource -s "MacBook Pro Speakers"
		SwitchAudioSource -t input -s "MacBook Pro Microphone"
	fi
fi
