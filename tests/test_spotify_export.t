use strict;
use warnings;
use utf8;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $command = absolute_path("$FindBin::Bin/../bin/spotify-export");
my $api     = 'https://api.spotify.com/v1';

sub setup {
    my ($self) = @_;
    my $dir = $self->{temporary} = tempdir( 'spotify-export-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    $self->{env} = { %ENV, PATH => "$dir:$ENV{PATH}", SPOTIFY_ACCESS_TOKEN => 'fixture-token' };
    delete $self->{env}{SPOTIFY_CLIENT_ID};
    write_file( "$dir/curl", '#!' . perl_executable() . "\n" . <<'PERL' );
use strict;
use warnings;
use JSON::PP;
my $url = $ARGV[-1];
$url =~ s{\Ahttps://api\.spotify\.com/v1}{} or die "unexpected URL";
my ($route, $params) = split /\?/, $url, 2;
$route .= "#$1" if ($params // '') =~ /(?:^|&)offset=(\d+)/;
open my $file, '<', 'routes.json' or die $!;
my $routes = decode_json(do { local $/; <$file> });
exists $routes->{$route} or die "unexpected Spotify request: $route\n";
exit 22 unless defined $routes->{$route};
print encode_json($routes->{$route});
PERL
    chmod 0755, "$dir/curl" or die $!;
}

sub run {
    my ( $self, @args ) = @_;
    return run_command( [ $command, @args ], { cwd => $self->{temporary}, env => $self->{env} } );
}

sub playlist {
    my ( $id, $name, $owner ) = @_;
    return { id => $id, name => $name, owner => { id => $owner, display_name => 'Same name' } };
}

sub page {
    my ( $next, @items ) = @_;
    return { items => \@items, next => defined $next ? "$api$next" : undef };
}

sub csv_rows {
    my ($csv) = @_;
    my ( @rows, @row );
    while ( $csv =~ /\G(?:"((?:[^"]|"")*)"|([^,"\r\n]*))(,|\r?\n)/gc ) {
        my ( $field, $separator ) = ( $1 // $2, $3 );
        $field =~ s/""/"/g;
        push @row, $field;
        if ( $separator ne ',' ) {
            push @rows, [@row];
            @row = ();
        }
    }
    die 'invalid CSV' if ( pos($csv) // 0 ) != length($csv) || @row;
    return @rows;
}

sub exports_owned_playlists_and_likes {
    my ($self) = @_;
    my $title  = "Été, \"live\"\nencore";
    my $track  = {
        type    => 'track',
        name    => $title,
        uri     => 'spotify:track:abc',
        artists => [ { name => 'Zoë' }, { name => 'B' } ],
        album   => { name => 'Live' }
    };
    my $local_track = { type => 'track', name => 'Demo', uri => 'spotify:local:band:demo', is_local => 1 };
    my $episode     = {
        type => 'episode',
        name => 'Pilot',
        uri  => 'spotify:episode:xyz',
        show => { name => 'Series', publisher => 'Station' }
    };
    my $date   = '2026-12-01T14:00:00Z';
    my $routes = {
        '/me'           => { id => 'me', display_name => 'Same name' },
        '/me/playlists' => page(
            '/me/playlists?offset=2',
            playlist( 'chill',  'Chill',  'spotify' ),
            playlist( 'collab', 'Shared', 'friend' )
        ),
        '/me/playlists#2' =>
          page( undef, playlist( 'mine', 'Daily Mix 1', 'me' ), playlist( 'empty', 'Empty', 'me' ) ),
        '/me/tracks'            => page( '/me/tracks?offset=1', { added_at => $date, track => $track } ),
        '/me/tracks#1'          => page( undef,                 { track    => $local_track } ),
        '/playlists/mine/items' =>
          page( '/playlists/mine/items?offset=2', { added_at => $date, item => $track }, { item => undef } ),
        '/playlists/mine/items#2' => page( undef, { item => $track }, { item => $episode } ),
        '/playlists/empty/items'  => page(undef)
    };
    write_file( "$self->{temporary}/routes.json", JSON::PP->new->ascii->encode($routes) );
    my $result = run($self);
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my ( $header, @rows ) = csv_rows( read_file("$self->{temporary}/spotify-library.csv") );
    is_deeply( $header, [qw(playlist playlist_id position added_at type title artists album uri)],
        'CSV columns' );
    my @song = ( 'track', $title, 'Zoë; B', 'Live', 'spotify:track:abc' );
    is_deeply(
        [ grep { $_->[0] eq 'Liked Songs' } @rows ],
        [
            [ 'Liked Songs', '', 1, $date, @song ],
            [ 'Liked Songs', '', 2, '',    'track', 'Demo', '', '', 'spotify:local:band:demo' ]
        ],
        'saved songs retain their dates and local tracks without catalog IDs'
    );
    is_deeply(
        [ grep { $_->[1] eq 'mine' } @rows ],
        [
            [ 'Daily Mix 1', 'mine', 1, $date, @song ],
            [ 'Daily Mix 1', 'mine', 2, ('') x 6 ],
            [ 'Daily Mix 1', 'mine', 3, '', @song ],
            [ 'Daily Mix 1', 'mine', 4, '', 'episode', 'Pilot', 'Station', 'Series', 'spotify:episode:xyz' ]
        ],
        'owned playlist keeps both occurrences and the unavailable entry in order'
    );
    is_deeply(
        [ grep { $_->[1] eq 'empty' } @rows ],
        [ [ 'Empty', 'empty', ('') x 7 ] ],
        'empty owned playlist exported'
    );
    is( scalar @rows, 7, 'no followed playlists exported' );
}

sub failed_export_preserves_previous_file {
    my ($self) = @_;
    my $routes = {
        '/me'           => { id => 'me' },
        '/me/playlists' => page(undef),
        '/me/tracks'    => page( '/me/tracks?offset=1', { track => { name => 'First' } } ),
        '/me/tracks#1'  => undef
    };
    write_file( "$self->{temporary}/routes.json", encode_json($routes) );
    my $output = "$self->{temporary}/existing.csv";
    write_file( $output, "last good export\n" );
    isnt( run( $self, $output )->{returncode}, 0, 'later page failure is reported' );
    is( read_file($output), "last good export\n", 'failed export preserves the previous file' );
}

sub help_without_auth {
    my ($self) = @_;
    delete $self->{env}{SPOTIFY_ACCESS_TOKEN};
    for my $flag ( '-h', '--help' ) {
        my $result = run( $self, $flag );
        is( $result->{returncode}, 0, "$flag succeeds" );
        like( $result->{stdout}, qr/Usage: spotify-export/, 'help includes usage' );
    }
}

run_cases(
    {
        exports_owned_playlists_and_likes     => \&exports_owned_playlists_and_likes,
        failed_export_preserves_previous_file => \&failed_export_preserves_previous_file,
        help_without_auth                     => \&help_without_auth
    },
    \&setup
);
