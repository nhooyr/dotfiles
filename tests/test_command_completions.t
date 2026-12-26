use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $root = absolute_path("$FindBin::Bin/..");

sub setup {
    my ($self) = @_;
    $self->{temporary} = tempdir( 'command-completions-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    $self->{root}      = absolute_path( $self->{temporary} );
    make_path( "$self->{root}/directory", "$self->{root}/data" );
    write_file( "$self->{root}/identity", 'fixture' );
    $self->{env} = {
        %ENV,
        HOME             => $self->{root},
        XDG_DATA_HOME    => "$self->{root}/data",
        PATH             => "$root/bin:$ENV{PATH}",
        TEST_COMPLETIONS => "$root/fish/completions",
    };
}

sub complete {
    my ( $self, $line ) = @_;
    my %env    = ( %{ $self->{env} }, TEST_LINE => $line );
    my $result = run_command(
        [ 'fish', '--no-config', '-c', <<'FISH' ],
set -g fish_function_path "$__fish_data_dir/functions"
set -g fish_complete_path "$TEST_COMPLETIONS" "$__fish_data_dir/completions"
set -g diralis project
function __fish_complete_user_at_hosts
    printf '%s\n' test-host
end
function __ssh_history_completions
end
complete -c rg -l fixture-option -d 'Existing rg completion'
function fzfp; end
complete -C "$TEST_LINE"
FISH
        { cwd => $self->{root}, env => \%env, check => 1 }
    );
    die $result->{stderr} if length $result->{stderr};
    return $result->{stdout};
}

sub sshf_delegates_after_forwarding_arguments {
    my ($self) = @_;
    like( complete( $self, 'sshf -L ' ), qr/^0\t/m, 'source port offers automatic allocation' );
    unlike( complete( $self, 'sshf -L ' ), qr/test-host/, 'source port does not complete a host' );
    unlike( complete( $self, 'sshf -L' ),
        qr/^-L[DRh]/m, 'forwarding modes require a port instead of clustered flags' );
    like( complete( $self, 'sshf -L 8080 ' ),
        qr/^test-host\t/m, 'host completion works without an optional destination port' );
    like( complete( $self, 'sshf -R 8080 80 ' ),
        qr/^test-host\t/m, 'host completion works after the optional destination port' );
    like( complete( $self, 'sshf -D -i ' ), qr/^identity$/m, 'SSH identity option completes files' );
    unlike( complete( $self, 'sshf -D -p ' ), qr/^identity/m, 'SSH port option excludes files' );
}

sub fzfp_tracks_two_argument_alias_options {
    my ($self) = @_;
    like( complete( $self, 'fzfp --dirali ' ), qr/^\$project\t/m, 'first alias argument completes names' );
    my $directories = complete( $self, q{fzfp --dirali '$project' } );
    like(
        $directories,
        qr/^\Q$self->{root}\E\/directory\/\t/m,
        'second alias argument completes absolute directories'
    );
    unlike( $directories, qr/^\$project\t/m, 'alias names do not leak into the directory argument' );
    like( complete( $self, q{fzfp --dirali '$project' /tmp . } ),
        qr/^\$project\t/m, 'both alias arguments leave the positional global alias intact' );
    like( complete( $self, q{fzfp -- . '' } ),
        qr/^-fd\t/m, 'type operands complete after the option separator' );
    is( complete( $self, q{fzfp . '' -f } ), '', 'no file operands follow the three positionals' );
}

sub vidir_completes_flags_and_one_directory {
    my ($self) = @_;
    like( complete( $self, 'vidir --' ), qr/^--recursive\t/m, 'recursive option is available' );
    my $directories = complete( $self, 'vidir --recursive ' );
    like( $directories, qr/^directory\/\t/m, 'directory completes after scan flags' );
    unlike( $directories, qr/^identity/m, 'ordinary files are excluded' );
    is( complete( $self, 'vidir directory ' ), '', 'only one directory operand is accepted' );
}

sub wrappers_inherit_native_completions {
    my ($self) = @_;
    like( complete( $self, 'pager --line' ), qr/^--line-num-width\t/m, 'pager inherits less options' );
    like( complete( $self, 'vgrep --fixture' ),
        qr/^--fixture-option\t/m, 'vgrep inherits installed rg completions' );
}

sub airplay_completions {
    my ($self) = @_;
    my $options = complete( $self, 'airplay -' );
    like( $options, qr/^-h\t/m,     'offers short help' );
    like( $options, qr/^--help\t/m, 'offers long help' );
    is( complete( $self, 'airplay ' ),         '', 'does not suggest files' );
    is( complete( $self, 'airplay --help -' ), '', 'help takes no further options' );
}

sub airplay_arguments {
    my ($self) = @_;
    plan skip_all => 'AppleScript requires macOS' unless $^O eq 'darwin';

    # Never send Apple events to Music, even if argument handling breaks.
    my $script = read_file("$root/bin/airplay");
    $script =~ s/tell application "Music".*?end tell/return "playback"/s or die 'Cannot isolate Music';
    my $command = "$self->{root}/play music";
    write_file( $command, $script );
    chmod 0755, $command or die $!;
    for my $flag (qw(-h --help)) {
        my $result = run_command( [ $command, $flag ], { check => 1 } );
        like( $result->{stdout}, qr/^Usage: play music\b/,
            "$flag names the renamed script without playback" );
    }
    for my $args ( [], [''] ) {
        is( run_command( [ $command, @$args ], { check => 1 } )->{stdout},
            "playback\n", 'shell and Alfred invocations reach playback' );
    }
    my $invalid = run_command( [ $command, '--unknown' ] );
    isnt( $invalid->{returncode}, 0, 'unknown options fail without playback' );
    like( $invalid->{stderr}, qr/Usage: play music\b/, 'invalid arguments report usage' );
}

sub commands_show_help_without_side_effects {
    my ($self) = @_;
    my $mock   = "$self->{root}/mock";
    my $log    = "$self->{root}/clipboard-calls";
    make_path($mock);
    for my $command (qw(pbc pbcopy pbpaste oathtool mktemp)) {
        write_file( "$mock/$command", <<'SH' );
#!/bin/sh
printf '%s\n' "${0##*/}" >>"$TEST_CLIPBOARD_LOG"
SH
        chmod 0755, "$mock/$command";
    }
    my %env = (
        %{ $self->{env} },
        PATH               => "$mock:$self->{env}{PATH}",
        TEST_CLIPBOARD_LOG => $log,
    );
    for my $name (qw(nid nemail nlogin npass totp pbc dotln fmtinv hpath lscolors)) {
        my $alias = "alias-$name";
        symlink "$root/bin/$name", "$self->{root}/$alias" or die $!;
        for my $flag (qw(-h --help)) {
            my $result = run_command( [ "$self->{root}/$alias", $flag ], { env => \%env } );
            is( $result->{returncode}, 0, "$name $flag succeeds" );
            like( $result->{stdout}, qr/^Usage: \Q$alias\E\b/, "$name $flag uses the invoked name" );
        }
        like( complete( $self, "$name --he" ), qr/^--help\t/m, "$name completes the help option" );
    }
    ok( !-e $log, 'help avoids clipboard and temporary-file work' );
}

run_cases(
    {
        sshf_delegates_after_forwarding_arguments => \&sshf_delegates_after_forwarding_arguments,
        fzfp_tracks_two_argument_alias_options    => \&fzfp_tracks_two_argument_alias_options,
        vidir_completes_flags_and_one_directory   => \&vidir_completes_flags_and_one_directory,
        wrappers_inherit_native_completions       => \&wrappers_inherit_native_completions,
        airplay_completions                       => \&airplay_completions,
        airplay_arguments                         => \&airplay_arguments,
        commands_show_help_without_side_effects   => \&commands_show_help_without_side_effects,
    },
    \&setup
);
