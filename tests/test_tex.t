use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $source = absolute_path("$FindBin::Bin/../fish/functions/tex.fish");

sub setup {
    my ($self) = @_;
    $self->{temporary} = tempdir( 'tex-tests-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_file( "$self->{temporary}/-main.tex", '' );
}

sub run_tex {
    my ( $self, $status ) = @_;
    return run_command(
        [ 'fish', '--no-config', '-c', <<'FISH', '--', $source, $status ],
source "$argv[1]"
set -g watcher_status "$argv[2]"
function cdc
    cd -- "$argv[1]"; or return
    $argv[2..]
end
function latexmk
    printf '%s\n' $argv
end
function fswatch
    return "$watcher_status"
end
tex -main.tex
FISH
        { cwd => $self->{temporary} }
    );
}

sub leading_dash_is_a_filename {
    my ($self) = @_;
    my $result = run_tex( $self, 0 );
    is( $result->{returncode}, 0,  'watching succeeds' );
    is( $result->{stderr},     '', 'the filename is not parsed as an option' );
    like( $result->{stdout}, qr{^\./-main\.tex$}m, 'latexmk receives an explicitly relative filename' );
}

sub watcher_status_is_preserved {
    my ($self) = @_;
    for my $status ( 23, 130 ) {
        my $result = run_tex( $self, $status );
        is( $result->{returncode}, $status, 'watcher failures and interrupts are returned' );
    }
}

sub changes_are_deduplicated_per_batch {
    my ($self) = @_;
    my $result = run_command(
        [ 'fish', '--no-config', '-c', <<'FISH', '--', $source ],
source "$argv[1]"
set -g last_path chapter.tex
function cdc
end
function fswatch
    printf '%s\0' "$argv[-1]/chapter.tex" "$argv[-1]/chapter.tex" '' "$argv[-1]/chapter.tex" ''
end
tex -main.tex; or exit "$status"
test "$last_path" = chapter.tex
FISH
        { cwd => $self->{temporary} }
    );
    is( $result->{returncode}, 0, 'watching preserves the global last_path' );
    my @changes = $result->{stdout} =~ /chapter\.tex/g;
    is( scalar @changes, 2, 'the same file is displayed once per batch' );
}

run_cases(
    {
        leading_dash_is_a_filename         => \&leading_dash_is_a_filename,
        watcher_status_is_preserved        => \&watcher_status_is_preserved,
        changes_are_deduplicated_per_batch => \&changes_are_deduplicated_per_batch,
    },
    \&setup
);
