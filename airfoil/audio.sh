# Make Homebrew commands available when launched from Shortcuts.
PATH="$PATH:/opt/homebrew/bin"

# Wait for an available (-a) or current (-c) output.
wait_for_audio_output() {
	attempts=0
	until SwitchAudioSource -t output "$1" | grep -Fxq "$2"; do
		if [ "$attempts" -ge 10 ]; then return 1; fi
		sleep 1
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
