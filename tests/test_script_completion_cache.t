use strict;
use warnings;
use utf8;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;
use JSON::PP    ();
use Time::HiRes qw(time sleep utime);

my $root = absolute_path("$FindBin::Bin/..");

sub setup {
    my ($self) = @_;
    $self->{temporary} = tempdir( 'script-flags-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    $self->{script}    = "$self->{temporary}/tool";
    $self->{env} = { %ENV, HOME => "$self->{temporary}/home", PROBE_COUNT => "$self->{temporary}/count" };

    # Exercise caching and child cleanup with a fixture that can record execution.
    my $sandbox = "$self->{temporary}/sandbox-exec";
    script( $sandbox, <<'PERL' );
my ($option, $profile, $target, $help) = @ARGV;
die 'invalid sandbox invocation' unless @ARGV == 4 && $option eq '-p' && $profile =~ /\(deny default\)/;
exec {$target} $target, $help or die $!;
PERL
    my $compgen = read_file("$root/fish/compgen.pl");
    $compgen =~ s{(/usr/bin/sandbox-exec)}{$sandbox} or die 'sandbox executable not found in compgen';
    $self->{compgen} = "$self->{temporary}/compgen.pl";
    write_file( $self->{compgen}, $compgen );
    chmod 0755, $self->{compgen} or die $!;
}

sub script {
    my ( $path, $body ) = @_;
    make_path( dirname($path) );
    write_file( $path, '#!' . perl_executable() . "\n" . $body );
    chmod 0755, $path or die $!;
}

sub complete {
    my ( $self, $path ) = @_;
    return run_command( [ $self->{compgen}, $path // $self->{script} ],
        { env => $self->{env}, input => 'not passed to the script' } );
}

sub caches_flags_and_uses_no_stdin {
    my ($self) = @_;
    script( $self->{script}, <<'PERL' );
die 'unexpected arguments' unless @ARGV == 1 && $ARGV[0] eq '--help';
die 'stdin was inherited' if read(STDIN, my $input, 1);
open my $count, '>>', $ENV{PROBE_COUNT} or die $!; print {$count} 'x'; close $count;
print "Usage: tool [-h] [--alpha] [--output=FILE]\n--alpha --alpha\nnot-a-flag -prose\n";
print STDERR "--stderr\n";
PERL
    for ( 1 .. 2 ) {
        my $result = complete($self);
        is( $result->{returncode}, 0,                                   'flag discovery succeeds' );
        is( $result->{stdout},     "--alpha\n--output\n--stderr\n-h\n", 'flags are sorted and deduplicated' );
        is( $result->{stderr},     '', 'probe output is kept out of the terminal' );
    }
    is( read_file( $self->{env}{PROBE_COUNT} ), 'x', 'unchanged script is probed once' );
    symlink $self->{script}, "$self->{temporary}/alias" or die $!;
    is(
        complete( $self, "$self->{temporary}/alias" )->{stdout},
        complete($self)->{stdout},
        'symlink uses the same flags'
    );
    is( read_file( $self->{env}{PROBE_COUNT} ), 'x', 'physical path shares the cache' );
    my $cache = JSON::PP->new->decode( read_file("$self->{env}{HOME}/.local/share/fish/compgen/cache.json") );
    ok(
        exists $cache->{ absolute_path( $self->{script} ) },
        'the cache key is the readable full source path'
    );
}

sub invalidates_same_size_subsecond_edits {
    my ($self) = @_;
    my $second = int(time) - 10;
    script( $self->{script}, 'print "--alpha\n";' );
    utime $second + .1, $second + .1, $self->{script};
    is( complete($self)->{stdout}, "--alpha\n", 'initial version is cached' );
    script( $self->{script}, 'print "--bravo\n";' );
    utime $second + .2, $second + .2, $self->{script};
    is( complete($self)->{stdout},
        "--bravo\n", 'same-size edit within the same second invalidates the cache' );
}

sub separates_paths_with_the_same_basename {
    my ($self) = @_;
    my @paths;
    for my $case ( [ 'first folder', 'first' ], [ 'second café', 'second' ] ) {
        my ( $folder, $flag ) = @$case;
        my $path = "$self->{temporary}/$folder/tool";
        script( $path, qq{print "--$flag\\n";} );
        is( complete( $self, $path )->{stdout}, "--$flag\n", 'each physical script has its own cache' );
        my $physical = absolute_path($path);
        utf8::decode($physical);
        push @paths, $physical;
    }
    my $cache = JSON::PP->new->decode( read_file("$self->{env}{HOME}/.local/share/fish/compgen/cache.json") );
    is_deeply(
        [ sort keys %$cache ],
        [ sort @paths ],
        'JSON preserves full paths including spaces and Unicode'
    );
}

sub caches_negative_results {
    my ($self) = @_;
    script( $self->{script}, <<'PERL' );
open my $count, '>>', $ENV{PROBE_COUNT} or die $!; print {$count} 'x'; close $count;
print STDERR "No help available\n"; exit 7;
PERL
    for ( 1 .. 2 ) {
        my $result = complete($self);
        is( $result->{stdout}, '', 'unhelpful output produces no flags' );
        is( $result->{stderr}, '', 'failed probes stay quiet' );
    }
    is( read_file( $self->{env}{PROBE_COUNT} ), 'x', 'empty results are cached' );
}

sub ignores_files_outside_executable_script_scope {
    my ($self) = @_;
    $self->{env}{PROBE_SENTINEL} = "$self->{temporary}/probed";
    for my $case ( [ 'non-executable', "#!/bin/sh\n", 0644 ], [ 'no-shebang', '', 0755 ] ) {
        my ( $name, $header, $mode ) = @$case;
        my $path = "$self->{temporary}/$name";
        write_file( $path, $header . 'printf touched >"$PROBE_SENTINEL"; printf "%s\\n" --flag' );
        chmod $mode, $path or die $!;
        my $result = complete( $self, $path );
        is( $result->{stdout}, '', "$name produces no flags" );
        is( $result->{stderr}, '', "$name is ignored quietly" );
        ok( !-e $self->{env}{PROBE_SENTINEL}, "$name is never executed" );
    }
}

sub interruptions_allow_retry {
    my ($self) = @_;
    for my $case ( [ HUP => 129 ], [ INT => 130 ], [ TERM => 143 ] ) {
        my ( $signal, $status ) = @$case;
        my $path = "$self->{temporary}/$signal";
        $self->{env}{HEARTBEAT} = "$path.heartbeat";
        $self->{env}{FINISH}    = "$path.finish";
        script( $path, <<'PERL' );
use Time::HiRes qw(sleep);
open my $count, '>>', $ENV{PROBE_COUNT} or die $!; print {$count} 'x'; close $count;
if (!-e $ENV{FINISH}) {
    my $child = fork(); die $! unless defined $child;
    if (!$child) {
        my $count = 0;
        while (1) {
            open my $heartbeat, '>', $ENV{HEARTBEAT} or die $!;
            print {$heartbeat} ++$count; close $heartbeat; sleep .02;
        }
    }
    sleep 100;
}
print "--ready\n";
PERL
        my $pid = fork();
        die $! unless defined $pid;
        if ( !$pid ) {
            %ENV = %{ $self->{env} };
            open STDOUT, '>', "$path.out" or die $!;
            open STDERR, '>', "$path.err" or die $!;
            exec $self->{compgen}, $path;
            die $!;
        }
        my $deadline = time + 2;
        sleep .005 until -s $self->{env}{HEARTBEAT} || time >= $deadline;
        ok( -s $self->{env}{HEARTBEAT}, "$signal probe spawned a child" );
        kill $signal, $pid;
        waitpid( $pid, 0 );
        is( $? >> 8, $status, "$signal keeps its conventional exit status" );
        my $before = read_file( $self->{env}{HEARTBEAT} );
        sleep .1;
        is( read_file( $self->{env}{HEARTBEAT} ), $before, "$signal stops the child" );
        write_file( $self->{env}{FINISH}, '' );
        is( complete( $self, $path )->{stdout}, "--ready\n", "$signal does not cache an incomplete probe" );
    }
    is( read_file( $self->{env}{PROBE_COUNT} ), 'xxxxxx', 'each interrupted script is probed again' );
}

sub times_out_and_stops_descendants {
    my ($self) = @_;
    $self->{env}{HEARTBEAT} = "$self->{temporary}/heartbeat";
    script( $self->{script}, <<'PERL' );
use Time::HiRes qw(sleep);
my $child = fork(); die $! unless defined $child;
if (!$child) {
    while (1) {
        open my $heartbeat, '>>', $ENV{HEARTBEAT} or die $!;
        print {$heartbeat} ++$count; close $heartbeat; sleep .02;
    }
}
sleep 100;
PERL
    my $started = time;
    my $result  = complete($self);
    cmp_ok( time - $started, '<', 2, 'help probing is bounded' );
    is( $result->{stdout}, '', 'timed-out help produces no flags' );
    is( $result->{stderr}, '', 'timeout produces no terminal error' );
    ok( -s $self->{env}{HEARTBEAT}, 'the probe spawned a running child' );
    my $before = read_file( $self->{env}{HEARTBEAT} );
    sleep .15;
    is( read_file( $self->{env}{HEARTBEAT} ), $before, 'the spawned child stopped' );
    $started = time;
    is( complete($self)->{stdout}, '', 'timeout is cached as an empty result' );
    cmp_ok( time - $started, '<', .5, 'a cached timeout does not wait again' );
}

sub sandbox_blocks_help_side_effects {
    my ($self) = @_;
    local $self->{compgen} = "$root/fish/compgen.pl";
    my $sandbox   = '/usr/bin/sandbox-exec';
    my $available = -x $sandbox;
    if ($available) {
        my $probe = run_command(
            [
                $sandbox, '-p',
                '(version 1) (deny default) (allow process-exec file-read* file-map-executable)',
                '/usr/bin/true'
            ]
        );
        plan skip_all => 'Cannot start a nested macOS sandbox' if $probe->{returncode} == 71;
        is( $probe->{returncode}, 0, $probe->{stderr} );
        require IO::Socket::INET;
        my $listener = IO::Socket::INET->new( LocalAddr => '127.0.0.1', Listen => 1 ) or die $!;
        $self->{env}{PROBE_PORT} = $listener->sockport;
        $self->{listener} = $listener;
    }
    make_path( $self->{env}{HOME} );
    script( $self->{script}, <<'PERL' );
if (open my $file, '>', $ENV{PROBE_COUNT}) { print {$file} 'changed'; close $file; }
if (open my $file, '>', "$ENV{HOME}/changed") { print {$file} 'changed'; close $file; }
if ($ENV{PROBE_PORT}) {
    require IO::Socket::INET;
    my $socket = IO::Socket::INET->new(PeerAddr => '127.0.0.1', PeerPort => $ENV{PROBE_PORT}, Timeout => 1);
    print "--connected\n" if $socket;
}
print "Usage: tool [--flag]\n";
PERL
    my $result = complete($self);
    is( $result->{returncode}, 0,                        $result->{stderr} );
    is( $result->{stdout}, $available ? "--flag\n" : '', 'help is probed only with the sandbox available' );
    ok( !-e $self->{env}{PROBE_COUNT},    'the help probe cannot write next to the script' );
    ok( !-e "$self->{env}{HOME}/changed", 'the help probe cannot write into HOME' );
}

sub installer_help_exits_before_installing {
    my ($self) = @_;
    my $installer = "$self->{temporary}/install.sh";
    write_file( $installer, read_file("$root/install.sh") );
    script( "$self->{temporary}/bin/dotln", 'die "installer tried to create links";' );
    chmod 0755, $installer or die $!;
    for my $flag (qw(-h --help)) {
        my $result = run_command( [ $installer, $flag ], { env => $self->{env} } );
        is( $result->{returncode}, 0, $result->{stderr} );
        like( $result->{stdout}, qr/^Usage: install\.sh$/m, "$flag prints usage" );
    }
}

run_cases(
    {
        caches_flags_and_uses_no_stdin                => \&caches_flags_and_uses_no_stdin,
        invalidates_same_size_subsecond_edits         => \&invalidates_same_size_subsecond_edits,
        separates_paths_with_the_same_basename        => \&separates_paths_with_the_same_basename,
        caches_negative_results                       => \&caches_negative_results,
        ignores_files_outside_executable_script_scope => \&ignores_files_outside_executable_script_scope,
        interruptions_allow_retry                     => \&interruptions_allow_retry,
        times_out_and_stops_descendants               => \&times_out_and_stops_descendants,
        sandbox_blocks_help_side_effects              => \&sandbox_blocks_help_side_effects,
        installer_help_exits_before_installing        => \&installer_help_exits_before_installing,
    },
    \&setup
);
