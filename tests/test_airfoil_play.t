use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $source = "$FindBin::Bin/../airfoil";

sub devices {
    my $dir = tempdir( 'airfoil-play-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    local $ENV{PATH} = "$dir:/usr/bin:/bin";
    my @commands = qw(airfoil-play.sh aqblu-up.sh aqblu-down.sh aqair-up.sh);
    for my $name (@commands) {
        symlink "$source/$name", "$dir/$name" or die $!;
    }
    write_file( "$dir/SwitchAudioSource", <<'SH' );
#!/bin/sh
case "$*" in
'-t output -a') echo "$OUTPUT" ;;
'-t input -a') echo "$INPUT" ;;
'-t output -c') read -r speakers <"$SPEAKERS"; echo "$speakers" ;;
'-t output -s '*) echo "$4" >"$SPEAKERS"; echo "$*" ;;
'-t input -c') read -r mic <"$MIC"; echo "$mic" ;;
'-t input -s '*) echo "$4" >"$MIC"; echo "$*" ;;
*) echo "$*" ;;
esac
SH
    local $ENV{BLUEUTIL_LOG} = "$dir/blueutil.log";
    write_file( "$dir/blueutil", <<'SH' );
#!/bin/sh
echo "$*" >>"$BLUEUTIL_LOG"
case "$*" in
'--is-connected '*) echo "$CONNECTED" ;;
'--connect '*) echo "connect $2" ;;
'--disconnect '*) ;;
*) exit 1 ;;
esac
SH
    local $ENV{MIC}         = "$dir/mic";
    local $ENV{SPEAKERS}    = "$dir/speakers";
    local $ENV{SLEEPS}      = "$dir/sleeps";
    local $ENV{NEXT_INPUT}  = 'USB Microphone';
    local $ENV{NEXT_OUTPUT} = 'USB Speakers';
    write_file( "$dir/sleep", <<'SH' );
#!/bin/sh
[ "$1" = 0.1 ] || exit 1
read -r sleeps <"$SLEEPS"
sleeps=$((sleeps + 1))
echo "$sleeps" >"$SLEEPS"
# The first poll is immediate, so the last takeover falls outside the window.
case "$sleeps" in
1|50|99|100) echo "$NEXT_INPUT" >"$MIC" ;;
esac
case "$sleeps" in
2|51|99|100) echo "$NEXT_OUTPUT" >"$SPEAKERS" ;;
esac
SH
    local $ENV{MIX_LOG} = "$dir/mix.log";
    write_file( "$dir/osascript", <<'SH' );
