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
    for my $name (qw(airfoil-play.sh aqblu-up.sh)) {
        symlink "$source/$name", "$dir/$name" or die $!;
    }
    write_file( "$dir/SwitchAudioSource", <<'SH' );
#!/bin/sh
case "$*" in
-c) echo aqblu ;;
'-t output -a') echo "$OUTPUT" ;;
'-t input -a') echo "$INPUT" ;;
'-t output -c') echo "$CURRENT_OUTPUT" ;;
'-t input -c') echo "$CURRENT_INPUT" ;;
*) echo "$*" ;;
esac
SH
    write_file( "$dir/blueutil",  "#!/bin/sh\necho bluetooth\n" );
    write_file( "$dir/osascript", "#!/bin/sh\necho playback\n" );
    chmod 0755, "$dir/$_" or die $! for qw(SwitchAudioSource blueutil osascript);
    my $run = sub { run_command( [@_], { check => 1 } )->{stdout} };
    for my $command (qw(airfoil-play.sh aqblu-up.sh)) {
        for my $flag (qw(-h --help)) {
            like( $run->( $command, $flag ), qr/^Usage:/, "$command $flag" );
        }
    }
    local $ENV{OUTPUT} = 'Studio Display XDR Speakers';
    local $ENV{INPUT}  = 'Studio Display XDR Microphone';
    my $display = "-t output -s $ENV{OUTPUT}\n-t input -s $ENV{INPUT}\n";
    is( $run->('airfoil-play.sh'), $display . "playback\n",  'sets both display devices without Bluetooth' );
    is( $run->('aqblu-up.sh'),     "bluetooth\n" . $display, 'aqblu-up still connects Bluetooth first' );
    local $ENV{CURRENT_OUTPUT} = $ENV{OUTPUT};
    local $ENV{CURRENT_INPUT}  = $ENV{INPUT};
    is( $run->('airfoil-play.sh'), "playback\n", 'does not switch devices already in use' );
    $ENV{INPUT} = 'MacBook Pro Microphone';
    is( $run->('airfoil-play.sh'), "-t input -s MacBook Pro Microphone\nplayback\n", 'missing display mic' );
    $ENV{OUTPUT} = 'MacBook Pro Speakers';
    is(
        $run->('airfoil-play.sh'),
        "-t output -s MacBook Pro Speakers\n-t input -s MacBook Pro Microphone\nplayback\n",
        'uses the laptop devices without the display'
    );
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
