use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $root = absolute_path("$FindBin::Bin/..");

sub setup {
    my ($self) = @_;
    $self->{temporary} = tempdir( 'dirtb-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    $self->{home}      = absolute_path( $self->{temporary} ) . '/home';
    make_path( "$self->{home}/code", "$self->{temporary}/cwd" );
    $self->{env} = {
        ( map { $_ => $ENV{$_} } grep { !/^GIT_/ } keys %ENV ),
        HOME                => $self->{home},
        nhooyr              => "$self->{home}/code/team",
        GIT_CONFIG_GLOBAL   => '/dev/null',
        GIT_CONFIG_NOSYSTEM => 1,
        TEST_FUNCTIONS      => "$root/fish/functions",
        TEST_COMPLETIONS    => "$root/fish/completions",
    };
}

sub git {
    my ( $self, $directory, @arguments ) = @_;
    return run_command( [ 'git', '-C', $directory, @arguments ], { env => $self->{env}, check => 1 } );
}

sub repository {
    my ( $self, $name, $file, $contents ) = @_;
    my $directory = "$self->{home}/code/$name";
    make_path($directory);
    git( $self, $directory, 'init', '--quiet' );
    write_file( "$directory/$file", $contents );
    git( $self, $directory, 'add', '--', $file );
    git( $self, $directory, '-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
        'commit', '--quiet', '-m', 'Initial content' );
    return $directory;
}

sub fish {
    my ( $self, $script ) = @_;
    return run_command(
        [ 'fish', '--no-config', '-c', <<'FISH' . $script ],
set -p fish_function_path "$TEST_FUNCTIONS"
set -p fish_complete_path "$TEST_COMPLETIONS"
function tabt
    command cat
end
FISH
        { cwd => "$self->{temporary}/cwd", env => $self->{env}, check => 1 }
    );
}

sub lists_indexed_binaries_and_restores_cwd {
    my ($self) = @_;
    repository( $self, 'solo', 'outside.bin', "outside\0binary" );
    my $solo = repository( $self, 'team/primary', 'committed.bin', "committed\0binary" );
    write_file( "$solo/staged.bin", "staged\0binary" );
    git( $self, $solo, 'add', '--', 'staged.bin' );
    write_file( "$solo/untracked.bin", "untracked\0binary" );
    repository( $self, 'team/repo with spaces', 'binary file', "nested\0binary" );
    my $clean = repository( $self, 'team/clean', 'text', "text\n" );
    write_file( "$clean/text", "unstaged\0binary" );
    my $ignored = repository( $self, 'team/ignored', 'ignored.bin', "ignored\0binary" );
    repository( $self, 'team/deeper/outside-scan', 'deep.bin', "deep\0binary" );
    $self->{env}{TEST_IGNORE} = $ignored;
    my $result = fish( $self, <<'FISH' );
not functions -q _dirtb; or exit 1
set -g dirt_ignore "$TEST_IGNORE"
set -l previous "$PWD"
dirtb
test "$PWD" = "$previous"; or exit 2
FISH
    is( $result->{stderr}, '', 'scanning has no diagnostics' );
    is(
        $result->{stdout},
        "team/primary\tcommitted.bin\nteam/primary\tstaged.bin\nteam/repo with spaces\tbinary file\n",
        'lists committed and staged binaries in matching repos, excluding ignored, clean, and deeper repos'
    );
}

sub empty_scan_and_completions {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
dirtb
complete -C 'dirtb '
FISH
    is( $result->{stdout}, '', 'an empty scan and no-argument completion produce no candidates' );
    is( $result->{stderr}, '', 'an empty repository set is valid' );
}

sub dirt_finds_changes_in_a_fresh_shell {
    my ($self) = @_;
    my $dirty = repository( $self, 'team/dirty', 'text', "tracked\n" );
    repository( $self, 'team/clean', 'text', "tracked\n" );
    write_file( "$dirty/text",      "modified\n" );
    write_file( "$dirty/untracked", "untracked\n" );
    my $result = fish( $self, 'dirt' );
    my $output = $result->{stdout} =~ s/\e\[[0-9;]*m//gr;
    is( $output, "team/dirty\t*%\n", 'dirt reports modified and untracked files without prompt setup' );
}

sub help_does_not_scan_or_format {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
function tabt
    echo 'unexpected formatting' >&2
    return 1
end
function gbins
    echo 'unexpected scan' >&2
    return 1
end
for command in dirt dirtb
    $command --help; or exit 1
    $command -h; or exit 2
    complete -C "$command --he"
end
FISH
    is( $result->{stderr}, '', 'help does not scan repositories or invoke the formatter' );
    like( $result->{stdout}, qr/^Usage: dirtb/m, 'dirtb documents its usage' );
    like( $result->{stdout}, qr/^Usage: dirt /m, 'dirt documents its usage' );
    is( scalar( () = $result->{stdout} =~ /^--help\t/gm ), 2, 'both commands complete the help option' );
}

run_cases(
    {
        lists_indexed_binaries_and_restores_cwd => \&lists_indexed_binaries_and_restores_cwd,
        empty_scan_and_completions              => \&empty_scan_and_completions,
        dirt_finds_changes_in_a_fresh_shell     => \&dirt_finds_changes_in_a_fresh_shell,
        help_does_not_scan_or_format            => \&help_does_not_scan_or_format,
    },
    \&setup
);
