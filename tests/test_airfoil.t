# Airfoil regression tests use the real client and message port with a headless panel.
use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $source = "$FindBin::Bin/../airfoil";

sub overlay {
    plan skip_all => 'Airfoil requires macOS' unless $^O eq 'darwin';
    my $dir   = tempdir( 'airfoil-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my $build = "$dir/airfoil/.build";
    my $hud   = "$build/airfoil-hud";
    make_path( $build, "$dir/bin" );
    write_file( "$dir/Overlay.swift", <<'SWIFT' );
import AppKit
@MainActor
final class Overlay {
    static func run() { dispatchMain() }

    let meter = Meter()
    var visible = false

    func show(_ volume: Volume) {
        let history = scriptURL.appendingPathExtension("history")
        let entries = (try? String(contentsOf: history, encoding: .utf8)) ?? ""
        try! (entries + "\(volume.level) ").write(to: history, atomically: true, encoding: .utf8)
        let bars = volume.segments(width: 213, scale: 2)
        let snapshot = "\(getpid()) \(volume.level) \(bars.count) \(bars.last!.width)"
        try! snapshot.write(to: scriptURL.appendingPathExtension("snapshot"), atomically: true, encoding: .utf8)
        // Inspect the animation before Core Animation commits the unattached layers.
        CATransaction.begin()
        meter.show(volume, scale: 2, visible: visible, reduceMotion: false)
        visible = true
        let animation = meter.fill.animation(forKey: "level") as? CABasicAnimation
        if let animation, let curve = animation.timingFunction {
            let points = [1, 2].flatMap { index -> [Float] in
                var point = [Float](repeating: 0, count: 2)
                curve.getControlPoint(at: index, values: &point)
                return point
            }
            let glide = "\(animation.duration) \(points)"
            try! glide.write(to: scriptURL.appendingPathExtension("glide"), atomically: true, encoding: .utf8)
        }
        let from = (animation?.fromValue as? NSNumber)?.doubleValue ?? -1
        let motion = "\(from) \(meter.fill.frame.minX) \(meter.fill.frame.width)"
        // Simulate a completed glide before the next press.
        meter.fill.removeAnimation(forKey: "level")
        CATransaction.commit()
        try! motion.write(to: scriptURL.appendingPathExtension("motion"), atomically: true, encoding: .utf8)
    }
}
SWIFT
    system( 'swiftc', '-swift-version', '6', "$source/main.swift", "$source/meter.swift",
        "$dir/Overlay.swift", '-o', $hud ) == 0
      or BAIL_OUT('Cannot build Airfoil helper');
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
on applyLevel(targetLevel)
    set currentLevel to targetLevel
end applyLevel
APPLESCRIPT
    write_file( $script, $fake );

    for my $name (qw(airfoil-up.sh airfoil-down.sh)) {
        copy_preserve( "$source/$name", "$dir/airfoil/$name" );
        symlink "$dir/airfoil/$name", "$dir/bin/$name" or die $!;
        for my $flag (qw(-h --help)) {
            like( run_command( [ "$dir/bin/$name", $flag ] )->{stdout}, qr/^Usage:/, "$name $flag" );
        }
    }

    my $run = sub { run_command( [@_], { check => 1, timeout => 15 } ) };
    local $ENV{AIRFOIL_RELEASE} = "$dir/release";
    $run->( $hud, 'start' );
    ok( !-e $snapshot, 'warm-up leaves the panel hidden' );
    $run->("$dir/bin/airfoil-up.sh");
    my ($pid) = split ' ', read_file($snapshot);
    like( read_file($snapshot), qr/^$pid 80\.0 10 /, 'symlink raises volume in ten steps' );
    is( read_file("$script.motion"), '-1.0 0.0 170.4', 'first press reveals the new level immediately' );
    $run->("$dir/airfoil/airfoil-down.sh");
    like( read_file($snapshot), qr/^$pid 70\.0 10 /, 'direct hotkey reuses the helper and compiled script' );
    is( read_file("$script.motion"), '170.4 0.0 149.1', 'right edge moves back from 80% to 70%' );
    is(
        read_file("$script.glide"),
        '0.124 [0.2, 0.4, 0.55, 1.0]',
        'visible meter follows the measured easing curve over 124 ms'
    );

    write_file( $script, $fake =~ s/: 70/: 95/r );
    $run->( $hud, 95 );
    is( read_file("$script.motion"), '149.1 0.0 202.35', 'right edge moves from the displayed level to 95%' );
    $run->( $hud, 'up' );
    is( read_file("$script.motion"), '202.35 0.0 213.0', 'clamped step starts at the actual prior level' );
    $run->( $hud, 'up' );
    is( read_file("$script.motion"), '-1.0 0.0 213.0', 'no motion when already at maximum' );

    write_file( $script, $fake =~ s/: 10/: 6.25/r );
    $run->( $hud, 'up' );
    like( read_file($snapshot), qr/^$pid 76\.25 16 /, 'step edits update both volume and dividers' );
    write_file( $script, $fake =~ s/: 10/: 30/r );
    $run->( $hud, 100 );
    is( read_file($snapshot), "$pid 100.0 4 21.0", 'non-divisor step leaves a short final segment' );
    $run->( $hud, 0 );
    like( read_file($snapshot), qr/^$pid 0\.0 4 /, 'zero level retains the empty segments' );
    write_file( $script, $fake =~ s/: 10/: 0/r );
    isnt( run_command( [ $hud, 'up' ] )->{returncode}, 0, 'invalid step fails without drawing' );
    write_file( $script, $fake =~ s/set currentLevel to targetLevel/error "Disable linked volume"/r );
    like( run_command( [ $hud, 'down' ] )->{stderr}, qr/Disable linked volume/, 'returns script errors' );
    like( read_file($snapshot), qr/^$pid 70\.0 10 /, 'failed decrease restores the prior level' );
    is( read_file("$script.motion"), '127.8 0.0 149.1', 'rollback animates from the rejected level' );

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
    write_file( "$script.history", '' );
    {
        local $ENV{alfred_workflow_uid} = 'airfoil';
        $run->( $hud, 'up' );
        for ( 1 .. 200 ) {
            last if -s "$script.history";
            select undef, undef, undef, 0.01;
        }
        is( read_file("$script.history"), '80.0 ', 'first step appears before the write completes' );
        $run->( $hud, 'up' );
        is( read_file("$script.history"), '80.0 90.0 ', 'a second press advances the pending level' );
    }
    write_file( $ENV{AIRFOIL_RELEASE}, '' );
    $run->( $hud, 'start' );
    is( read_file("$script.history"), '80.0 90.0 80.0 ', 'failure removes only its own step' );
    $run->( $hud, 'down' );
    like( read_file($snapshot), qr/^$pid 70\.0 10 /, 'next press starts from confirmed volume' );
    isnt( run_command( [ $hud, 101 ] )->{returncode}, 0, 'rejects out-of-range levels' );
    $run->( $hud, 'quit' );
}

run_cases( { overlay => \&overlay } );
