#!/bin/sh
set -eu

usage() {
	printf '%s\n' \
		'Usage: airfoil-play.sh [--restore-devices]' \
		'Play Spotify through the aqhom and aqblu speakers visible to Airfoil.' \
		'  --restore-devices  Select the Studio Display XDR or MacBook Pro speakers and mic before playback.'
}

case "${1-}" in
-h | --help)
	usage
	exit 0
	;;
esac

if [ "$#" -eq 1 ] && [ "$1" = '--restore-devices' ]; then
	script=$(realpath "$0")
	. "${script%/*}/audio.sh"
	select_audio_device output Speakers
	select_audio_device input Microphone
elif [ "$#" -gt 0 ]; then
	usage >&2
	exit 2
fi

exec osascript <<'APPLESCRIPT'
on run
    startPlayers()
    set targets to {}
    repeat with candidate in speakerNames()
        set outputName to contents of candidate
        if outputName is "aqblu" or outputName is "aqhom" or outputName starts with "aqhom-" then ¬
            set end of targets to outputName
    end repeat
    if targets is {} then error "No aqhom or aqblu speakers found in Airfoil."
    if "aqblu" is not in targets then log "Missing speaker: aqblu"
    if targets is {"aqblu"} then log "No aqhom speakers found in Airfoil."

    selectSpotify()
    set active to connectedNames()
    set requested to {}
    repeat with candidate in targets
        set outputName to contents of candidate
        try
            if outputName is not in active then connectOutput(outputName)
            set end of requested to outputName
        on error reason
            log (outputName & ": " & reason)
        end try
    end repeat

    -- Airfoil returns before wireless speakers finish connecting.
    repeat with attempt from 0 to 25
        set active to connectedNames()
        set pending to {}
        repeat with candidate in requested
            if contents of candidate is not in active then set end of pending to contents of candidate
        end repeat
        if pending is {} or attempt is 25 then exit repeat
        delay 0.2
    end repeat
    repeat with candidate in pending
        log ("Could not connect to " & candidate)
    end repeat
    if (count of pending) is (count of requested) then error "No Airfoil speaker connected."
    resumeSpotify()
end run

on startPlayers()
    set starting to not (application "Airfoil" is running)
    if starting then tell application "Airfoil" to launch
    if not (application "Spotify" is running) then tell application "Spotify" to launch
    if starting then delay 3 -- Allow Airfoil to discover network speakers.
end startPlayers

on speakerNames()
    tell application "Airfoil" to return name of every speaker
end speakerNames

on connectedNames()
    tell application "Airfoil" to return name of every speaker whose connected is true
end connectedNames

on connectOutput(outputName)
    tell application "Airfoil" to connect to (every speaker whose name is outputName)
end connectOutput

on selectSpotify()
    tell application "Airfoil"
        if current audio source is not missing value then
            if name of current audio source is "Spotify" then return
        end if
        set sources to get every application source whose name is "Spotify"
        if sources is {} then
            set spotifySource to make new application source with properties {application file:"/Applications/Spotify.app"}
        else
            set spotifySource to first item of sources
        end if
        set current audio source to spotifySource
    end tell
end selectSpotify

on resumeSpotify()
    tell application "Spotify"
        repeat 5 times
            if player state is playing then return
            play
            repeat 5 times
                delay 0.2
                if player state is playing then return
            end repeat
        end repeat
    end tell
    error "Spotify did not resume. Choose a track in Spotify and try again."
end resumeSpotify
APPLESCRIPT
