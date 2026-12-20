# Make Homebrew commands available when launched from Shortcuts.
PATH="$PATH:/opt/homebrew/bin"

aqair_id='74-3f-8e-e9-b8-5b'
aqblu_id='2c-81-bf-21-ef-8f'

# Match a current (-c) or available (-a) device by its full name.
wait_for_audio_device() {
	attempts=0
	until SwitchAudioSource -t "$1" "$2" | grep -Fxq "$3"; do
		if [ "$attempts" -ge 100 ]; then return 1; fi
		sleep 0.1
		attempts=$((attempts + 1))
	done
}

select_audio_device() {
	device="Studio Display XDR $2"
	if ! SwitchAudioSource -t "$1" -a | grep -Fxq "$device"; then
		device="MacBook Pro $2"
	fi
	if [ "$(SwitchAudioSource -t "$1" -c)" != "$device" ]; then
		SwitchAudioSource -t "$1" -s "$device"
	fi
}

restore_microphone() {
	# Bluetooth can take the mic back several times during one connection.
	attempts=0
	while [ "$attempts" -lt 100 ]; do
		if [ "$(SwitchAudioSource -t input -c)" = "$1" ]; then
			select_audio_device input Microphone
		fi
		sleep 0.1
		attempts=$((attempts + 1))
	done
}
