#!/bin/sh
set -eu

usage() {
	printf '%s\n' \
		'Usage: airfoil-play.sh [--restore-devices]' \
		'Reset the aqhom and aqblu Airfoil mix to 30% before playing Spotify.' \
		'  --restore-devices  Select the Studio Display XDR or MacBook Pro speakers and mic before playback.'
}

case "${1-}" in
-h | --help)
	usage
	exit 0
	;;
esac

script=$(realpath "$0")
if [ "$#" -eq 1 ] && [ "$1" = '--restore-devices' ]; then
	. "${script%/*}/lib.sh"
	select_audio_device output Speakers
	select_audio_device input Microphone
elif [ "$#" -gt 0 ]; then
	usage >&2
	exit 2
fi

exec osascript - "${script%/*}/lib.applescript" <<'APPLESCRIPT'
on run argv
    startAirfoil()
    -- Spotify may already be playing when Airfoil switches sources or connects a speaker.
    set mixer to POSIX file (item 1 of argv)
    set {targets, warningText} to run script mixer with parameters {"playback", connectedNames()}
    if warningText is not "" then log warningText
    if targets is {} then error "No aqhom or aqblu speakers ready for playback in Airfoil."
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

on startAirfoil()
    if application "Airfoil" is running then return
    tell application "Airfoil" to launch
    delay 3 -- Allow Airfoil to discover network speakers.
end startAirfoil

on connectedNames()
    tell application "Airfoil" to return name of every speaker whose connected is true
end connectedNames

on connectOutput(outputName)
    tell application "Airfoil" to connect to (every speaker whose name is outputName)
end connectOutput

on selectSpotify()
    if not (application "Spotify" is running) then tell application "Spotify" to launch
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
