use strict;
use warnings;
use utf8;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $command = absolute_path("$FindBin::Bin/../bin/spotify-backup");
my $api     = 'https://api.spotify.com/v1';

sub setup {
    my ($self) = @_;
    my $dir = $self->{temporary} = tempdir( 'spotify-backup-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    $self->{env} = { %ENV, HOME => $dir, PATH => "$dir:$ENV{PATH}", SPOTIFY_ACCESS_TOKEN => 'fixture-token' };
    delete @{ $self->{env} }{qw(SPOTIFY_CLIENT_ID XDG_STATE_HOME)};
    write_file( "$dir/curl", '#!' . perl_executable() . "\n" . <<'PERL' );
use strict;
use warnings;
use JSON::PP;
my $url = $ARGV[-1];
open my $file, '<', 'routes.json' or die $!;
my $routes = decode_json(do { local $/; <$file> });
if (grep { $_ eq '--output' } @ARGV) {
    die 'private header sent to image host' if grep { /--header|fixture-token/ } @ARGV;
    open my $log, '>>', 'downloads' or die $!;
    my ($output, $failed);
    while (@ARGV) {
        my $arg = shift;
        if ($arg eq '--output') { $output = shift; next }
        next unless $arg eq '--url';
        my $image = shift;
        print {$log} "$image\n";
        my $bytes = $routes->{$image};
        unless (defined $bytes) { $failed = 1; next }
        open my $out, '>:raw', $output or die $!;
        print {$out} $bytes;
    }
    exit($failed ? 22 : 0);
}
my $input = do { local $/; <STDIN> };
my $route;
if ($url eq 'https://accounts.spotify.com/api/token') {
    my %form = map { split /=/, $_, 2 } split /&/, $input;
    die 'expected cached grant' unless $form{grant_type} eq 'refresh_token' && $form{client_id} eq 'fixture-app';
    $route = "/token/$form{refresh_token}";
} else {
    die 'wrong bearer' unless $input eq 'Authorization: Bearer '.($routes->{bearer} // 'fixture-token')."\n";
    $url =~ s{\Ahttps://api\.spotify\.com/v1}{} or die "unexpected URL";
    my ($path, $params) = split /\?/, $url, 2;
    $route = $path;
    $route .= "#$1" if ($params // '') =~ /(?:^|&)offset=(\d+)/;
}
exists $routes->{$route} or die "unexpected Spotify request: $route\n";
exit 7 if !defined $routes->{$route} && $route =~ m{^/token/};
exit 22 unless defined $routes->{$route};
print encode_json($routes->{$route});
PERL
    write_file( "$dir/open", "#!/bin/sh\ntouch browser-opened\nexit 1\n" );
    chmod 0755, "$dir/curl", "$dir/open" or die $!;
}

sub run {
    my ( $self, @args ) = @_;
    return run_command( [ $command, @args ], { cwd => $self->{temporary}, env => $self->{env} } );
}

sub playlist {
    my ( $id, $name, $owner ) = @_;
    return {
        id          => $id,
        name        => $name,
        snapshot_id => "snapshot-$id",
        owner       => { id => $owner, display_name => 'Same name' }
    };
}

sub page {
    my ( $next, @items ) = @_;
    return { items => \@items, next => defined $next ? "$api$next" : undef };
}

sub export_with_routes {
    my ( $self, $routes, @args ) = @_;
    my %metadata = map { ( "/playlists/$_->{id}" => $_ ) }
      map { @{ $routes->{$_}{items} } } grep { /^\/me\/playlists(?:#\d+)?$/ } keys %$routes;
    write_file( "$self->{temporary}/routes.json", JSON::PP->new->ascii->encode( { %metadata, %$routes } ) );
    return run( $self, @args );
}

sub entry {
    my ( $name, $key ) = @_;
    return {
        added_at           => '2026-12-01T14:00:00Z',
        ( $key // 'item' ) => { type => 'track', name => $name, uri => "spotify:track:$name" }
    };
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

sub exported_rows {
    my ($path) = @_;
    my ( $header, @rows ) = csv_rows( read_file($path) );
    is_deeply( $header, [qw(playlist playlist_id position added_at type title artists album uri)],
        'CSV columns' );
    return \@rows;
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
        '/me/playlists#2' => page(
            undef,
            playlist( 'mine',  'Daily Mix 1', 'me' ),
            playlist( 'empty', 'Daily Mix 1', 'me' ),
            playlist( 'slash', 'Trip/Hop',    'me' )
        ),
        '/me/tracks'            => page( '/me/tracks?offset=1', { added_at => $date, track => $track } ),
        '/me/tracks#1'          => page( undef,                 { track    => $local_track } ),
        '/playlists/mine/items' =>
          page( '/playlists/mine/items?offset=2', { added_at => $date, item => $track }, { item => undef } ),
        '/playlists/mine/items#2' => page( undef, { item => $track }, { item => $episode } ),
        '/playlists/empty/items'  => page(undef),
        '/playlists/slash/items'  => page(undef)
    };
    $routes->{$_}{total} = 2 for '/me/tracks', '/me/tracks#1';
    my $result = export_with_routes( $self, $routes );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my $directory = "$self->{temporary}/spotify-library";
    opendir my $files, $directory or die $!;
    is_deeply(
        [ sort grep { /\.csv\z/ } readdir($files) ],
        [ 'Daily Mix 1 [empty].csv', 'Daily Mix 1 [mine].csv', 'Liked Songs.csv', 'Trip_Hop [slash].csv' ],
        'one CSV per owned playlist, including identical names, and one for Liked Songs'
    );
    closedir $files;
    my @song = ( 'track', $title, 'Zoë; B', 'Live', 'spotify:track:abc' );
    is_deeply(
        exported_rows("$directory/Liked Songs.csv"),
        [
            [ 'Liked Songs', '', 1, $date, @song ],
            [ 'Liked Songs', '', 2, '',    'track', 'Demo', '', '', 'spotify:local:band:demo' ]
        ],
        'saved songs retain their dates and local tracks without catalog IDs'
    );
    is_deeply(
        exported_rows("$directory/Daily Mix 1 [mine].csv"),
        [
            [ 'Daily Mix 1', 'mine', 1, $date, @song ],
            [ 'Daily Mix 1', 'mine', 2, ('') x 6 ],
            [ 'Daily Mix 1', 'mine', 3, '', @song ],
            [ 'Daily Mix 1', 'mine', 4, '', 'episode', 'Pilot', 'Station', 'Series', 'spotify:episode:xyz' ]
        ],
        'owned playlist keeps both occurrences and the unavailable entry in order'
    );
    is_deeply(
        exported_rows("$directory/Daily Mix 1 [empty].csv"),
        [ [ 'Daily Mix 1', 'empty', ('') x 7 ] ],
        'empty owned playlist exported'
    );
    is_deeply(
        exported_rows("$directory/Trip_Hop [slash].csv"),
        [ [ 'Trip/Hop', 'slash', ('') x 7 ] ],
        'CSV retains the original playlist name'
    );
}

sub gallery {
    my ($dir)  = @_;
    my $html   = read_file("$dir/index.html");
    my ($data) = $html =~ m{<script id="archive" type="application/json">(.*?)</script>}s;
    return JSON::PP->new->decode($data);
}

sub archives_shared_artwork {
    my ($self)  = @_;
    my $dir     = "$self->{temporary}/spotify-library";
    my $cover   = 'https://i.scdn.co/image/album';
    my $podcast = 'https://image-cdn-ak.spotifycdn.com/image/podcast';
    my $song    = entry( 'Song', 'track' )->{track};
    $song->{album} = { name => 'Été </script>', images => [ { url => $cover } ] };
    my $episode = {
        type   => 'episode',
        uri    => 'spotify:episode:Pilot',
        name   => 'Episode',
        images => [ { url => $podcast } ],
        show   => { name => 'Series' }
    };
    my $routes = {
        '/me'                  => { id                                            => 'me' },
        '/me/tracks'           => { %{ page( undef, { track => $song } ) }, total => 1 },
        '/me/playlists'        => page( undef, playlist( 'mix', 'Mix', 'me' ) ),
        '/playlists/mix/items' =>
          page( '/playlists/mix/items?offset=2', { item => $song }, { item => undef } ),
        '/playlists/mix/items#2' => page( undef, { item => $episode }, { item => $song } ),
        $cover                   => "\xff\xd8\xffalbum",
        $podcast                 => "\x89PNG\r\n\x1a\npodcast",
    };
    my $result = export_with_routes( $self, $routes );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my ( $likes, $mix ) = @{ gallery($dir) };
    my $shared = $likes->{groups}[0];
    is( $shared->{songs}[0]{album}, 'Été </script>', 'album name round-trips inside the HTML data block' );
    my ($album) = grep { $_->{file} eq $shared->{file} } @{ $mix->{groups} };
    is_deeply(
        [ map { $_->{p} } @{ $album->{songs} } ],
        [ 1, 4 ],
        'shared cover retains both original positions'
    );
    my ($show) = grep { $_->{file} ne $shared->{file} } @{ $mix->{groups} };
    is( $show->{songs}[0]{type}, 'episode', 'episode artwork is available in the playlist' );
    ok( -s "$dir/Covers/$_->{file}", 'gallery image exists locally' ) for ( $album, $show );

    my $log = "$self->{temporary}/downloads";
    is_deeply(
        [ sort split /\n/, read_file($log) ],
        [ sort ( $cover, $podcast ) ],
        'downloads each cover once'
    );
    delete @$routes{ '/playlists/mix/items', '/playlists/mix/items#2' };
    unlink "$dir/index.html"           or die $!;
    unlink "$dir/Covers/$show->{file}" or die $!;
    $result = export_with_routes( $self, $routes );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    ok(
        -s "$dir/index.html" && -s "$dir/Covers/$show->{file}",
        'rebuilds gallery and missing cover from cache'
    );
    my @calls = split /\n/, read_file($log);
    is_deeply( [ @calls[ 2 .. $#calls ] ], [$podcast], 'does not fetch archived covers again' );
}

sub retries_failed_artwork {
    my ($self) = @_;
    my $dir    = "$self->{temporary}/spotify-library";
    my $cover  = 'https://i.scdn.co/image/album';
    my $item   = entry( 'Song', 'track' );
    $item->{track}{album}{images} = [ { url => $cover } ];
    my $routes = {
        '/me'           => { id                               => 'me' },
        '/me/tracks'    => { %{ page( undef, $item ) }, total => 1 },
        '/me/playlists' => page(undef),
        $cover          => '<html>Error</html>',
    };
    isnt( export_with_routes( $self, $routes )->{returncode}, 0, 'an invalid image is reported' );
    is( exported_rows("$dir/Liked Songs.csv")->[0][5], 'Song', 'a download failure leaves a complete CSV' );
    is_deeply( gallery($dir)->[0]{groups}, [], 'no broken image link' );
    $routes->{$cover} = "\xff\xd8\xffalbum";
    my $result = export_with_routes( $self, $routes );
    is( $result->{returncode},                  0, $result->{stderr} ) or return;
    is( scalar @{ gallery($dir)->[0]{groups} }, 1, 'rerun repairs the missing image' );
}

sub gallery_from_saved_csv {
    my ($self) = @_;
    delete $self->{env}{SPOTIFY_ACCESS_TOKEN};
    my $dir = "$self->{temporary}/archive";
    make_path($dir);
    my $file    = "$dir/Liked Songs.csv";
    my $track   = '0123456789abcdefghijkl';
    my $episode = 'abcdefghijkl0123456789';
    my $csv =
        "playlist,playlist_id,position,added_at,type,title,title_english,artists,album,uri\r\n"
      . qq{Liked Songs,,1,,track,"Été, ""live""\nencore",Summer,Zoë,Live,spotify:track:$track\r\n}
      . "Liked Songs,,2,,,,,,,\r\n"
      . "Liked Songs,,3,,track,Demo,,Band,,spotify:local:Band::Demo:60\r\n"
      . "Liked Songs,,4,,episode,Pilot,,Station,Series,spotify:episode:$episode\r\n"
      . "Liked Songs,,5,,track,Repeat,,Zoë,Live,spotify:track:$track\r\n";
    write_file( $file, $csv );
    my @args     = ( '--gallery', $file, $dir );
    my $base     = 'https://open.spotify.com/oembed?url=https%3A%2F%2Fopen.spotify.com%2F';
    my $song_url = $base . "track%2F$track";
    my $show_url = $base . "episode%2F$episode";
    my $cover    = 'https://i.scdn.co/image/album';
    my $podcast  = 'https://image-cdn-ak.spotifycdn.com/image/podcast';
    my $routes   = {
        $song_url => encode_json( { thumbnail_url => $cover } ),
        $cover    => "\xff\xd8\xffalbum",
        $podcast  => "\xff\xd8\xffpodcast",
    };
    isnt( export_with_routes( $self, $routes, @args )->{returncode}, 0, 'reports missing episode lookup' );
    is( read_file($file), $csv, 'a failed lookup preserves the source CSV' );
    $routes->{$show_url} = encode_json( { thumbnail_url => $podcast } );
    my $result = export_with_routes( $self, $routes, @args );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my ($likes) = @{ gallery($dir) };
    my @songs = sort { $a->{p} <=> $b->{p} } map { @{ $_->{songs} } } @{ $likes->{groups} };
    is_deeply(
        [ map { [ $_->{p}, $_->{id} ] } @songs ],
        [ [ 1, $track ], [ 4, $episode ], [ 5, $track ] ],
        'skips unavailable and local items without renumbering or losing duplicates'
    );
    is( $songs[0]{title}, "Été, \"live\"\nencore", 'uses the original multiline title from the saved CSV' );
    ok( -s "$dir/Covers/$_->{file}", 'saved playlist has local artwork' ) for @{ $likes->{groups} };
    unlink "$dir/index.html" or die $!;
    $result = export_with_routes( $self, {}, @args );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    ok( -s "$dir/index.html", 'rebuilds the gallery offline' );
    is_deeply(
        [ sort split /\n/, read_file("$self->{temporary}/downloads") ],
        [ sort ( $song_url, $show_url, $show_url, $cover, $podcast ) ],
        'only the failed lookup is repeated'
    );
    is( read_file($file), $csv, 'generating beside Liked Songs.csv never replaces it' );
    ok( !-e "$self->{temporary}/browser-opened", 'the gallery needs no sign-in' );
}

sub rejects_malformed_gallery_csv {
    my ($self) = @_;
    my $dir = $self->{temporary};
    write_file( "$dir/source.csv",
            "playlist,playlist_id,position,added_at,type,title,artists,album,uri\n"
          . "Old,,1,,track,Song,Band,Record,spotify:track:0123456789abcdefghijkl\n"
          . "Old,,2,,track,\"unfinished" );
    my $result = export_with_routes( $self, {}, '--gallery', 'source.csv', 'gallery' );
    isnt( $result->{returncode}, 0, 'rejects a broken CSV' );
    ok( !-e "$dir/downloads", 'checks the entire CSV before looking up any artwork' );
}

sub keeps_csv_gallery_separate {
    my ($self) = @_;
    my $dir    = $self->{temporary};
    my $routes = {
        '/me'           => { id                      => 'me' },
        '/me/tracks'    => { %{ page(undef) }, total => 0 },
        '/me/playlists' => page(undef),
    };
    my $result = export_with_routes( $self, $routes, 'live' );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my @args = ( '--gallery', 'live/Liked Songs.csv' );
    $result = export_with_routes( $self, {}, @args, 'saved' );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my $live  = read_file("$dir/live/index.html");
    my $saved = read_file("$dir/saved/index.html");
    isnt( export_with_routes( $self, $routes, @args, 'live' )->{returncode}, 0, 'protects the live gallery' );
    isnt( export_with_routes( $self, $routes, 'saved' )->{returncode}, 0, 'protects the saved gallery' );
    is( read_file("$dir/live/index.html"),  $live,  'the live gallery is unchanged' );
    is( read_file("$dir/saved/index.html"), $saved, 'the saved gallery is unchanged' );
    ok( !-e "$dir/saved/Liked Songs.csv", 'the saved gallery never starts a library export' );
}

sub preserves_unrelated_index {
    my ($self) = @_;
    my $dir = "$self->{temporary}/backup";
    make_path($dir);
    write_file( "$dir/index.html", 'Personal website' );
    my $routes = {
        '/me'           => { id                      => 'me' },
        '/me/tracks'    => { %{ page(undef) }, total => 0 },
        '/me/playlists' => page(undef),
    };
    isnt( export_with_routes( $self, $routes, $dir )->{returncode}, 0, 'reports an existing unrelated page' );
    is( read_file("$dir/index.html"), 'Personal website', 'preserves unrelated content' );
}

sub interrupted_playlist {
    my ($self)      = @_;
    my $finished    = playlist( 'aaa', 'A Finished',    'me' );
    my $interrupted = playlist( 'zzz', 'Z Interrupted', 'me' );
    my $routes      = {
        '/me'                  => { id => 'me' },
        '/me/playlists'        => page( undef, $finished, $interrupted ),
        '/me/tracks'           => { %{ page(undef) }, total => 0 },
        '/playlists/aaa/items' => page( undef, entry('Done') ),
        '/playlists/zzz/items' => page( undef, entry('Previous') )
    };
    my $output = "$self->{temporary}/backup";
    my $path   = "$output/Z Interrupted [zzz].csv";
    my $result = export_with_routes( $self, $routes, $output );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my $previous = read_file($path);
    $interrupted->{snapshot_id}         = 'second-version';
    $routes->{'/playlists/zzz/items'}   = page( '/playlists/zzz/items?offset=1', entry('First') );
    $routes->{'/playlists/zzz/items#1'} = undef;
    isnt( export_with_routes( $self, $routes, $output )->{returncode}, 0, 'failure fetching second page' );
    is( read_file($path), $previous, 'previous complete CSV survives a failed refresh' );
    is( exported_rows("$output/A Finished [aaa].csv")->[0][5], 'Done', 'completed playlist is available' );
    delete $routes->{'/playlists/aaa/items'};
    return ( $routes, $interrupted, $output, $path );
}

sub resumes_playlist_after_page_failure {
    my ($self) = @_;
    my ( $routes, undef, $output, $path ) = interrupted_playlist($self);
    return unless $routes;
    delete $routes->{'/playlists/zzz/items'};
    $routes->{'/playlists/zzz/items#1'} = page( undef, entry('Second') );
    my $result = export_with_routes( $self, $routes, $output );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    is_deeply(
        [ map { [ @$_[ 2, 5 ] ] } @{ exported_rows($path) } ],
        [ [ 1, 'First' ], [ 2, 'Second' ] ],
        'resumes at the failed page without refetching completed playlist contents or duplicating a row'
    );
}

sub restarts_changed_playlist_before_resuming {
    my ($self) = @_;
    my ( $routes, $interrupted, $output, $path ) = interrupted_playlist($self);
    return unless $routes;
    $interrupted->{snapshot_id}       = 'third-version';
    $routes->{'/playlists/zzz/items'} = page( undef, entry('New') );
    delete $routes->{'/playlists/zzz/items#1'};
    my $result = export_with_routes( $self, $routes, $output );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    is_deeply(
        [ map { [ @$_[ 2, 5 ] ] } @{ exported_rows($path) } ],
        [ [ 1, 'New' ] ],
        'changed snapshot restarts that playlist and discards the stale partial CSV'
    );
}

sub resumes_liked_songs_after_page_failure {
    my ($self) = @_;
    my $routes = {
        '/me'           => { id => 'me' },
        '/me/playlists' => page(undef),
        '/me/tracks'    => page( '/me/tracks?offset=1', entry( 'First',  'track' ) ),
        '/me/tracks#1'  => page( '/me/tracks?offset=2', entry( 'Second', 'track' ) ),
        '/me/tracks#2'  => undef
    };
    $routes->{$_}{total} = 3 for '/me/tracks', '/me/tracks#1';
    isnt( export_with_routes( $self, $routes )->{returncode}, 0, 'failure after two Liked Songs pages' );
    delete $routes->{'/me/tracks#1'};
    $routes->{'/me/tracks#2'} = { %{ page( undef, entry( 'Third', 'track' ) ) }, total => 3 };
    my $result = export_with_routes( $self, $routes );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my $rows = exported_rows("$self->{temporary}/spotify-library/Liked Songs.csv");
    is_deeply(
        [ map { [ @$_[ 2, 5 ] ] } @$rows ],
        [ [ 1, 'First' ], [ 2, 'Second' ], [ 3, 'Third' ] ],
        'Liked Songs continues from the missing page'
    );
}

sub rejects_a_playlist_changed_during_download {
    my ($self) = @_;
    my ( $routes, $playlist, $output, $path ) = interrupted_playlist($self);
    return unless $routes;
    my $previous = read_file($path);
    $routes->{'/playlists/zzz/items#1'} = page( undef, entry('Mixed') );
    $routes->{'/playlists/zzz'}         = { %$playlist, snapshot_id => 'changed-during-download' };
    my $result = export_with_routes( $self, $routes, $output );
    isnt( $result->{returncode}, 0,
        'download fails when the final Spotify snapshot differs from the listing' );
    is( read_file($path), $previous, 'mixed-version rows never become the published CSV' );

    $playlist->{snapshot_id}            = 'changed-during-download';
    $routes->{'/playlists/zzz/items'}   = page( '/playlists/zzz/items?offset=1', entry('Clean') );
    $routes->{'/playlists/zzz/items#1'} = page( undef,                           entry('Second') );
    $result                             = export_with_routes( $self, $routes, $output );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    is_deeply(
        [ map { $_->[5] } @{ exported_rows($path) } ],
        [ 'Clean', 'Second' ],
        'new snapshot replaces only the changed playlist using consistent rows'
    );
}

sub help_without_auth {
    my ($self) = @_;
    delete $self->{env}{SPOTIFY_ACCESS_TOKEN};
    for my $flag ( '-h', '--help' ) {
        my $result = run( $self, $flag );
        is( $result->{returncode}, 0, "$flag succeeds" );
        like( $result->{stdout}, qr/Usage: spotify-backup/, 'help includes usage' );
    }
}

sub reuses_and_rotates_saved_sign_in {
    my ($self) = @_;
    delete $self->{env}{SPOTIFY_ACCESS_TOKEN};
    my $cache = "$self->{temporary}/.local/state/spotify-export";
    make_path($cache);
    my $file = "$cache/credentials.json";
    write_file( $file, encode_json( { client_id => 'fixture-app', refresh_token => 'original' } ) );
    my $routes = {
        '/me'             => { id => 'me' },
        '/me/playlists'   => page(undef),
        '/me/tracks'      => { %{ page(undef) }, total => 0 },
        bearer            => 'access-one',
        '/token/original' => { access_token => 'access-one', expires_in => 3600, refresh_token => 'rotated' }
    };
    my $result = export_with_routes( $self, $routes );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my $expected = { client_id => 'fixture-app', refresh_token => 'rotated' };
    is_deeply( decode_json( read_file($file) ),
        $expected, 'rotation writes only the client ID and refresh token' );
    is( ( stat($file) )[2] & 0777, 0600, 'saved sign-in is private' );

    delete $routes->{'/token/original'};
    $routes->{'/token/rotated'} = { access_token => 'access-two', expires_in => 3600 };
    $routes->{bearer}           = 'access-two';
    $result                     = export_with_routes( $self, $routes );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    is_deeply( decode_json( read_file($file) ),
        $expected, 'refresh without rotation retains the saved grant' );

    $routes->{'/token/rotated'} = undef;
    isnt( export_with_routes( $self, $routes )->{returncode}, 0, 'transient refresh failure is reported' );
    is_deeply( decode_json( read_file($file) ), $expected, 'transient failure preserves the saved sign-in' );
    ok( !-e "$self->{temporary}/browser-opened", 'a transient failure does not start a browser sign-in' );

    $self->{env}{XDG_STATE_HOME} = "$self->{temporary}/custom-state";
    my $custom = "$self->{env}{XDG_STATE_HOME}/spotify-export";
    make_path($custom);
    write_file( "$custom/credentials.json", encode_json( { %$expected, refresh_token => 'custom' } ) );
    $routes->{'/token/custom'} = { access_token => 'access-two', expires_in => 3600 };
    $result = export_with_routes( $self, $routes );
    is( $result->{returncode}, 0, 'refresh uses the credentials in XDG_STATE_HOME' )
      or diag( $result->{stderr} );
}

sub external_token_bypasses_saved_sign_in {
    my ($self) = @_;
    my $cache = "$self->{temporary}/.local/state/spotify-export";
    make_path($cache);
    my $file = "$cache/credentials.json";
    write_file( $file, 'unreadable as JSON' );
    my $routes = {
        '/me'           => { id => 'me' },
        '/me/playlists' => page(undef),
        '/me/tracks'    => { %{ page(undef) }, total => 0 }
    };
    my $result = export_with_routes( $self, $routes );
    is( $result->{returncode}, 0,                    $result->{stderr} );
    is( read_file($file),      'unreadable as JSON', 'explicit token bypasses persistent credentials' );
}

sub refuses_another_spotify_account {
    my ($self) = @_;
    my $routes = {
        '/me'           => { id => 'first-account' },
        '/me/playlists' => page(undef),
        '/me/tracks'    => { %{ page( undef, entry( 'First', 'track' ) ) }, total => 1 }
    };
    my $result = export_with_routes( $self, $routes );
    is( $result->{returncode}, 0, $result->{stderr} ) or return;
    my $path     = "$self->{temporary}/spotify-library/Liked Songs.csv";
    my $previous = read_file($path);
    $routes->{'/me'}{id}    = 'other-account';
    $routes->{'/me/tracks'} = { %{ page( undef, entry( 'Other', 'track' ) ) }, total => 1 };
    $result                 = export_with_routes( $self, $routes );
    isnt( $result->{returncode}, 0, 'cannot reuse the output folder of another account' );
    like( $result->{stderr}, qr/account/i, 'reports the account mismatch' );
    is( read_file($path), $previous, 'Liked Songs from the previous account preserved' );
}

run_cases(
    {
        exports_owned_playlists_and_likes          => \&exports_owned_playlists_and_likes,
        archives_shared_artwork                    => \&archives_shared_artwork,
        retries_failed_artwork                     => \&retries_failed_artwork,
        gallery_from_saved_csv                     => \&gallery_from_saved_csv,
        rejects_malformed_gallery_csv              => \&rejects_malformed_gallery_csv,
        keeps_csv_gallery_separate                 => \&keeps_csv_gallery_separate,
        preserves_unrelated_index                  => \&preserves_unrelated_index,
        resumes_playlist_after_page_failure        => \&resumes_playlist_after_page_failure,
        restarts_changed_playlist_before_resuming  => \&restarts_changed_playlist_before_resuming,
        rejects_a_playlist_changed_during_download => \&rejects_a_playlist_changed_during_download,
        resumes_liked_songs_after_page_failure     => \&resumes_liked_songs_after_page_failure,
        refuses_another_spotify_account            => \&refuses_another_spotify_account,
        help_without_auth                          => \&help_without_auth,
        reuses_and_rotates_saved_sign_in           => \&reuses_and_rotates_saved_sign_in,
        external_token_bypasses_saved_sign_in      => \&external_token_bypasses_saved_sign_in
    },
    \&setup
);
