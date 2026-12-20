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
'-t output -c') echo "$CURRENT_OUTPUT" ;;
'-t input -c')
    if [ -n "$NEXT_INPUT" ] && [ -s "$SLEEPS" ]; then
        echo "$NEXT_INPUT"
    else
        echo "$CURRENT_INPUT"
    fi
    ;;
*) echo "$*" ;;
esac
SH
    local $ENV{BLUEUTIL_LOG} = "$dir/blueutil.log";
    write_file( "$dir/blueutil", <<'SH' );
#!/bin/sh
echo "$*" >>"$BLUEUTIL_LOG"
case "$*" in
'--is-connected 74-3f-8e-e9-b8-5b') echo "$CONNECTED" ;;
'--connect '*) echo "connect $2" ;;
'--disconnect '*) ;;
*) exit 1 ;;
esac
SH
    local $ENV{SLEEPS} = "$dir/sleeps";
    write_file( "$dir/sleep",     "#!/bin/sh\necho sleep >>\"\$SLEEPS\"\n" );
    write_file( "$dir/osascript", "#!/bin/sh\necho playback\n" );
    chmod 0755, "$dir/$_" or die $! for qw(SwitchAudioSource blueutil osascript sleep);
    my $run = sub { run_command( [@_], { check => 1 } )->{stdout} };

    for my $command (@commands) {
        for my $flag (qw(-h --help)) {
            like( $run->( $command, $flag ), qr/^Usage:/, "$command $flag" );
        }
        is( run_command( [ $command, '--bad' ] )->{returncode}, 2, "$command rejects unknown options" );
    }
    is( run_command( [ 'aqblu-down.sh', 'extra' ] )->{returncode}, 2, 'aqblu-down rejects arguments' );
    ok( !-e $ENV{BLUEUTIL_LOG}, 'help and invalid arguments never invoke blueutil' );
    $run->('aqblu-down.sh');
    is( read_file( $ENV{BLUEUTIL_LOG} ), "--disconnect 2c-81-bf-21-ef-8f\n", 'disconnects only aqblu' );
    local $ENV{OUTPUT}         = 'Studio Display XDR Speakers';
    local $ENV{INPUT}          = 'Studio Display XDR Microphone';
    local $ENV{CURRENT_OUTPUT} = 'aqblu';
    local $ENV{CURRENT_INPUT}  = 'aqblu';
    local $ENV{CONNECTED}      = 0;
    my @restore = qw(airfoil-play.sh --restore-devices);
    is( $run->('airfoil-play.sh'), "playback\n", 'leaves both audio devices alone by default' );
    is(
        $run->(@restore),
        "-t output -s $ENV{OUTPUT}\n-t input -s $ENV{INPUT}\nplayback\n",
        'restores both display devices before playback without connecting Bluetooth'
    );
    is( run_command( [ @restore, 'extra' ] )->{returncode},
        2, 'rejects extra arguments to --restore-devices' );
    is( run_command( [ 'aqblu-up.sh', '--devices-only' ] )->{returncode},
        2, 'rejects retired --devices-only' );
    is(
        $run->('aqblu-up.sh'),
        "connect 2c-81-bf-21-ef-8f\n-t output -s $ENV{OUTPUT}\n",
        'connects aqblu and restores only the speakers'
    );
    is(
        $run->( 'aqblu-up.sh', '--mic-only' ),
        "-t input -s $ENV{INPUT}\n",
        'a Bluetooth automation leaves aqblu output alone'
    );
    ok( !-e $ENV{SLEEPS}, 'does not sleep when Bluetooth already took the mic' );
    $ENV{CURRENT_OUTPUT} = $ENV{OUTPUT};
    is( $run->('aqblu-up.sh'), "connect 2c-81-bf-21-ef-8f\n", 'leaves mic restoration to the automation' );
    $ENV{CURRENT_INPUT} = $ENV{INPUT};
    is( $run->(@restore), "playback\n", 'does not switch devices already in use' );
    $ENV{INPUT} = 'MacBook Pro Microphone';
    is(
        $run->(@restore),
        "-t input -s MacBook Pro Microphone\nplayback\n",
        'keeps display speakers without the display mic'
    );
    $ENV{OUTPUT} = 'MacBook Pro Speakers';
    is(
        $run->(@restore),
        "-t output -s MacBook Pro Speakers\n-t input -s MacBook Pro Microphone\nplayback\n",
        'uses the laptop devices without the display'
    );
    my $missing = run_command( ['aqair-up.sh'] );
    isnt( $missing->{returncode}, 0, 'reports when AirPods never appear' );
    is( $missing->{stdout}, "connect 74-3f-8e-e9-b8-5b\n", 'a failed connection leaves both devices alone' );
    $ENV{OUTPUT} .= "\naqair";
    $ENV{CURRENT_INPUT} = 'aqair';
    is(
        $run->( 'aqair-up.sh', '--mic-only' ),
        "-t input -s $ENV{INPUT}\n",
        'restores the laptop microphone without connecting AirPods or changing output'
    );
    is(
        $run->('aqair-up.sh'),
        "connect 74-3f-8e-e9-b8-5b\n-t output -s aqair\n",
        'connects by Bluetooth address and selects aqair as output only'
    );
    $ENV{CONNECTED}      = 1;
    $ENV{CURRENT_OUTPUT} = 'aqair';
    $ENV{INPUT}          = 'Studio Display XDR Microphone';
    $ENV{CURRENT_INPUT}  = 'USB Microphone';
    is( $run->('aqair-up.sh'), '', 'keeps connected AirPods and the selected USB microphone' );
    $ENV{CURRENT_INPUT} = $ENV{INPUT};

    for my $device (qw(aqair aqblu)) {
        my $command = "$device-up.sh";
        write_file( $ENV{SLEEPS}, '' );
        local $ENV{NEXT_INPUT} = $device;
        is(
            $run->( $command, '--mic-only' ),
            "-t input -s $ENV{INPUT}\n",
            "restores input after a late switch to $device"
        );
        is( read_file( $ENV{SLEEPS} ), "sleep\n", "stops waiting as soon as $device takes over" );
        write_file( $ENV{SLEEPS}, '' );
        $ENV{NEXT_INPUT} = $device eq 'aqair' ? 'aqblu' : 'aqair';
        is( $run->( $command, '--mic-only' ), '',             "$command leaves the other microphone alone" );
        is( read_file( $ENV{SLEEPS} ),        "sleep\n" x 10, "stops polling if $device never takes over" );
    }
}

sub playback {
    plan skip_all => 'AppleScript requires macOS' unless $^O eq 'darwin';
    my ($script) = read_file("$source/airfoil-play.sh") =~ /^(on run\n.*?)^on startPlayers\(/ms;
    die 'Cannot isolate playback logic' if !$script || $script =~ /tell application/i;
    $script =~ s/^ +delay .*//mg;
    $script .= <<'APPLESCRIPT';
property activeNames : {"aqhom"}
on startPlayers()
end startPlayers
on selectSpotify()
    log "source"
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
        my $input = $script . "on speakerNames()\nreturn {$names}\nend speakerNames\n";
        return run_command( [ 'osascript', '-' ], { input => $input } );
    };
    my $all = $run->(qw(aqhom aqhom-coffee-left aqhom-coffee-right TV aqblu));
    is(
        $all->{stderr},
        "source\nconnect aqhom-coffee-left\nconnect aqhom-coffee-right\nconnect aqblu\nplay\n",
        'connects every matching output and skips active and unrelated speakers'
    );
    my $partial = $run->(qw(aqhom-night aqhom-silent aqhom-guest));
    is( $partial->{returncode}, 0, 'one connected speaker is enough' );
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
