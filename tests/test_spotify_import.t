use strict;
use warnings;
use utf8;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $command = absolute_path("$FindBin::Bin/../bin/spotify-backup");
my $name    = 'Été revisité';
my $id      = '0123456789abcdefghijkl';
my @tracks  = map { sprintf 'spotify:track:%022d', $_ } 1 .. 100;

sub setup {
    my ($self) = @_;
    my $dir = $self->{temporary} = tempdir( 'spotify-import-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    $self->{env} = { %ENV, HOME => $dir, PATH => "$dir:$ENV{PATH}", SPOTIFY_ACCESS_TOKEN => 'fixture-token' };
    write_file( "$dir/curl", '#!' . perl_executable() . "\n" . <<'PERL' );
use strict;
use warnings;
use JSON::PP;
my $url = $ARGV[-1];
$url =~ s{\Ahttps://api\.spotify\.com/v1}{} or die "unexpected URL";
my ($data) = grep { $ARGV[$_] eq '--data-binary' } 0 .. $#ARGV;
die 'expected a JSON write' unless defined $data;
die 'unsafe write retry' if grep { /^--retry/ } @ARGV;
my $headers = do { local $/; <STDIN> };
die 'wrong bearer' unless $headers =~ /^Authorization: Bearer fixture-token$/m;
my $body = decode_json($ARGV[$data + 1]);
open my $log, '>>', 'calls' or die $!;
print {$log} JSON::PP->new->ascii->encode([$url, $body]), "\n";
exit 22 if $ENV{FAIL_URI} && grep { $_ eq $ENV{FAIL_URI} } @{ $body->{uris} // [] };
print encode_json($url eq '/me/playlists' ? { id => '0123456789abcdefghijkl' } : { snapshot_id => 'saved' });
PERL
    chmod 0755, "$dir/curl" or die $!;
}

sub run_import {
    my ( $self, $csv ) = @_;
    my $dir = $self->{temporary};
    write_file( "$dir/Old Songs.csv", $csv );
    return run_command( [ $command, '--import', 'Old Songs.csv', '--name', $name ],
        { cwd => $dir, env => $self->{env} } );
}

sub imports_in_order {
    my ($self)  = @_;
    my $episode = "spotify:episode:$id";
    my $csv     = "title,title_english,uri,album\r\n";
    $csv .= qq{"Été, ""live""\nencore",Summer,$_,Live\r\n} for @tracks;
    $csv .= ",,,\r\nDemo,,spotify:local:Artist:Album:Demo:60,Album\r\n";
    $csv .= "Pilot,,$episode,Series\r\nRepeat,,$tracks[0],Live";
    my $result = run_import( $self, $csv );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    like( $result->{stderr}, qr/skip/i, 'reports unavailable and local items' );
    my @calls = map { decode_json($_) } split /\n/, read_file("$self->{temporary}/calls");
    my ( $path, $playlist ) = @{ shift @calls };
    is( $path,             '/me/playlists', 'creates a new playlist' );
    is( $playlist->{name}, $name,           'uses the requested UTF-8 name' );
    is_deeply( $playlist->{public}, JSON::PP::false, 'explicitly private' );
    is_deeply(
        \@calls,
        [
            [ "/playlists/$id/items", { uris => \@tracks } ],
            [ "/playlists/$id/items", { uris => [ $episode, $tracks[0] ] } ],
        ],
        'appends batches of at most 100 and keeps episodes and duplicates in order'
    );
}

sub validates_before_writing {
    my ($self) = @_;
    for my $csv ( "title\nSong\n", "uri\n$tracks[0]\n\"unclosed", "uri\n$tracks[0]\nspotify:album:$id\n" ) {
        isnt( run_import( $self, $csv )->{returncode}, 0, 'rejects invalid input' );
    }
    ok( !-e "$self->{temporary}/calls", 'invalid input never creates a playlist' );
}

sub imports_empty_playlist {
    my ($self) = @_;
    my $result = run_import( $self,
        "playlist,playlist_id,position,added_at,type,title,artists,album,uri\r\nEmpty,$id,,,,,,,\r\n" );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my @calls = split /\n/, read_file("$self->{temporary}/calls");
    is( scalar @calls, 1, 'an empty backup only creates the playlist' );
}

sub partial_failure {
    my ($self) = @_;
    $self->{env}{FAIL_URI} = "spotify:episode:$id";
    my $result = run_import( $self, join( "\n", 'uri', @tracks, $self->{env}{FAIL_URI} ) );
    isnt( $result->{returncode}, 0, 'reports a failed second batch' );
    like(
        $result->{stdout} . $result->{stderr},
        qr{\Qopen.spotify.com/playlist/$id\E},
        'identifies the partially populated playlist'
    );
    my @calls = split /\n/, read_file("$self->{temporary}/calls");
    is( scalar @calls, 3, 'no retries after an ambiguous write failure' );
}

run_cases(
    {
        imports_in_order         => \&imports_in_order,
        imports_empty_playlist   => \&imports_empty_playlist,
        validates_before_writing => \&validates_before_writing,
        partial_failure          => \&partial_failure,
    },
    \&setup
);
