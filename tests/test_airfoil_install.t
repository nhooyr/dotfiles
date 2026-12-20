use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

sub cache {
    my $root = "$FindBin::Bin/..";
    my $dir  = tempdir( 'airfoil-build-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my $src  = "$dir/airfoil";
    my $hud  = "$src/.build/airfoil-hud";
    my $link = "$dir/home/.local/bin/airfoil-hud";
    make_path( $src, "$dir/bin" );
    copy_preserve( "$root/bin/$_", "$dir/bin/$_" )          for qw(dotln hpath);
    copy_preserve( $_,             "$src/" . basename($_) ) for glob "$root/airfoil/*.sh";
    write_file( "$src/$_", 'source' ) for qw(main.swift hud.swift meter.swift);
    write_file( "$dir/bin/swiftc", <<'SH' );
#!/bin/sh
set -eu
while [ "$1" != '-o' ]; do shift; done
printf 'build\n' >>builds
printf '%s\n' "$2" >"$2"
if [ -e fail ]; then exit 1; fi
chmod +x "$2"
SH
    chmod 0755, "$dir/bin/swiftc" or die $!;
    local $ENV{HOME}         = "$dir/home";
    local $ENV{NO_OVERWRITE} = 1;
    my $install = sub { run_command( [ "$src/install.sh", @_ ], { check => 1 } ) };
    my $builds  = sub { scalar split /\n/, read_file("$src/builds") };

    for my $flag (qw(-h --help)) {
        like( $install->($flag)->{stdout}, qr/^Usage:/, "install $flag" );
    }
    $install->();
    is( $builds->(), 1, 'first install compiles the HUD' );
    unlink $link or die $!;
    write_file( "$src/lib.applescript", 'updated mix' );
    write_file( "$src/main.swift",      'source' );
    $install->();
    is( $builds->(), 1, 'same Swift contents and changed AppleScript reuse the build' );
    ok( -x $link && same_file( $hud, $link ), 'cached install restores a missing link' );
    my $expected = 1;

    for my $file (qw(main.swift hud.swift meter.swift)) {
        write_file( "$src/$file", 'changed' );
        $install->();
        is( $builds->(), ++$expected, "$file invalidates the build" );
    }
    unlink $hud or die $!;
    $install->();
    is( $builds->(), ++$expected, 'a missing executable is rebuilt' );
    my $previous = read_file($hud);
    write_file( "$src/install.sh", read_file("$src/install.sh") =~ s/-O /-Onone /r );
    write_file( "$src/fail",       '' );
    isnt( run_command( ["$src/install.sh"] )->{returncode}, 0, 'changed compiler options trigger a build' );
    is( read_file($hud), $previous, 'failed build leaves the working HUD intact' );
    unlink "$src/fail" or die $!;
    $install->();
    is( $builds->(), $expected + 2, 'retry compiles again after failure' );
}

run_cases( { cache => \&cache } );
