use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $program = absolute_path("$FindBin::Bin/../bin/sedi");

sub in_place_editing {
    my $dir     = tempdir( 'sedi-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my $options = { cwd => $dir, env => { PATH => "$dir:/usr/bin:/bin" }, check => 1 };
    my @args    = ( '-e', 's/old/new/', 'file name' );
    write_file( "$dir/file name", "old\n" );
    run_command( [ $program, @args ], $options );
    is( read_file("$dir/file name"), "new\n", 'edits in place when only sed is available' );

    write_file( "$dir/gsed", '#!/bin/sh' . "\n" . q{printf '%s\n' "$@"} );
    chmod 0755, "$dir/gsed" or die $!;
    my $result = run_command( [ $program, @args ], $options );
    is( $result->{stdout}, join( "\n", '-i', @args, '' ), 'prefers gsed with no BSD backup argument' );
}

run_cases( { in_place_editing => \&in_place_editing } );
