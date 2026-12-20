use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $root = absolute_path("$FindBin::Bin/..");

sub fresh_environment {
    my $temp = tempdir( 'fish-startup-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my $brew = "$temp/homebrew";
    make_path( "$temp/home", "$brew/bin", "$brew/sbin" );
    my $config = read_file("$root/fish/config.fish");
    $config =~ s{\Q/opt/homebrew\E}{$brew}g;
    write_file( "$temp/config.fish", $config );

    for my $command (qw(brew tabs)) {
        write_file( "$brew/bin/$command", <<'SH' );
#!/bin/sh
printf '%s\n' "$0" >> "$TEST_CALLS"
exit 99
SH
        chmod 0755, "$brew/bin/$command" or die $!;
    }
    my $env = {
        %ENV,
        HOME            => "$temp/home",
        PATH            => "$brew/bin:$ENV{PATH}",
        TMPDIR          => $temp,
        XDG_CONFIG_HOME => "$temp/config",
        XDG_DATA_HOME   => "$temp/data",
        TEST_CALLS      => "$temp/calls",
        TERM            => 'dumb',
    };
    my $script = <<'FISH';
source ./config.fish; or exit "$status"
source ./config.fish; or exit "$status"
command printenv PATH
FISH
    my $result =
      run_command( [ 'fish', '--no-config', '-c', $script ], { cwd => $temp, env => $env, check => 1 } );
    is( $result->{stderr}, '', 'startup has no diagnostics' );
    ok( !-e $env->{TEST_CALLS}, 'startup does not invoke brew or tabs' );
    my @path = grep { $_ eq "$brew/bin" || $_ eq "$brew/sbin" } split /:/, trim( $result->{stdout} );
    is_deeply(
        \@path,
        [ "$brew/bin", "$brew/sbin" ],
        'reloading keeps Homebrew paths in order without duplicates'
    );
}

run_cases( { fresh_environment => \&fresh_environment } );
