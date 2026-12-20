# Airfoil regression tests use the real client and message port with a headless panel.
use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;
use Time::HiRes qw(sleep);

my $source = "$FindBin::Bin/../airfoil";

# Keep the real discovery, volume math and anchor selection. Replace only the Airfoil calls.
sub mix_script {
    my (@speakers) = @_;
    my $script = read_file("$source/lib.applescript");
    $script =~ s/^on speakerNames\(\).*//ms or die 'Cannot isolate the Airfoil handlers';
    die 'Unexpected app access in simulated mix' if $script =~ /tell application/i;
    $script =~ s/^property bluPercent : .*/property bluPercent : 70/m;
    $script =~ s/^property homPercent : .*/property homPercent : 30/m;
    $script =~ s/^property stepPercent : .*/property stepPercent : 10/m;
    my $names = join ', ', map { qq{"$_"} } @speakers;
    return $script . "on speakerNames()\nreturn {$names}\nend speakerNames\n" . <<'APPLESCRIPT';
on airfoilRunning()
    return true
end airfoilRunning
on checkUnlinked()
end checkUnlinked
on readLevel(outputName)
    if outputName is "aqblu" then return 0.7
    return 0.3
end readLevel
on writeLevel(outputName, newLevel)
    log (outputName & "=" & (round (newLevel * 10000)))
end writeLevel
APPLESCRIPT
}

# At 50/35, the HUD levels are night 20%, blu 40%, guest 50%, coffee 60%.
sub uneven_mix {
    my $script = mix_script(qw(aqblu aqhom-coffee-left aqhom-night aqhom-guest));
    $script =~ s/bluPercent : 70/bluPercent : 50/;
    $script =~ s/homPercent : 30/homPercent : 35/;
    $script =~ s/^on readLevel.*//ms;
    return $script . <<'APPLESCRIPT';
on readLevel(outputName)
    if outputName is "aqblu" then return 0.4
    if outputName is "aqhom-night" then return 0.14
    if outputName is "aqhom-guest" then return 0.35
    return 0.42
end readLevel
on writeLevel(outputName, newLevel)
    log (outputName & "=" & (round (newLevel * 10000)))
    if outputName is "aqhom-night" then error "Offline"
end writeLevel
APPLESCRIPT
}

