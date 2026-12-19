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

    func show(_ volume: Volume) {
        let bars = volume.segments(width: 213, scale: 2)
        let snapshot = "\(getpid()) \(volume.level) \(bars.count) \(bars.last!.width)"
        try! snapshot.write(to: scriptURL.appendingPathExtension("snapshot"), atomically: true, encoding: .utf8)
        let meter = Meter()
        meter.show(volume, scale: 2, visible: false, reduceMotion: false)
        let animation = meter.fill.animation(forKey: "level") as? CABasicAnimation
        let from = (animation?.fromValue as? NSNumber)?.doubleValue ?? -1
        let motion = "\(from) \(meter.fill.frame.minX) \(meter.fill.frame.width)"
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
on adjust(mode)
    set previousLevel to currentLevel
    if mode is "up" then set currentLevel to currentLevel + stepPercent
    if mode is "down" then set currentLevel to currentLevel - stepPercent
    if currentLevel > 100 then set currentLevel to 100
    if currentLevel < 0 then set currentLevel to 0
    return {currentLevel, stepPercent, previousLevel}
end adjust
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
    $run->( $hud, 'start' );
    ok( !-e $snapshot, 'warm-up leaves the panel hidden' );
    $run->("$dir/bin/airfoil-up.sh");
    my ($pid) = split ' ', read_file($snapshot);
    like( read_file($snapshot), qr/^$pid 80\.0 10 /, 'symlink raises volume in ten steps' );
    is( read_file("$script.motion"), '149.1 0.0 170.4', 'right edge moves from 70% to 80%' );
    $run->("$dir/airfoil/airfoil-down.sh");
    like( read_file($snapshot), qr/^$pid 70\.0 10 /, 'direct hotkey reuses the helper and compiled script' );
    is( read_file("$script.motion"), '170.4 0.0 149.1', 'right edge moves back from 80% to 70%' );

    write_file( $script, $fake =~ s/: 70/: 95/r );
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
    write_file( $script, qq{on adjust(mode)\nerror "Disable linked volume"\nend adjust\n} );
    like( run_command( [ $hud, 'down' ] )->{stderr}, qr/Disable linked volume/, 'returns script errors' );
    isnt( run_command( [ $hud, 101 ] )->{returncode}, 0, 'rejects out-of-range levels' );
    $run->( $hud, 'quit' );
}

run_cases( { overlay => \&overlay } );
