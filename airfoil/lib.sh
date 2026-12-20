# Make Homebrew commands available when launched from Shortcuts.
PATH="$PATH:/opt/homebrew/bin"

aqair_id='74-3f-8e-e9-b8-5b'
aqblu_id='2c-81-bf-21-ef-8f'

select_audio_device() {
	device="Studio Display XDR $2"
	if ! SwitchAudioSource -t "$1" -a | grep -Fxq "$device"; then
		device="MacBook Pro $2"
	fi
	if [ "$(SwitchAudioSource -t "$1" -c)" != "$device" ]; then
		SwitchAudioSource -t "$1" -s "$device"
	fi
}
