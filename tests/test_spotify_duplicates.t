use strict;
use warnings;
use utf8;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $command = absolute_path("$FindBin::Bin/../bin/spotify-backup");
my @uris    = map { sprintf 'spotify:track:%022d', $_ } 0 .. 11;

sub setup {
    my ($self) = @_;
    my $dir = $self->{temporary} = tempdir( 'spotify-duplicates-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    $self->{env} = { %ENV, HOME => $dir, PATH => "$dir:$ENV{PATH}", SPOTIFY_ACCESS_TOKEN => 'fixture-token' };
    write_file( "$dir/curl", '#!' . perl_executable() . "\n" . <<'PERL' );
use strict;
use warnings;
use utf8;
use JSON::PP;
my $api = 'https://api.spotify.com/v1';
my $url = $ARGV[-1];
my $headers = do { local $/; <STDIN> };
die 'wrong bearer' unless $headers =~ /^Authorization: Bearer fixture-token$/m;
die 'unexpected mutation' if grep { /^(DELETE|PUT|PATCH)$/ } @ARGV;
my ($data) = grep { $ARGV[$_] eq '--data-binary' } 0 .. $#ARGV;
if (defined $data) {
    my $body = decode_json($ARGV[$data+1]);
    open my $log, '>>', 'writes' or die $!;
    print {$log} JSON::PP->new->ascii->encode([$url, $body]), "\n";
    if ($url eq "$api/me/playlists") {
        print encode_json({ id => $body->{name} =~ /covers/i ? 'covers' : 'duplicates' });
    } elsif ($url =~ m{^\Q$api\E/playlists/(covers|duplicates)/items$}) {
        print '{"snapshot_id":"saved"}';
    } else { die "unexpected write to $url" }
    exit;
}
if ($url eq "$api/me") { print '{"id":"me"}'; exit }
die "unexpected read from $url" unless $url =~ m{^\Q$api\E/me/tracks\?};

sub song {
    my ($n, $name, $artist, $isrc) = @_;
    my $track = { name => $name, type => 'track', uri => sprintf('spotify:track:%022d', $n),
        artists => [{ name => $artist, id => $artist }] };
    $track->{external_ids}{isrc} = $isrc if defined $isrc;
    return {track => $track};
}
my $solo = song(10, 'Undercover', 'C');
my $local = song(11, 'Undercover', 'C');
$local->{track}{is_local} = 1;
my ($next, @items);
if ($ENV{NO_MATCHES}) {
    @items = ($solo, $local, {track => undef});
} elsif ($url =~ /offset=/) {
    @items = (song(2, 'Retitled', 'A', 'USAAA2400001'), song(4, "L'ÉTÉ", 'A'),
        song(6, 'Cain - Acoustic', 'A'), song(8, 'Duvet', 'B'), song(9, 'Theme - Cover', 'B'));
} else {
    @items = (song(1, 'First', 'A', 'USAAA2400001'), song(3, 'L’été', 'A'),
        song(5, 'Cain', 'A'), song(7, 'Duvet', 'A'), $solo, $local, {track => undef});
    $next = "$api/me/tracks?offset=7";
}
print encode_json({ items => \@items, next => $next });
PERL
    chmod 0755, "$dir/curl" or die $!;
}

sub scan {
    my ( $self, @args ) = @_;
    my $dir    = $self->{temporary};
    my $result = run_command( [ $command, '--duplicates', @args ], { cwd => $dir, env => $self->{env} } );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    return $result->{stdout};
}

sub preview_is_read_only {
    my ($self) = @_;
    my $preview = scan($self);
    like( $preview, qr/Retitled/,      'shows the matching recording from the second page' );
    like( $preview, qr/Theme - Cover/, 'flags a cover even without the original' );
    unlike( $preview, qr/Undercover/, 'ignores an unrelated title and its local copy' );
    ok( !-e "$self->{temporary}/writes", 'preview does not write to Spotify' );
}

sub creates_private_review_playlists {
    my ($self) = @_;
    return unless defined scan( $self, '--apply' );
    my $log = "$self->{temporary}/writes";
    ok( -s $log, 'writes review playlists when requested' ) or return;
    my ( @names, %added );
    for my $line ( split /\n/, read_file($log) ) {
        my ( $url, $body ) = @{ decode_json($line) };
        if ( $url =~ m{/me/playlists$} ) {
            is_deeply( $body->{public}, JSON::PP::false, 'review playlist is private' );
            push @names, $body->{name};
        }
        elsif ( $url =~ m{/playlists/(\w+)/items$} ) {
            push @{ $added{$1} }, @{ $body->{uris} };
        }
    }
    is_deeply(
        [ sort @names ],
        [ 'Liked Songs - Possible Covers', 'Liked Songs - Possible Duplicates' ],
        'creates separate review playlists'
    );
    is_deeply(
        [ sort @{ $added{duplicates} } ],
        [ @uris[ 1 .. 6 ] ],
        'matches recording codes, normalized titles and acoustic versions'
    );
    my %positions;
    @positions{ @{ $added{duplicates} } } = 0 .. $#{ $added{duplicates} };
    is( abs( $positions{ $uris[1] } - $positions{ $uris[2] } ), 1, 'keeps copies together across pages' );
    is_deeply(
        [ sort @{ $added{covers} } ],
        [ @uris[ 7 .. 9 ] ],
        'includes both artists with a shared title and an explicitly marked cover'
    );
}

sub no_matches {
    my ($self) = @_;
    $self->{env}{NO_MATCHES} = 1;
    scan( $self, '--apply' );
    ok( !-e "$self->{temporary}/writes", 'no empty review playlists' );
}

run_cases(
    {
        preview_is_read_only             => \&preview_is_read_only,
        creates_private_review_playlists => \&creates_private_review_playlists,
        no_matches                       => \&no_matches,
    },
    \&setup
);
