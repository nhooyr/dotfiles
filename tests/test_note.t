use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $root = absolute_path("$FindBin::Bin/..");

sub opens_neovim_note_command {
    my ($self) = @_;
    $self->{temporary} = tempdir( 'note-tests-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my $temporary = $self->{temporary};
    my $bin       = "$temporary/bin";
    make_path($bin);
    write_file( "$bin/nvim", <<'SH' );
#!/bin/sh
printf '%s\n' "$@"
SH
    chmod 0755, "$bin/nvim" or die $!;

    my $config    = read_file("$root/fish/config.fish");
    my ($abbrali) = $config =~ /^(function abbrali\b.*?^end)$/ms;
    my ($note)    = $config =~ /^(abbrali note .+)$/m;
    die "Note abbreviation is missing\n" unless $abbrali && $note;

    my $result = run_command(
        [
            'fish', '--no-config', '-c',
            "set -p fish_function_path \"\$argv[1]\"\n$abbrali\n$note\nnote --help",
            '--', "$root/fish/functions"
        ],
        {
            env => {
                %ENV,
                HOME            => $temporary,
                XDG_CONFIG_HOME => "$temporary/config",
                NVIM            => '',
                PATH            => "$bin:$ENV{PATH}",
            },
        }
    );
    is( $result->{returncode}, 0,                 'note invokes Neovim' );
    is( $result->{stderr},     '',                'the alias emits no diagnostics' );
    is( $result->{stdout},     "+Note\n--help\n", 'note opens :Note and forwards help to Neovim' );
}

run_cases( { opens_neovim_note_command => \&opens_neovim_note_command } );