#!/bin/sh
case "$1" in
-) echo playback ;;
*/lib.applescript) echo "$2" >>"$MIX_LOG" ;;
*) exit 1 ;;
esac
SH
    chmod 0755, "$dir/$_" or die $! for qw(SwitchAudioSource blueutil osascript sleep);
    my $current_input  = 'aqblu';
    my $current_output = 'aqblu';
    my $run            = sub {
        write_file( $ENV{MIC},      "$current_input\n" );
        write_file( $ENV{SPEAKERS}, "$current_output\n" );
        write_file( $ENV{SLEEPS},   "0\n" );
        write_file( $ENV{MIX_LOG},  '' );
        return run_command( [@_], { check => 1 } )->{stdout};
    };

    for my $command (@commands) {
        for my $flag (qw(-h --help)) {
            like( $run->( $command, $flag ), qr/^Usage:/, "$command $flag" );
        }
        is( run_command( [ $command, '--bad' ] )->{returncode}, 2, "$command rejects unknown options" );
    }
    is( run_command( [ 'aqblu-down.sh', 'extra' ] )->{returncode}, 2, 'aqblu-down rejects arguments' );
    ok( !-e $ENV{BLUEUTIL_LOG}, 'help and invalid arguments never invoke blueutil' );
    $run->('aqblu-down.sh');
    my ($blu) = read_file( $ENV{BLUEUTIL_LOG} ) =~ /\A--disconnect (\S+)\n\z/;
    ok( $blu, 'disconnects one Bluetooth device' );
    my ( $preferred, $fallback ) = read_file("$source/lib.sh") =~ /device="([^"]+) \$2"/g;
    local $ENV{OUTPUT}    = "$preferred Speakers";
    local $ENV{INPUT}     = "$preferred Microphone";
    local $ENV{CONNECTED} = 0;
    my @restore = qw(airfoil-play.sh --restore-devices);
    is( $run->('airfoil-play.sh'), "playback\n", 'leaves both audio devices alone by default' );
    is(
        $run->(@restore),
        "-t output -s $ENV{OUTPUT}\n-t input -s $ENV{INPUT}\nplayback\n",
        'restores both preferred devices before playback without connecting Bluetooth'
    );
    is( run_command( [ @restore, 'extra' ] )->{returncode},
        2, 'rejects extra arguments to --restore-devices' );
    is( run_command( [ 'aqblu-up.sh', '--mic-only' ] )->{returncode}, 2, 'rejects retired --mic-only' );
    is( $run->('aqblu-up.sh'),      "connect $blu\n", 'leaves both routes to the connection automation' );
    is( read_file( $ENV{MIX_LOG} ), '',               'leaves volume to the connection automation too' );
    my @blu_devices = qw(aqblu-up.sh --devices-only);
    is(
        $run->(@blu_devices),
        "-t output -s $ENV{OUTPUT}\n-t input -s $ENV{INPUT}\n",
        'restores both devices when aqblu already took over without reconnecting'
    );
    $current_output = $ENV{OUTPUT};
    $current_input  = $ENV{INPUT};
    is( $run->(@restore), "playback\n", 'does not switch devices already in use' );
    $ENV{INPUT} = "$fallback Microphone";
    is(
        $run->(@restore),
        "-t input -s $ENV{INPUT}\nplayback\n",
        'keeps the selected speakers when only the microphone needs restoring'
    );
    $ENV{OUTPUT} = "$fallback Speakers";
    is(
        $run->(@restore),
        "-t output -s $ENV{OUTPUT}\n-t input -s $ENV{INPUT}\nplayback\n",
        'uses the fallback devices when both preferred devices are unavailable'
    );
    my $missing = run_command( ['aqair-up.sh'] );
    isnt( $missing->{returncode}, 0, 'reports when AirPods never appear' );
    my ($air) = $missing->{stdout} =~ /\Aconnect (\S+)\n\z/;
    ok( $air && $air ne $blu, 'tries a different device and leaves both audio routes alone on failure' );
    $ENV{OUTPUT} .= "\naqair";
    $current_input = 'aqair';
    is(
        $run->( 'aqair-up.sh', '--mic-only' ),
        "-t input -s $ENV{INPUT}\n",
        'restores the microphone without connecting AirPods or changing output'
    );
    is(
        $run->('aqair-up.sh'),
        "connect $air\n-t output -s aqair\n",
        'connects by Bluetooth address and selects aqair as output only'
    );
    $ENV{CONNECTED} = 1;
    $current_output = 'aqair';
    $current_input  = 'USB Microphone';
    is( $run->('aqair-up.sh'), '', 'keeps connected AirPods and the selected USB microphone' );
    $current_input = $ENV{INPUT};

    my @air_mic  = qw(aqair-up.sh --mic-only);
    my $mic      = "-t input -s $ENV{INPUT}\n";
    my $speakers = "-t output -s $fallback Speakers\n";
    $ENV{NEXT_INPUT} = $ENV{NEXT_OUTPUT} = 'aqair';
    is( $run->(@air_mic),           $mic x 3,       'restores only the mic after repeated aqair takeovers' );
    is( read_file( $ENV{SLEEPS} ),  "100\n",        'aqair takeovers never restart the polling loop' );
    is( $run->(@blu_devices),       '',             'aqblu leaves both AirPods routes alone' );
    is( read_file( $ENV{MIX_LOG} ), "sync-aqblu\n", 'syncs aqblu even when neither route changes' );

    $ENV{NEXT_INPUT} = $ENV{NEXT_OUTPUT} = 'aqblu';
    is( $run->(@air_mic), '', 'aqair leaves the aqblu microphone alone' );
    is(
        $run->(@blu_devices),
        "$mic$speakers$mic$speakers$speakers$mic",
        'restores independent aqblu takeovers and both routes together on the last poll'
    );
    is( read_file( $ENV{SLEEPS} ),  "100\n",        'aqblu checks both devices in one polling window' );
    is( read_file( $ENV{MIX_LOG} ), "sync-aqblu\n", 'repeated takeovers only sync the volume once' );
}

