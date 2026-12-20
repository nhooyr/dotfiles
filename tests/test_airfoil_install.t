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
    write_file( "$dir/bin/swift", <<'SH' );
#!/bin/sh
set -eu
[ "$1" = build ]
case " $* " in
*' release '*) ;;
*) exit 1 ;;
esac
mkdir -p .build/release
cp product .build/release/airfoil-hud
[ ! -e fail ]
SH
    chmod 0755, "$dir/bin/swift" or die $!;
    local $ENV{HOME}         = "$dir/home";
    local $ENV{NO_OVERWRITE} = 1;
    my $install = sub { run_command( [ "$src/install.sh", @_ ], { check => 1 } ) };

    for my $flag (qw(-h --help)) {
        like( $install->($flag)->{stdout}, qr/^Usage:/, "install $flag" );
    }
    write_file( "$src/product", 'first build' );
    $install->();
    ok( -x $link && same_file( $hud, $link ), 'links the installed release executable' );
    my $inode = ( stat $hud )[1];
    unlink $link or die $!;
    write_file( "$src/lib.applescript", 'updated mix' );
    $install->();
    is( ( stat $hud )[1], $inode, 'unchanged release keeps the running helper alive' );
    ok( -x $link && same_file( $hud, $link ), 'cached install restores a missing link' );

    write_file( "$src/product", 'next build' );
    write_file( "$src/fail",    '' );
    isnt( run_command( ["$src/install.sh"] )->{returncode}, 0, 'reports a failed SwiftPM build' );
    is( read_file($link), 'first build', 'failed build leaves the working HUD intact' );
    unlink "$src/fail" or die $!;
    $install->();
    is( read_file($link), 'next build', 'retry installs the updated product' );
    unlink $hud or die $!;
    $install->();
    ok( -x $link, 'restores a missing executable' );
}

run_cases( { cache => \&cache } );
