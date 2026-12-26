use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $command = absolute_path("$FindBin::Bin/../bin/spotify-backup");
my $id      = '0123456789abcdefghijkl';
my @matches = map { sprintf 'spotify:track:%022d', $_ } 1 .. 101;

sub setup {
    my ($self) = @_;
    my $dir = $self->{temporary} = tempdir( 'spotify-remove-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    $self->{env} = {
        %ENV,
        HOME                 => $dir,
        PATH                 => "$dir:$ENV{PATH}",
        SPOTIFY_ACCESS_TOKEN => 'fixture-token',
        PLAYLIST_ID          => $id
    };
    write_file( "$dir/curl", '#!' . perl_executable() . "\n" . <<'PERL' );
use strict;
use warnings;
use JSON::PP;
my $api = 'https://api.spotify.com/v1';
my $playlist = "$api/playlists/$ENV{PLAYLIST_ID}";
my ($url, $query) = split /\?/, $ARGV[-1], 2;
my $headers = do { local $/; <STDIN> };
die 'wrong bearer' unless $headers =~ /^Authorization: Bearer fixture-token$/m;
open my $log, '+>>', 'writes' or die $!;
seek $log, 0, 0 or die $!;
my @writes = map { decode_json($_) } <$log>;
my $version = scalar @writes;
my $snapshot = "s$version";
if (grep { $_ eq 'DELETE' } @ARGV) {
    my ($data) = grep { $ARGV[$_] eq '--data-binary' } 0 .. $#ARGV;
    die 'expected JSON' unless defined $data;
    my $body = decode_json($ARGV[$data+1]);
    print {$log} encode_json($body), "\n";
    die 'wrong deletion target' unless $url eq "$playlist/items";
    die 'unsafe write retry' if grep { /^--retry/ } @ARGV;
    die 'stale snapshot' unless $body->{snapshot_id} eq $snapshot;
    die 'oversized batch' if @{$body->{items}} > 100;
    exit 22 if $ENV{FAIL_SECOND} && $version == 1;
    print encode_json({ snapshot_id => 's'.($version+1) });
    exit;
}
die 'unexpected write' if grep { /^(POST|PUT|PATCH|--data.*)$/ } @ARGV;
if ($url eq "$api/me") {
    print '{"id":"me"}';
} elsif ($url eq $playlist) {
    $snapshot = 'concurrent-edit' if $ENV{CHANGE} && -e 'scanned';
    print encode_json({ id => $ENV{PLAYLIST_ID}, name => 'Mix', owner => {id => 'me'},
        public => JSON::PP::false, snapshot_id => $snapshot });
} else {
    my $likes = $url eq "$api/me/tracks";
    die 'unexpected route' unless $likes || $url eq "$playlist/items";
    my @ids = $likes ? (1 .. 101) : (1 .. 102);
    @ids = (103) if $likes && $ENV{NO_MATCHES};
    my @tracks = map { { uri => sprintf('spotify:track:%022d', $_), type => 'track',
        name => 'Same title', artists => [{name=>'Artist'}] } } @ids;
    unless ($likes) {
        open my $mark, '>', 'scanned' or die $!;
        push @tracks, $tracks[0], { type => 'episode', uri => "spotify:episode:$ENV{PLAYLIST_ID}" }, undef;
        my %removed = map { $_->{uri} => 1 } map { @{$_->{items}} } @writes;
        @tracks = grep { !$_ || !$removed{$_->{uri}} } @tracks unless $ENV{UNCHANGED};
    }
    my ($offset) = ($query // '') =~ /offset=(\d+)/;
    $offset //= 0;
    my $limit = $likes ? 50 : 100;
    my $next = $offset + $limit;
    my $key = $likes ? 'track' : 'item';
    my $total = scalar @tracks;
    my @page = splice @tracks, $offset, $limit;
    print encode_json({ items => [ map { { $key => $_ } } @page ],
        total => $total, next => $next < $total ? "$url?offset=$next" : undef });
}
PERL
    chmod 0755, "$dir/curl" or die $!;
}

sub remove_liked {
    my ( $self, @args ) = @_;
    my $dir = $self->{temporary};
    my $result =
      run_command( [ $command, '--remove-liked-from', @args ], { cwd => $dir, env => $self->{env} } );
    my @writes = map { decode_json($_) } split /\n/, read_file("$dir/writes");
    return ( $result, \@writes );
}

sub previews_without_writing {
    my ($self) = @_;
    my ( $result, $writes ) = remove_liked( $self, "https://open.spotify.com/playlist/$id?si=shared" );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    like( $result->{stdout} . $result->{stderr}, qr/Same title/, 'preview identifies matching songs' );
    is_deeply( $writes, [], 'preview leaves the playlist untouched' );
}

sub removes_exact_matches {
    my ($self) = @_;
    my ( $result, $writes ) = remove_liked( $self, "spotify:playlist:$id", '--apply' );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my @removed = sort map { $_->{uri} } map { @{ $_->{items} } } @$writes;
    is_deeply( \@removed, \@matches,
        'removes each exact liked URI once across all pages, excluding other versions and episodes' );
}

sub leaves_unmatched_playlist_alone {
    my ($self) = @_;
    $self->{env}{NO_MATCHES} = 1;
    my ( $result, $writes ) = remove_liked( $self, $id, '--apply' );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    is_deeply( $writes, [], 'same title and artist without a matching URI never triggers removal' );
}

sub stops_after_failed_batch {
    my ($self) = @_;
    $self->{env}{FAIL_SECOND} = 1;
    my ( $result, $writes ) = remove_liked( $self, $id, '--apply' );
    isnt( $result->{returncode}, 0, 'reports partial failure' );
    is( scalar @$writes, 2, 'does not retry the failed write' );
}

sub stops_on_concurrent_edit {
    my ($self) = @_;
    $self->{env}{CHANGE} = 1;
    my ( $result, $writes ) = remove_liked( $self, $id, '--apply' );
    isnt( $result->{returncode}, 0, 'reports a playlist edit during the scan' );
    is_deeply( $writes, [], 'no removal after a concurrent edit' );
}

sub verifies_removals {
    my ($self) = @_;
    $self->{env}{UNCHANGED} = 1;
    my ( $result, $writes ) = remove_liked( $self, $id, '--apply' );
    isnt( $result->{returncode}, 0, 'reports tracks still present after an apparently successful removal' );
    is( scalar @$writes, 2, 'verification does not repeat writes' );
}

sub rejects_ambiguous_targets {
    my ($self) = @_;
    for my $args (
        ["https://open.spotify.com/track/$id"],
        [ $id, '--duplicates' ],
        [ $id, '--import', 'file.csv', '--name', 'Mix' ]
      )
    {
        my $result = run_command(
            [ $command, '--remove-liked-from', @$args, '--apply' ],
            { cwd => $self->{temporary}, env => $self->{env} }
        );
        isnt( $result->{returncode}, 0, 'rejects a non-playlist or conflicting operation' );
    }
    ok( !-e "$self->{temporary}/writes", 'invalid input does not contact Spotify' );
}

run_cases(
    {
        previews_without_writing        => \&previews_without_writing,
        removes_exact_matches           => \&removes_exact_matches,
        leaves_unmatched_playlist_alone => \&leaves_unmatched_playlist_alone,
        stops_after_failed_batch        => \&stops_after_failed_batch,
        stops_on_concurrent_edit        => \&stops_on_concurrent_edit,
        verifies_removals               => \&verifies_removals,
        rejects_ambiguous_targets       => \&rejects_ambiguous_targets,
    },
    \&setup
);