sub playback {
    plan skip_all => 'AppleScript requires macOS' unless $^O eq 'darwin';
    my $dir = tempdir( 'airfoil-playback-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    local $ENV{TEST_LEVELS} = "$dir/levels";
    my ($script) = read_file("$source/airfoil-play.sh") =~ /^(on run argv\n.*?)^on startAirfoil\(/ms;
    my ($mix)    = read_file("$source/lib.applescript") =~ /\A(.*?)^on speakerNames\(/ms;
    die 'Cannot isolate playback logic' if !$script || !$mix || "$script$mix" =~ /tell application/i;
    $mix =~ s/^property bluPercent : .*/property bluPercent : 50/m;
    $mix =~ s/^property homPercent : .*/property homPercent : 35/m;
    $mix .= <<'APPLESCRIPT';
on checkUnlinked()
end checkUnlinked
on writeLevel(outputName, newLevel)
    if outputName ends with "-locked" then error "Volume locked"
    set levels to open for access (POSIX file (system attribute "TEST_LEVELS")) with write permission
    write (outputName & "=" & (round (newLevel * 100)) & linefeed) to levels starting at eof
    close access levels
end writeLevel
APPLESCRIPT
    $script =~ s/^ +delay .*//mg;
    $script .= <<'APPLESCRIPT';
property activeNames : {"aqhom", "aqhom-active-locked"}
on startAirfoil()
end startAirfoil
on selectSpotify()
    set levels to read (POSIX file (system attribute "TEST_LEVELS"))
    log (levels & "source")
end selectSpotify
on connectedNames()
    return activeNames
end connectedNames
on connectOutput(outputName)
    log ("connect " & outputName)
    if outputName is "aqhom-night" then error "Offline"
    if outputName is not "aqhom-silent" then set end of activeNames to outputName
end connectOutput
on resumeSpotify()
    log "play"
end resumeSpotify
APPLESCRIPT
    my $run = sub {
        my $names = join ', ', map { qq{"$_"} } @_;
        write_file( $ENV{TEST_LEVELS},      '' );
        write_file( "$dir/mix.applescript", $mix . "on speakerNames()\nreturn {$names}\nend speakerNames\n" );
        return run_command( [ 'osascript', '-', "$dir/mix.applescript" ], { input => $script } );
    };
    my $all = $run->(qw(aqhom aqhom-coffee-left aqhom-coffee-right TV aqblu));
    is(
        $all->{stderr},
        "aqhom=21\naqhom-coffee-left=21\naqhom-coffee-right=21\naqblu=30\n"
          . "source\nconnect aqhom-coffee-left\nconnect aqhom-coffee-right\nconnect aqblu\nplay\n",
        'sets the 30% mix on active and new speakers before routing Spotify'
    );
    my $locked = $run->(qw(aqblu aqhom-active-locked));
    isnt( $locked->{returncode}, 0, 'an active speaker at an unknown volume blocks playback' );
    like( $locked->{stderr}, qr/aqhom-active-locked: Volume locked/, 'identifies the active speaker' );
    unlike( $locked->{stderr}, qr/^(source|connect|play)\b/m, 'stops before routing audio' );
    my $partial = $run->(qw(aqhom-night aqhom-silent aqhom-guest aqhom-locked));
    is( $partial->{returncode}, 0, 'one connected speaker is enough' );
    like( $partial->{stderr}, qr/aqhom-locked: Volume locked/, 'reports a rejected volume reset' );
    unlike( $partial->{stderr}, qr/connect aqhom-locked/, 'skips outputs that could play too loudly' );
    like( $partial->{stderr}, qr/Missing speaker: aqblu/, 'warns about missing Bluetooth speaker' );
    like( $partial->{stderr}, qr/aqhom-night: Offline/,   'reports rejected connections' );
    like(
        $partial->{stderr},
        qr/Could not connect to aqhom-silent\nplay\n/,
        'reports a timeout before resuming'
    );

    for my $name (qw(TV aqhom-silent aqhom-night)) {
        my $none = $run->($name);
        isnt( $none->{returncode}, 0, "no playable speaker with $name" );
        unlike( $none->{stderr}, qr/^play$/m, 'keeps Spotify paused when no speaker connected' );
    }
}

run_cases( { devices => \&devices, playback => \&playback } );