sub mix {
    plan skip_all => 'Airfoil requires macOS' unless $^O eq 'darwin';
    my $run = sub {
        my ( $script, @args ) = @_;
        return run_command( [ 'osascript', '-', @args ], { input => $script } );
    };
    my @names  = qw(aqblu aqhom-coffee-left aqhom-night aqhom-guest);
    my $all    = mix_script(@names);
    my $result = $run->($all);
    is( $result->{returncode}, 0, 'restore succeeds with all four speakers' );
    is(
        $result->{stderr},
        "aqblu=7000\naqhom-coffee-left=3000\naqhom-night=3000\naqhom-guest=3000\n",
        'all four receive the configured mix in discovery order on ties'
    );

    for my $mask ( 1 .. 15 ) {
        my @available = @names[ grep { $mask & ( 1 << $_ ) } 0 .. $#names ];
        my $up        = $run->( mix_script(@available), 'up' );
        my @writes    = sort grep { /=/ } split /\n/, $up->{stderr};
        my @expected  = sort map  { $_ . ( $_ eq 'aqblu' ? '=8000' : '=3429' ) } @available;
        is_deeply( \@writes, \@expected, 'adjusts exactly ' . join( ', ', @available ) );
    }
    my $expanded = mix_script(
        qw(aqhom aqhom-coffee-left aqhom-coffee-right aqhom-new aqblu aqhome aqhomish aqblu-other TV));
    $result = $run->( $expanded, 'up' );
    is(
        $result->{stderr},
        "aqhom=3429\naqhom-coffee-left=3429\naqhom-coffee-right=3429\naqhom-new=3429\naqblu=8000\n",
        'every playback target gets one absolute step, including both sides of a stereo pair'
    );
    $result = $run->( mix_script('aqblu'), 'up' );
    is( $result->{stderr}, "aqblu=8000\nMissing speakers: aqhom\n", 'reports a missing home group' );
    my $partial = mix_script(qw(aqhom-night unrelated));
    $result = $run->( $partial, 'up' );
    is( $result->{returncode}, 0, 'one matching speaker is enough' );
    is(
        $result->{stderr},
        "aqhom-night=3429\nMissing speakers: aqblu\n",
        'a quieter speaker preserves the ratio and reports the missing Bluetooth speaker'
    );
    $result = $run->( $partial, 'down' );
    like( $result->{stderr}, qr/^aqhom-night=2571\n/, 'decreases use the same full-mix scale' );
    $result = $run->($partial);
    like( $result->{stderr}, qr/^aqhom-night=3000\n/, 'restore preserves the quieter speaker setting' );
    $result = $run->( $partial =~ s/homPercent : 30/homPercent : 0/r, 'up' );
    like( $result->{stderr}, qr/^aqhom-night=0\n/, 'a zero-weight survivor stays muted' );

    my $gone = $all =~ s/    log /    if outputName is "aqhom-night" then error number -1719\n    log /r;
    $result = $run->( $gone, 'up' );
    is( $result->{returncode}, 0, 'a speaker disappearing during a write leaves other speakers usable' );
    like(
        $result->{stderr},
        qr/aqhom-guest=3429\nMissing speakers: aqhom-night/,
        'late disappearance is reported'
    );
    my $lost_anchor = $all =~ s/then return 0\.7/then error number -1728/r;
    $result = $run->( $lost_anchor, 'up' );
    is( $result->{returncode}, 0, 'loss of the reference during discovery selects a new reference' );
    like(
        $result->{stderr},
        qr/aqhom-guest=3429\nMissing speakers: aqblu/,
        'the new reference keeps the mix scale'
    );

    my $returning = uneven_mix() =~ s/then return 0\.4/then return 0.01/r;
    $returning =~ s/^on speakerNames\(\)/property firstPoll : true
on speakerNames()
    if firstPoll then
        set firstPoll to false
        return {"aqhom-night"}
    end if/m;
    $result = $run->( $returning, 'sync-aqblu' );
    is( $result->{returncode}, 0,              'waits for Airfoil to discover aqblu' );
    is( $result->{stderr},     "aqblu=2000\n", 'only aqblu follows the quietest home speaker on reconnect' );
    my $custom = mix_script(qw(aqblu aqhom TV)) =~ s/return 0\.3/return 0.15/r;
    $result = $run->( $custom, 'sync-aqblu' );
    is( $result->{stderr}, "aqblu=3500\n", 'reconnect uses the configured 70:30 balance' );
    $result = $run->( mix_script(qw(aqblu TV)), 'sync-aqblu' );
    is( $result->{returncode}, 0,  'a missing home group is harmless on reconnect' );
    is( $result->{stderr},     '', 'leaves aqblu alone without a reference volume' );
    my $linked = $all =~ s/^on checkUnlinked\(\)/on checkUnlinked()\n    error "Linked volume"/mr;
    $result = $run->( $linked, 'sync-aqblu' );
    like( $result->{stderr}, qr/Linked volume/, 'rejects linked volume on reconnect' );
    unlike( $result->{stderr}, qr/aqblu=/, 'refuses to change the other speakers through a linked write' );

    my $uneven = uneven_mix();
    $result = $run->( $uneven, 'up' );
    is( $result->{returncode}, 0, 'a rejected first write leaves the other speakers usable' );
    is(
        $result->{stderr},
        "aqhom-night=2100\naqblu=5000\naqhom-guest=3500\naqhom-coffee-left=3500\naqhom-night: Offline\n",
        'lowest normalized volume first, then the first successful write sets the mix'
    );
    like( $result->{stdout}, qr/^50(?:\.0)?, 10, 40(?:\.0)?/, 'reports the successful anchor and target' );
    $result = $run->( $uneven =~ s/aqhom-night" then error/aqhom-guest" then error/r, 'down' );
    is( $result->{returncode}, 0, 'a later write failure is a warning' );
    is(
        $result->{stderr},
        "aqhom-night=700\naqblu=1000\naqhom-guest=700\naqhom-coffee-left=700\naqhom-guest: Offline\n",
        'a failed follower neither undoes successful writes nor blocks the next speaker'
    );
    $result = $run->( $uneven =~ s/if outputName is "aqhom-night" then error/error/r, 'up' );
    isnt( $result->{returncode}, 0, 'failure of every write is an error' );
    like(
        $result->{stderr},
        qr/No Airfoil speaker accepted.*aqhom-night.*aqblu.*aqhom-guest.*aqhom-coffee-left/s,
        'all failed outputs are named'
    );
    $result = $run->( mix_script('unrelated'), 'up' );
    isnt( $result->{returncode}, 0, 'no matching speakers is an error' );
    like(
        $result->{stderr},
        qr/No configured Airfoil speakers found.*aqblu.*aqhom/,
        'no-match error names both missing speaker groups'
    );
}

sub overlay {
    plan skip_all => 'Airfoil requires macOS' unless $^O eq 'darwin';
    my $dir = tempdir( 'airfoil-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    local $ENV{HOME} = "$dir/home";
    my $bin = "$ENV{HOME}/.local/bin";
    my $hud = "$bin/airfoil-hud";
    make_path( "$dir/airfoil/Sources", "$dir/bin" );
    copy_preserve( "$source/../bin/$_", "$dir/bin/$_" )                  for qw(dotln hpath);
    copy_preserve( $_,                  "$dir/airfoil/" . basename($_) ) for glob "$source/*.sh";
    copy_preserve( "$source/$_",        "$dir/airfoil/$_" )
      for qw(Package.swift Sources/main.swift Sources/meter.swift);
    write_file( "$dir/airfoil/Sources/hud.swift", <<'SWIFT' );
import AppKit
@MainActor
enum Keyboard {
    static var repeatDelay: TimeInterval { keys.contains("slow") ? 2 : 0.15 }
    static var repeatInterval: TimeInterval { keys.contains("off") ? 0 : 0.06 }
    static var keys: [String] {
        let text = try? String(contentsOf: scriptURL.appendingPathExtension("keys"), encoding: .utf8)
        return (text ?? "").components(separatedBy: " ")
    }
    static var modifiers: CGEventFlags {
        var flags = CGEventFlags()
        if keys.contains("cmd") { flags.insert(.maskCommand) }
        if keys.contains("opt") { flags.insert(.maskAlternate) }
        if keys.contains("ctrl") { flags.insert(.maskControl) }
        if keys.contains("shift") { flags.insert(.maskShift) }
        return flags
    }
    static func isDown(_ key: CGKeyCode) -> Bool { keys.contains(String(key)) }
}

@MainActor
final class Overlay {
    static func run() { dispatchMain() }

    let meter = Meter()
    var visible = false

    func show(_ volume: Volume) {
        let history = scriptURL.appendingPathExtension("history")
        let entries = (try? String(contentsOf: history, encoding: .utf8)) ?? ""
        try! (entries + "\(volume.level) ").write(to: history, atomically: true, encoding: .utf8)
        let bars = volume.segments(width: meter.track.bounds.width, scale: 2)
        let snapshot = "\(getpid()) \(volume.level) \(bars.count) \(bars.last!.width < bars.first!.width)"
        try! snapshot.write(to: scriptURL.appendingPathExtension("snapshot"), atomically: true, encoding: .utf8)
        // Inspect the animation before Core Animation commits the unattached layers.
        CATransaction.begin()
        meter.show(volume, scale: 2, visible: visible, reduceMotion: false)
        visible = true
        let animation = meter.fill.animation(forKey: "level") as? CABasicAnimation
        func percent(_ width: Double) -> Int { Int((100 * width / meter.track.bounds.width).rounded()) }
        let from = (animation?.fromValue as? NSNumber).map { percent($0.doubleValue) } ?? -1
        let motion = "\(from) \(percent(meter.fill.frame.width))"
        // Simulate a completed glide before the next press.
        meter.fill.removeAnimation(forKey: "level")
        CATransaction.commit()
        try! motion.write(to: scriptURL.appendingPathExtension("motion"), atomically: true, encoding: .utf8)
    }
}
SWIFT
    run_command( ["$dir/airfoil/install.sh"], { check => 1, timeout => 120 } );
    my $script   = "$dir/airfoil/lib.applescript";
    my $snapshot = "$script.snapshot";
    my $fake     = <<'APPLESCRIPT';
property stepPercent : 10
property currentLevel : 70
on prepareLevel(mode)
    set targetLevel to currentLevel
    if mode is "up" then set targetLevel to targetLevel + stepPercent
    if mode is "down" then set targetLevel to targetLevel - stepPercent
    if targetLevel > 100 then set targetLevel to 100
    if targetLevel < 0 then set targetLevel to 0
    return {targetLevel, stepPercent, currentLevel}
end prepareLevel
on applyLevel(mode)
    set adjustment to prepareLevel(mode)
    set targetLevel to item 1 of adjustment
    set currentLevel to targetLevel
    return adjustment & {""}
end applyLevel
APPLESCRIPT
    write_file( $script, $fake );

    for my $name (qw(airfoil-up.sh airfoil-down.sh)) {
        for my $flag (qw(-h --help)) {
            like( run_command( [ "$bin/$name", $flag ] )->{stdout}, qr/^Usage:/, "$name $flag" );
        }
    }

    my $run = sub { run_command( [@_], { check => 1, timeout => 15 } ) };
    local $ENV{AIRFOIL_RELEASE} = "$dir/release";
    $run->( $hud, 'start' );
    ok( !-e $snapshot, 'warm-up leaves the panel hidden' );
    $run->("$bin/airfoil-up.sh");
    my ($pid) = split ' ', read_file($snapshot);
    like( read_file($snapshot), qr/^$pid 80\.0 10 /, 'symlink raises volume in ten steps' );
    is( read_file("$script.motion"), '-1 80', 'first press reveals the new level immediately' );
    $run->("$dir/airfoil/airfoil-down.sh");
    like( read_file($snapshot), qr/^$pid 70\.0 10 /, 'direct hotkey reuses the helper and compiled script' );
    is( read_file("$script.motion"), '80 70', 'meter moves back from 80% to 70%' );

    write_file( $script, $fake =~ s/: 70/: 95/r );
    $run->( $hud, 95 );
    is( read_file("$script.motion"), '70 95', 'meter moves from the displayed level to 95%' );
    $run->( $hud, 'up' );
    is( read_file("$script.motion"), '95 100', 'clamped step starts at the actual prior level' );
    $run->( $hud, 'up' );
    is( read_file("$script.motion"), '-1 100', 'no motion when already at maximum' );

    write_file( $script, $fake =~ s/: 10/: 6.25/r );
    $run->( $hud, 'up' );
    like( read_file($snapshot), qr/^$pid 76\.25 16 /, 'step edits update both volume and dividers' );
    write_file( $script, $fake =~ s/: 10/: 30/r );
    $run->( $hud, 100 );
    is( read_file($snapshot), "$pid 100.0 4 true", 'non-divisor step leaves a short final segment' );
    $run->( $hud, 0 );
    like( read_file($snapshot), qr/^$pid 0\.0 4 /, 'zero level retains the empty segments' );
    write_file( $script, $fake =~ s/: 10/: 0/r );
    isnt( run_command( [ $hud, 'up' ] )->{returncode}, 0, 'invalid step fails without drawing' );
    write_file( $script, $fake =~ s/set currentLevel to targetLevel/error "Disable linked volume"/r );
    like( run_command( [ $hud, 'down' ] )->{stderr}, qr/Disable linked volume/, 'returns script errors' );
    like( read_file($snapshot), qr/^$pid 70\.0 10 /, 'failed decrease restores the prior level' );
    is( read_file("$script.motion"), '60 70', 'rollback animates from the rejected level' );

    # Hold the first write open and reject it only after a second press.
    my $gate = <<'APPLESCRIPT';
    if not rejected then
        set rejected to true
        do shell script "for i in {1..100}; do [ -f \"$AIRFOIL_RELEASE\" ] && exit 0; sleep 0.05; done; exit 1"
        error "Speaker unavailable"
    end if
    set currentLevel to targetLevel
APPLESCRIPT
    write_file( $script,
        "property rejected : false\n" . ( $fake =~ s/set currentLevel to targetLevel/$gate/r ) );

    # Start from an ordinary CLI session, then change the calling workflow in place.
    local $ENV{alfred_preferences} = "$dir/Alfred Preferences";
    my $workflow = "$ENV{alfred_preferences}/workflows/airfoil";
    make_path($workflow);
    my $shortcuts = sub {
        my ( $up, $modifiers ) = @_;
        my $plist = {
            objects => [
                {
                    type   => 'alfred.workflow.trigger.hotkey',
                    uid    => 'a',
                    config => { hotkey => $up, hotmod => $modifiers }
                },
                {
                    type   => 'alfred.workflow.trigger.hotkey',
                    uid    => 'b',
                    config => { hotkey => 27, hotmod => 1572864 }
                },
                {
                    type   => 'alfred.workflow.action.script',
                    uid    => 'c',
                    config => { scriptfile => '/bin/airfoil-down.sh' }
                },
                {
                    type   => 'alfred.workflow.action.script',
                    uid    => 'd',
                    config => { scriptfile => '/bin/airfoil-up.sh' }
                }
            ],
            connections => { a => [ { destinationuid => 'd' } ], b => [ { destinationuid => 'c' } ] }
        };
        run_command( [ 'plutil', '-convert', 'xml1', '-o', "$workflow/info.plist", '-' ],
            { input => encode_json($plist), check => 1 } );
    };
    $shortcuts->( 24, 1572864 );
    write_file( "$script.history", '' );
    {
        local $ENV{alfred_workflow_uid} = 'airfoil';
        write_file( "$script.keys", 'cmd opt 24' );
        $run->( $hud, 'up' );
        for ( 1 .. 200 ) {
            last if -s "$script.history";
            sleep 0.01;
        }
        is( read_file("$script.history"), '80.0 ', 'first step appears before the write completes' );
        sleep 0.3;
        is( read_file("$script.history"), '80.0 ', 'hold skips repeat ticks while a speaker is busy' );
        write_file( "$script.keys", '' );
        $run->( $hud, 'up' );
        is( read_file("$script.history"), '80.0 90.0 ', 'a second press advances the pending level' );
    }
    write_file( $ENV{AIRFOIL_RELEASE}, '' );
    $run->( $hud, 'start' );
    is( read_file("$script.history"), '80.0 90.0 80.0 ', 'failure removes only its own step' );
    $run->( $hud, 'down' );
    like( read_file($snapshot), qr/^$pid 70\.0 10 /, 'next press starts from confirmed volume' );

    my $wait_for = sub {
        my ($level) = @_;
        for ( 1 .. 200 ) {
            last if read_file("$script.history") =~ /$level\.0 /;
            sleep 0.01;
        }
    };
    write_file( $script,           $fake );
    write_file( "$script.history", '' );
    {
        local $ENV{alfred_workflow_uid} = 'airfoil';
        write_file( "$script.keys", 'cmd opt 27' );
        $run->("$bin/airfoil-down.sh");
        $wait_for->(40);
        write_file( "$script.keys", 'cmd 27' );
        sleep 0.2;
        is( read_file("$script.history"), '60.0 50.0 40.0 ', 'releasing Option stops a held decrease' );

        write_file( "$script.keys", 'cmd opt 24' );
        $run->("$bin/airfoil-up.sh");
        write_file( "$script.keys", 'cmd opt' );
        sleep 0.3;
        is( read_file("$script.history"), '60.0 50.0 40.0 50.0 ', 'key released during delay stays a tap' );

        write_file( "$script.history", '' );
        write_file( "$script.keys",    'cmd opt 24 27' );
        $run->( $hud, 'down' );
        $run->( $hud, 'up' );
        $wait_for->(100);
        sleep 0.15;
        is(
            read_file("$script.history"),
            '40.0 50.0 60.0 70.0 80.0 90.0 100.0 ',
            'new direction cancels the earlier hold and stops at maximum'
        );
    }
    write_file( "$script.history", '' );
    $run->( $hud, 'down' );
    sleep 0.3;
    is( read_file("$script.history"), '90.0 ', 'command-line adjustment never repeats' );
    {
        local $ENV{alfred_workflow_uid} = 'airfoil';
        write_file( "$script.keys", '' );
        $run->( $hud, 'down' );
        sleep 0.3;
        is( read_file("$script.history"),
            '90.0 80.0 ', 'Alfred Remote without a shortcut stays a single step' );

        write_file( $script, $fake =~ s/set currentLevel to targetLevel/error "Speaker unavailable"/r );
        write_file( "$script.history", '' );
        write_file( "$script.keys",    'cmd opt 24' );
        $run->( $hud, 'up' );
        $wait_for->(70);
        sleep 0.3;
        is( read_file("$script.history"), '80.0 70.0 ', 'a failed write rolls back and ends the hold' );

        write_file( $script,           $fake );
        write_file( "$script.history", '' );
        $shortcuts->( 0, 393216 );    # Control-Shift-A
        $run->( $hud, 'up' );
        sleep 0.3;
        is( read_file("$script.history"), '80.0 ', 'previous shortcut stops repeating after an Alfred edit' );
        write_file( "$script.keys", 'ctrl shift 0' );
        $run->( $hud, 'up' );
        $wait_for->(100);
        is(
            read_file("$script.history"),
            '80.0 90.0 100.0 ',
            'edited key and modifiers repeat without restart'
        );
        like( read_file($snapshot), qr/^$pid /, 'same helper reads the new binding' );
        $run->( $hud, 'down' );
        sleep 0.3;
        is( read_file("$script.history"), '80.0 90.0 100.0 90.0 ', 'only the connected action repeats' );

        write_file( "$script.history", '' );
        for my $setting (qw(slow off)) {
            write_file( "$script.keys", "cmd opt 27 $setting" );
            $run->( $hud, 'down' );
            sleep 0.3;
        }
        is( read_file("$script.history"),
            '80.0 70.0 ', 'new delay and disabled interval apply to later holds' );
        write_file( "$workflow/info.plist", '' );
        write_file( "$script.keys",         'cmd opt 27' );
        $run->( $hud, 'down' );
        sleep 0.3;
        is(
            read_file("$script.history"),
            '80.0 70.0 60.0 ',
            'unreadable bindings still allow one adjustment'
        );
    }
    write_file( $script, mix_script('aqhom-night') );
    my $partial = $run->( $hud, 'up' );
    like(
        $partial->{stderr},
        qr/Missing speakers: aqblu/,
        'the helper returns missing speakers as a warning with a successful exit'
    );
    like( read_file($snapshot), qr/^$pid 80\.0 /, 'partial success confirms the new volume' );
    write_file( $script, uneven_mix() );
    my $accepted = $run->( $hud, 'up' );
    like( $accepted->{stderr},  qr/aqhom-night: Offline/, 'helper names the rejected speaker' );
    like( read_file($snapshot), qr/^$pid 50\.0 /, 'HUD confirms the level of the first successful speaker' );
    write_file( $script, mix_script() );
    my $offline = run_command( [ $hud, 'up' ] );
    isnt( $offline->{returncode}, 0, 'the helper fails with no speakers' );
    like( $offline->{stderr}, qr/No configured Airfoil speakers found/, 'the helper explains the failure' );
    isnt( run_command( [ $hud, 101 ] )->{returncode}, 0, 'rejects out-of-range levels' );
    $run->( $hud, 'quit' );
}

run_cases( { mix => \&mix, overlay => \&overlay } );
