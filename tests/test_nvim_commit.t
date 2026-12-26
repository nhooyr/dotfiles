use strict;
use warnings;
use utf8;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $root = absolute_path("$FindBin::Bin/..");
my $nvim = which('nvim');

sub setup {
    my ($self) = @_;
    plan skip_all => 'Neovim is needed to test the Git editor' unless $nvim;
    $self->{temporary} = tempdir( 'nvim-commit-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    $self->{repo}      = "$self->{temporary}/repo";
    make_path( $self->{repo}, "$self->{temporary}/home" );
    my %env = %ENV;
    delete @env{ grep { /^GIT_/ } keys %env };
    $self->{env} = {
        %env,
        HOME                => "$self->{temporary}/home",
        XDG_CONFIG_HOME     => "$self->{temporary}/config",
        XDG_DATA_HOME       => "$self->{temporary}/data",
        XDG_STATE_HOME      => "$self->{temporary}/state",
        XDG_CACHE_HOME      => "$self->{temporary}/cache",
        NVIM_LOG_FILE       => "$self->{temporary}/nvim.log",
        DIRALIS             => 'HOME',
        dotfiles            => $root,
        TEST_DOTFILES       => $root,
        TEST_NVIM           => $nvim,
        TEST_INIT           => "$self->{temporary}/init.vim",
        TEST_SNAPSHOT       => "$self->{temporary}/snapshot.json",
        GIT_EDITOR          => shell_quote("$self->{temporary}/editor"),
        GIT_CONFIG_GLOBAL   => '/dev/null',
        GIT_CONFIG_NOSYSTEM => '1',
    };
    write_file( "$self->{temporary}/editor", <<'SH' );
#!/bin/sh
exec "$TEST_NVIM" --headless -n -i NONE -u "$TEST_INIT" "$@"
SH
    chmod 0755, "$self->{temporary}/editor";
    write_file( $self->{env}{TEST_INIT}, <<'VIM' );
let g:loaded_copilot = 1
execute 'set runtimepath^=' . fnameescape($TEST_DOTFILES . '/nvim')
lua vim.pack.add = function() end
lua package.preload['nvim-treesitter'] = function() return { get_available = function() return {} end, setup = function() end } end
execute 'source' fnameescape($TEST_DOTFILES . '/nvim/init.vim')
lua << EOF
vim.api.nvim_create_autocmd('VimEnter', { callback = function()
    vim.defer_fn(function()
        if vim.env.TEST_REPLACEMENT then
            vim.api.nvim_feedkeys(vim.env.TEST_REPLACEMENT, 'xt', false)
        end
        if vim.env.TEST_REPEAT_SETUP then
            while vim.snippet.active() do vim.snippet.stop() end
            vim.api.nvim_buf_set_lines(0, 0, 1, false, { '' })
            require('gitcommit').setup()
        end
        if vim.env.TEST_SAVE then vim.api.nvim_buf_set_lines(0, 0, 1, false, { vim.env.TEST_SAVE }) end
        local snapshot = {
            lines = vim.api.nvim_buf_get_lines(0, 0, -1, false),
            original = vim.fn.readfile(vim.api.nvim_buf_get_name(0)),
            cursor = vim.api.nvim_win_get_cursor(0),
            mode = vim.fn.mode(),
            commit_module_loaded = package.loaded.gitcommit ~= nil,
            snippet_active = vim.snippet.active(),
            selection = vim.fn.getregion(vim.fn.getpos('v'), vim.fn.getpos('.'), { type = 'v' }),
        }
        vim.fn.writefile({ vim.json.encode(snapshot) }, vim.env.TEST_SNAPSHOT)
        if vim.env.TEST_ACCEPT_PREFILL then
            vim.api.nvim_feedkeys(vim.keycode('<M-CR>'), 'xt', false)
        elseif vim.env.TEST_SAVE then
            vim.cmd('write | qall')
        else
            vim.cmd.cquit()
        end
    end, 20)
end })
EOF
VIM
    git( $self, 'init',   '-q',                   '--template=' );
    git( $self, 'config', 'user.name',            'Test' );
    git( $self, 'config', 'user.email',           'test@example.invalid' );
    git( $self, 'config', 'commit.verbose',       'true' );
    git( $self, 'config', 'status.relativePaths', 'false' );
}

sub git {
    my ( $self, @args ) = @_;
    return run_command( [ 'git', '-C', $self->{repo}, @args ], { env => $self->{env}, check => 1 } )
      ->{stdout};
}

sub put {
    my ( $self, $path, $text ) = @_;
    make_path( dirname("$self->{repo}/$path") );
    write_file( "$self->{repo}/$path", $text );
}

sub seed {
    my ($self) = @_;
    put( $self, 'one.txt', "one\n" );
    put( $self, 'two.txt', "two\n" );
    git( $self, 'add', '.' );
    git( $self, 'commit', '-qm', 'Initial title' );
}

sub edit {
    my ( $self, @args ) = @_;
    unlink $self->{env}{TEST_SNAPSHOT};
    my $result = run_command( [ 'git', '-C', $self->{repo}, @args ], { env => $self->{env}, timeout => 15 } );
    is( $result->{returncode}, 1, 'editor aborts the Git operation' );
    unlike( $result->{stderr}, qr/Error detected|E\d+:|E5108/, 'Neovim has no startup errors' );
    die "Editor did not capture a snapshot:\n$result->{stderr}"
      unless -f $self->{env}{TEST_SNAPSHOT};
    return JSON::PP->new->decode( read_file( $self->{env}{TEST_SNAPSHOT} ) );
}

sub stat_lines {
    my ( $snapshot, $heading ) = @_;
    $heading //= 'Changes to be committed';
    my $lines = $snapshot->{lines};
    my ($start) =
      grep { $lines->[ $_ - 1 ] eq "# $heading:" && $lines->[$_] =~ /^#\tnumstat:/ } 1 .. $#$lines;
    return [] unless defined $start;
    my $end = $start;
    $end++ while $end <= $#$lines && $lines->[$end] ne '#';
    return [ @$lines[ $start .. $end - 1 ] ];
}

sub without_stat {
    my ($snapshot) = @_;
    my @lines = grep { !/^#\tnumstat:/ } @{ $snapshot->{lines} };
    for my $i ( 0 .. $#lines ) {
        my $original = $snapshot->{original}[$i] // next;
        next unless $original =~ /^#\t/;
        $lines[$i] =~ s/^\Q$original\E +\|.*$/$original/;
    }
    return \@lines;
}

sub prefixed {
    my ( $snapshot, $path, $expected ) = @_;
    my ($description) = $snapshot->{lines}[0] =~ /^\Q$path\E: (\S.*)$/;
    ok( defined $description, 'title uses the expected prefix' );
    is( $description,      $expected, 'description matches the staged changes' ) if defined $expected;
    is( $snapshot->{mode}, 's',       'description is in Select mode' );
    ok( $snapshot->{snippet_active}, 'native snippet is active' );
    is_deeply( $snapshot->{selection}, [$description], 'only the description is selected' );
    is( $snapshot->{original}[0], '', 'Git supplied a blank title' );
    is_deeply(
        [ @{ without_stat($snapshot) }[ 1 .. $#{ $snapshot->{original} } ] ],
        [ @{ $snapshot->{original} }[ 1 .. $#{ $snapshot->{original} } ] ],
        'message body is preserved apart from the preview stat'
    );
}

sub unchanged {
    my ($snapshot) = @_;
    my $original = @{ $snapshot->{original} } ? $snapshot->{original} : [''];
    is_deeply( without_stat($snapshot), $original, 'message is unchanged apart from the preview stat' );
    is( $snapshot->{mode}, 'n', 'editor stays in Normal mode' );
    ok( !$snapshot->{snippet_active}, 'no snippet is active' );
}

sub one_staged_file {
    my ($self) = @_;
    seed($self);
    put( $self, 'one.txt', "changed\n" );
    put( $self, 'two.txt', "unstaged\n" );
    git( $self, 'add', 'one.txt' );
    my $snapshot = edit( $self, 'commit' );
    prefixed( $snapshot, 'one.txt', 'Update' );
    is_deeply( stat_lines( $snapshot, 'Changes not staged for commit' ),
        [], 'single verbosity supplies no unstaged patch to count' );
}

sub independent_of_patch_format {
    my ($self) = @_;
    seed($self);
    put( $self, 'directory/one.txt', "changed\n" );
    git( $self, 'add', 'directory/one.txt' );
    my $plain = edit( $self, 'commit', '--no-verbose' );
    prefixed( $plain, 'directory/one.txt' );
    is_deeply( stat_lines($plain), [], 'nonverbose commits do not gain a stat' );
    for my $args ( [ '-c', 'diff.noprefix=true', 'commit' ],
        [ '-c', 'diff.srcPrefix=old/', '-c', 'diff.dstPrefix=new/', 'commit' ] )
    {
        my $snapshot = edit( $self, @$args );
        prefixed( $snapshot, 'directory/one.txt' );
        like( join( "\n", @{ stat_lines($snapshot) } ), qr/1 file changed/, 'stat supports patch prefixes' );
        like( join( "\n", @{ stat_lines($snapshot) } ),
            qr/directory\/one\.txt/, 'stat preserves the directory path' );
    }
}

sub unstaged_verbose_diff {
    my ($self) = @_;
    seed($self);
    put( $self, 'one.txt', "one\nstaged\n" );
    git( $self, 'add', 'one.txt' );
    put( $self, 'one.txt',   "unstaged\n" );
    put( $self, 'two.txt',   "two\nthree\nfour\n" );
    put( $self, 'notes.txt', "untracked\n" );
    for my $args ( [ '-c', 'commit.verbose=2', 'commit' ], [ 'commit', '-vv', '--cleanup=scissors' ] ) {
        local $self->{env}{GIT_TRACE2_EVENT} = "$self->{temporary}/git-trace";
        write_file( $self->{env}{GIT_TRACE2_EVENT}, '' );
        my $snapshot = edit( $self, @$args );
        my @calls    = grep { $_->{event} eq 'start' && contains_value( $_->{argv}, '--numstat' ) }
          map { decode_json($_) } split /\n/, read_file( $self->{env}{GIT_TRACE2_EVENT} );
        is( scalar @calls, 1, 'both previews share one Git numstat invocation' );
        prefixed( $snapshot, 'one.txt', 'Update' );
        my $staged   = stat_lines($snapshot);
        my $unstaged = stat_lines( $snapshot, 'Changes not staged for commit' );
        like(
            $staged->[0],
            qr/1 file changed\s+\|\s+\+1\s+-0$/,
            'only the staged edit contributes to the commit'
        );
        like( $staged->[1],   qr/one\.txt\s+\|\s+\+1\s+-0$/, 'staged counts for a partially staged file' );
        like( $unstaged->[0], qr/2 files changed\s+\|\s+\+3\s+-2$/, 'separate unstaged totals' );
        like( $unstaged->[1], qr/one\.txt\s+\|\s+\+1\s+-2$/,        'unstaged counts for the same file' );
        like( $unstaged->[2], qr/two\.txt\s+\|\s+\+2\s+-0$/,        'counts for a wholly unstaged file' );
        like( join( "\n", @{ $snapshot->{lines} } ), qr/^#\tnotes\.txt$/m, 'untracked paths stay plain' );
    }

    git( $self, 'restore', '--staged', 'one.txt' );
    my $empty = edit( $self, 'commit', '-vv', '--allow-empty' );
    unchanged($empty);
    is_deeply( stat_lines($empty), [], 'an empty commit has no staged counts' );
    like(
        stat_lines( $empty, 'Changes not staged for commit' )->[0],
        qr/2 files changed\s+\|\s+\+3\s+-1$/,
        'an unstaged patch can appear on its own'
    );
}

sub preview_stat_is_once_and_not_committed {
    my ($self) = @_;
    seed($self);
    put( $self, 'one.txt', "changed\n" );
    git( $self, 'add', 'one.txt' );
    put( $self, 'two.txt', "unstaged\n" );
    git( $self, 'config', 'commit.verbose', '2' );
    $self->{env}{TEST_REPEAT_SETUP} = 1;
    my $snapshot = edit( $self, 'commit' );
    like( $snapshot->{lines}[0], qr/^one\.txt: \S/, 'repeated setup uses the original staged paths' );
    is( scalar( grep { /^#\tnumstat:/ } @{ $snapshot->{lines} } ), 2, 'one summary per patch after reload' );
    $self->{env}{TEST_SAVE} = 'Committed message';
    git( $self, 'commit' );
    is(
        git( $self, 'log', '-1', '--format=%B' ),
        "Committed message\n\n",
        'the stat is not part of the commit message'
    );
}

sub status_stat_layout {
    my ($self) = @_;
    seed($self);
    put( $self, 'one.txt', "changed\n" x 12 );
    put( $self, 'two.txt', "two\nextra\n" );
    git( $self, 'add', '.' );
    my $snapshot = edit( $self, 'commit' );
    my $stat     = stat_lines($snapshot);
    like( $stat->[0], qr/2 files changed\s+\|\s+\+13\s+-1$/,      'summary totals both columns' );
    like( $stat->[1], qr/modified:\s+one\.txt\s+\|\s+\+12\s+-1$/, 'exact counts for a replacement' );
    like( $stat->[2], qr/modified:\s+two\.txt\s+\|\s+\+1\s+-0$/,  'an addition has no deletions' );
    is( index( $stat->[1], '-' ), index( $stat->[2], '-' ), 'different digit widths keep columns aligned' );
}

sub stat_paths {
    my ($self) = @_;
    seed($self);
    git( $self, 'mv', 'one.txt', 'zzz.txt' );
    my $unicode = "caf\x{e9}.txt";
    utf8::encode($unicode);
    my @paths = (
        'two.txt',        'space name.txt',
        'quote"name.txt', 'arrow -> name.txt',
        $unicode, ( 'long-name-' x 12 ) . '.txt'
    );
    put( $self, $_, "changed\n" ) for @paths;
    git( $self, 'add', '.' );

    for my $quote (qw(true false)) {
        my $snapshot = edit( $self, '-c', "core.quotePath=$quote", 'commit' );
        my $stat     = stat_lines($snapshot);
        is( scalar @$stat, 8, 'all status rows remain visible' );
        like( $_, qr/\|\s+\+\d+\s+-\d+$/, 'each status row has counts' ) for @$stat[ 1 .. $#$stat ];
        like(
            $stat->[-1],
            qr/renamed:.*zzz\.txt.*\|\s+\+0\s+-0$/,
            'rename receives its own stat after status sorting'
        );
        like( join( "\n", @$stat ), qr/\Q$paths[-1]\E/, 'long status paths are not truncated' );
    }
}

sub binary_stat {
    my ($self) = @_;
    seed($self);
    put( $self, 'binary.bin', "old\0data" );
    git( $self, 'add', '.' );
    git( $self, 'commit', '-qm', 'Add binary' );
    put( $self, 'binary.bin', "new\0data" );
    put( $self, 'one.txt',    "one\nextra\n" );
    git( $self, 'add', '.' );

    for my $args ( ['commit'], [ '-c', 'diff.noprefix=true', 'commit' ] ) {
        my $snapshot = edit( $self, @$args );
        my $stat     = stat_lines($snapshot);
        like( $stat->[0], qr/2 files changed\s+\|\s+\+1\s+-0$/, 'binary files add no line counts' );
        like( $stat->[1], qr/binary\.bin\s+\|\s+-\s+-$/,        'binary changes keep both numstat dashes' );
    }
}

sub malformed_staged_list {
    my ($self) = @_;
    seed($self);
    put( $self, 'one.txt', "changed\n" );
    git( $self, 'add', 'one.txt' );
    my $original = edit( $self, 'commit' )->{original};
    unchanged( edit( $self, 'commit', '--no-status' ) );
    ok( scalar( grep { $_ eq '# Changes to be committed:' } @$original ), 'Git supplies a staged-file list' );
    for my $kind (qw(no_header empty_list bad_entry)) {
        my @lines = @$original;
        @lines = grep { $_ ne '# Changes to be committed:' } @lines if $kind eq 'no_header';
        @lines = grep { !/^#\t/ } @lines                            if $kind eq 'empty_list';
        if ( $kind eq 'bad_entry' ) {
            s/^#\t.*/#\tunrecognized entry/ for @lines;
        }
        write_file( "$self->{repo}/.git/COMMIT_EDITMSG", join( "\n", @lines ) . "\n" );
        unlink $self->{env}{TEST_SNAPSHOT};
        my $result = run_command(
            [ "$self->{temporary}/editor", "$self->{repo}/.git/COMMIT_EDITMSG" ],
            { env => $self->{env}, cwd => $self->{repo}, timeout => 15 }
        );
        is( $result->{returncode}, 1, "$kind editor exits after the snapshot" );
        unlike( $result->{stderr}, qr/Error detected|E\d+:|E5108/, "$kind has no startup errors" );
        unchanged( JSON::PP->new->decode( read_file( $self->{env}{TEST_SNAPSHOT} ) ) );
    }
}

sub no_subprocess {
    my ($self) = @_;
    seed($self);
    put( $self, 'one.txt', "changed\n" );
    git( $self, 'add', 'one.txt' );
    my $original = edit( $self, 'commit' )->{original};
    my $input    = "$self->{temporary}/message.json";
    my $script   = "$self->{temporary}/no-subprocess.lua";
    write_file( $input,  JSON::PP->new->encode($original) );
    write_file( $script, <<'LUA' );
vim.opt.runtimepath:prepend(vim.env.TEST_DOTFILES .. '/nvim')
vim.api.nvim_buf_set_name(0, 'COMMIT_EDITMSG')
vim.api.nvim_buf_set_lines(0, 0, -1, false,
    vim.json.decode(table.concat(vim.fn.readfile(vim.env.TEST_INPUT), '\n')))
local function unexpected() error('Commit title helper launched a subprocess') end
vim.system, vim.uv.spawn = unexpected, unexpected
vim.fn.system, vim.fn.systemlist, vim.fn.jobstart = unexpected, unexpected, unexpected
os.execute, io.popen = unexpected, unexpected
require('gitcommit').prefill_title()
assert(vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]:match('^one%.txt: %S'), 'Missing buffer-derived title')
vim.cmd.quit({ bang = true })
LUA
    my $result = run_command(
        [ $nvim, '--headless', '-n', '-i', 'NONE', '-u', 'NONE', '-l', $script ],
        { env => { %{ $self->{env} }, TEST_INPUT => $input }, timeout => 15 }
    );
    is( $result->{returncode}, 0, "helper uses the buffer without a subprocess: $result->{stderr}" );
}

sub lazy_loading {
    my ($self) = @_;
    seed($self);
    my $result = run_command( [ "$self->{temporary}/editor", "$self->{repo}/one.txt" ],
        { env => $self->{env}, timeout => 15 } );
    is( $result->{returncode}, 1, 'ordinary text editor exits after the snapshot' );
    unlike( $result->{stderr}, qr/Error detected|E\d+:|E5108/, 'ordinary text startup has no errors' );
    my $text = JSON::PP->new->decode( read_file( $self->{env}{TEST_SNAPSHOT} ) );
    ok( !$text->{commit_module_loaded}, 'ordinary text startup leaves the commit module unloaded' );
    put( $self, 'one.txt', "changed\n" );
    git( $self, 'add', 'one.txt' );
    my $commit = edit( $self, 'commit' );
    ok( $commit->{commit_module_loaded}, 'Git commit startup loads the commit module' );
    prefixed( $commit, 'one.txt' );
}

sub multiple_or_no_files {
    my ($self) = @_;
    seed($self);
    unchanged( edit( $self, 'commit', '--allow-empty' ) );
    put( $self, 'one.txt', "changed\n" );
    put( $self, 'two.txt', "changed\n" );
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'txt' );
}

sub shared_directory {
    my ($self) = @_;
    seed($self);
    put( $self, $_, "new\n" ) for qw(nvim/init.vim nvim/lua/foo.lua nvim/lua/bar.lua);
    git( $self, 'add', 'nvim' );
    prefixed( edit( $self, 'commit' ), 'nvim', 'Fiat Lux' );
}

sub deepest_shared_directory {
    my ($self) = @_;
    seed($self);
    put( $self, $_, "new\n" ) for qw(nvim/lua/foo.lua nvim/lua/snippets/bar.lua);
    git( $self, 'add', 'nvim' );
    prefixed( edit( $self, 'commit' ), 'nvim/lua' );
}

sub mostly_shared_directory {
    my ($self) = @_;
    put( $self, $_, "old\n" ) for qw(fish/config.fish nvim/z.lua);
    git( $self, 'add', '.' );
    git( $self, 'commit', '-qm', 'Initial files' );
    put( $self, $_, "new\n" ) for qw(fish/config.fish nvim/foo.lua nvim/bar.lua);
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'nvim', 'Fiat Lux' );

    put( $self, 'nvim/z.lua', "changed\n" );
    git( $self, 'add', 'nvim/z.lua' );
    prefixed( edit( $self, 'commit' ), 'nvim', 'Update' );
}

sub directory_without_majority {
    my ($self) = @_;
    seed($self);
    put( $self, $_, "new\n" )
      for qw(alpha/screenshot-1.png alpha/screenshot-2.png beta/screenshot-3.png beta/screenshot-4.png);
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'screenshot' );
}

sub shared_word {
    my ($self) = @_;
    seed($self);
    put( $self, $_, "new\n" ) for qw(nvim/lua/gitcommit.lua scripts/check-nvim-commit.sh);
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'nvim' );
}

sub shared_word_description {
    my ($self) = @_;
    put( $self, $_, "old\n" ) for qw(a/cache-reader.lua b/cache-writer.sh c/cached.txt);
    git( $self, 'add',    '.' );
    git( $self, 'commit', '-qm',                'Initial files' );
    git( $self, 'rm',     'a/cache-reader.lua', 'b/cache-writer.sh' );
    put( $self, 'c/cached.txt', "changed\n" );
    git( $self, 'add', 'c/cached.txt' );
    prefixed( edit( $self, 'commit' ), 'cache', 'Fiat Nox' );
}

sub first_path_description {
    my ($self) = @_;
    seed($self);
    put( $self, 'bin/airplay', "new\n" );
    put( $self, 'one.txt',     "changed\n" );
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'bin/airplay', 'Fiat Lux' );
}

sub prefer_paths_without_test {
    my ($self) = @_;
    seed($self);
    put( $self, $_, "new\n" )
      for
      qw(nvim/lua/gitcommit.lua nvim/lua/gitstatus_test.lua tests/prefix.t tests/rules.t tests/snippets.t);
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'nvim/lua/gitcommit.lua' );

    put( $self, 'nvim/lua/quickfix.lua', "new\n" );
    git( $self, 'add', 'nvim/lua/quickfix.lua' );
    prefixed( edit( $self, 'commit' ), 'nvim/lua' );

    git( $self, 'restore', '--staged', '--', 'nvim/lua/gitcommit.lua', 'nvim/lua/quickfix.lua' );
    prefixed( edit( $self, 'commit' ), 'tests', 'Fiat Lux' );

    git( $self, 'commit', '-qm', 'Add regression tests' );
    put( $self, 'tests/prefix.t', "changed\n" );
    git( $self, 'add', 'tests/prefix.t' );
    prefixed( edit( $self, 'commit' ), 'tests/prefix.t', 'Update' );

    git( $self, 'add', 'nvim/lua/gitcommit.lua' );
    prefixed( edit( $self, 'commit' ), 'nvim/lua/gitcommit.lua', 'Fiat Lux' );
}

sub large_staged_list {
    my ($self) = @_;
    seed($self);
    put( $self, "tests/case-$_.t",  "new\n" ) for 1 .. 64;
    put( $self, 'tools/editor.lua', "new\n" );
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'tools/editor.lua' );
}

sub most_common_word {
    my ($self) = @_;
    seed($self);
    put( $self, $_, "new\n" )
      for qw(alpha/repeat-repeat-repeat.lua beta/cache-writer.lua gamma/cache-reader.lua);
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'cache' );
}

sub underscores_stay_within_words {
    my ($self) = @_;
    seed($self);
    put( $self, $_, "new\n" ) for qw(ci/test.sh tests/test_nvim_setup.t);
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'ci/test.sh' );
}

sub shared_underscore_chunk {
    my ($self) = @_;
    seed($self);
    put( $self, $_, "new\n" ) for qw(alpha/cache_writer.lua beta/cache_writer.spec.lua);
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'cache_writer' );
}

sub directory_component_boundaries {
    my ($self) = @_;
    seed($self);
    put( $self, $_, "new\n" ) for qw(nvim/one.lua nvim-other/two.lua);
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'nvim' );
    git( $self, 'reset', '--hard', 'HEAD' );
    put( $self, $_, "new\n" ) for qw(plugins/nvim/one.lua plugins/nvim-other/two.lua);
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'plugins' );
}

sub file_replaced_by_directory {
    my ($self) = @_;
    seed($self);
    put( $self, 'parent/shared', "old\n" );
    git( $self, 'add', '.' );
    git( $self, 'commit', '-qm', 'Add original file' );
    unlink "$self->{repo}/parent/shared" or die $!;
    put( $self, 'parent/shared/child.txt', "replacement\n" );
    git( $self, 'add', '-A' );
    prefixed( edit( $self, 'commit' ), 'parent', 'Update' );
}

sub partial_commit {
    my ($self) = @_;
    seed($self);
    put( $self, 'one.txt', "chosen\n" );
    put( $self, 'two.txt', "staged\n" );
    git( $self, 'add', 'two.txt' );
    my $snapshot = edit( $self, 'commit', '--only', '--', 'one.txt' );
    prefixed( $snapshot, 'one.txt' );
    my $stat = join( "\n", @{ stat_lines($snapshot) } );
    like( $stat, qr/one\.txt/, 'partial commit stat includes the selected file' );
    unlike( $stat, qr/two\.txt/, 'partial commit stat excludes the separately staged file' );
    is( git( $self, 'diff', '--cached', '--name-only' ),
        "two.txt\n", 'aborted partial commit preserves the original index' );
}

sub commit_all {
    my ($self) = @_;
    seed($self);
    put( $self, 'one.txt', "changed\n" );
    prefixed( edit( $self, 'commit', '-a' ), 'one.txt' );
}

sub initial_commit {
    my ($self) = @_;
    put( $self, 'first.txt', "first\n" );
    git( $self, 'add', '.' );
    prefixed( edit( $self, 'commit' ), 'first.txt', 'Fiat Lux' );
}

sub alt_enter_accepts_prefilled_title {
    my ($self) = @_;
    put( $self, 'first.txt', "first\n" );
    git( $self, 'add', '.' );
    local $self->{env}{TEST_ACCEPT_PREFILL} = 1;
    git( $self, 'commit' );
    my $snapshot = decode_json( read_file( $self->{env}{TEST_SNAPSHOT} ) );
    is( $snapshot->{mode}, 's', 'Alt-Enter starts with the default description selected' );
    like( $snapshot->{lines}[0], qr/\Afirst\.txt: \S/, 'the initial title is prefilled' );
    is(
        git( $self, 'log', '-1', '--format=%s' ),
        "$snapshot->{lines}[0]\n",
        'Alt-Enter saves the untouched title'
    );
}

sub existing_titles {
    my ($self) = @_;
    seed($self);
    put( $self, 'one.txt', "changed\n" );
    git( $self, 'add', 'one.txt' );
    my $amend = edit( $self, 'commit', '--amend' );
    unchanged($amend);
    like(
        join( "\n", @{ stat_lines($amend) } ),
        qr/2 files changed/,
        'amend stat compares against the parent of the replaced commit'
    );
    is( $amend->{lines}[0], 'Initial title', 'amend title is preserved' );
    my $template = "$self->{temporary}/template";
    write_file( $template, "Template title\n\nTemplate body.\n" );
    my $new = edit( $self, 'commit', '--template', $template );
    unchanged($new);
    is( $new->{lines}[0], 'Template title', 'template title is preserved' );
    my $message = edit( $self, 'commit', '--edit', '-m', 'Provided title' );
    unchanged($message);
    is( $message->{lines}[0], 'Provided title', '-m title is preserved' );
    my $body = edit( $self, 'commit', '--edit', '--cleanup=verbatim', '-m', "\nBody-only message\n" );
    unchanged($body);
    is( $body->{original}[0], '',                  'verbatim -m keeps its initial blank line' );
    is( $body->{lines}[1],    'Body-only message', '-m body is preserved' );
}

sub rename_and_delete {
    my ($self) = @_;
    seed($self);
    git( $self, 'mv', 'one.txt', 'renamed.txt' );
    prefixed( edit( $self, 'commit' ), 'renamed.txt', 'Update' );
    put( $self, 'renamed.txt', "one\nx\n" );
    git( $self, 'add', 'renamed.txt' );
    my $renamed = edit( $self, '-c', 'diff.noprefix=true', 'commit' );
    like(
        stat_lines($renamed)->[1],
        qr/renamed:.*renamed\.txt\s+\|\s+\+1\s+-0$/,
        'an edited rename without diff prefixes keeps its line counts'
    );
    git( $self, 'reset', '--hard', 'HEAD' );
    git( $self, 'rm', 'one.txt' );
    prefixed( edit( $self, 'commit' ), 'one.txt', 'Fiat Nox' );
}

sub mixed_staged_changes {
    my ($self) = @_;
    seed($self);
    git( $self, 'rm', 'one.txt', 'two.txt' );
    put( $self, 'tests/new.t', "new\n" );
    prefixed( edit( $self, 'commit' ), 'txt', 'Fiat Nox' );

    git( $self, 'add', 'tests/new.t' );
    prefixed( edit( $self, 'commit' ), 'txt', 'Fiat Nox' );

    put( $self, 'three.txt', "replacement\n" );
    git( $self, 'add', 'three.txt' );
    prefixed( edit( $self, 'commit' ), 'txt', 'Update' );
}

sub path_spelling {
    my ($self) = @_;
    seed($self);
    my $path = 'nested/with space/name.txt';
    put( $self, $path, "new\n" );
    git( $self, 'add', '--', $path );
    local $self->{repo} = "$self->{repo}/nested";
    prefixed( edit( $self, 'commit' ), 'nested/with space/name.txt' );
}

sub quoted_path_spelling {
    my ($self) = @_;
    seed($self);
    my $path = 'nested/Été "one".txt';
    put( $self, $path, "new\n" );
    git( $self, 'add', '--', $path );
    for my $quote (qw(true false)) {
        prefixed( edit( $self, '-c', "core.quotePath=$quote", 'commit' ), $path );
    }
}

sub description_replacement {
    my ($self) = @_;
    seed($self);
    my $path = 'literal$prefix}.txt';
    put( $self, $path, "new\n" );
    git( $self, 'add', '--', $path );
    prefixed( edit( $self, 'commit' ), $path );
    local $self->{env}{TEST_REPLACEMENT} = 'Describe this change';
    my $snapshot = edit( $self, 'commit' );
    is(
        $snapshot->{lines}[0],
        "$path: Describe this change",
        'typing replaces the default description and preserves the literal prefix'
    );
    is_deeply(
        [ @{ without_stat($snapshot) }[ 1 .. $#{ $snapshot->{original} } ] ],
        [ @{ $snapshot->{original} }[ 1 .. $#{ $snapshot->{original} } ] ],
        'typing leaves the message body untouched apart from the preview stat'
    );
}

sub linked_worktree {
    my ($self) = @_;
    seed($self);
    my $worktree = "$self->{temporary}/worktree";
    git( $self, 'worktree', 'add', '-qb', 'worktree', $worktree );
    local $self->{repo} = $worktree;
    put( $self, 'one.txt', "changed\n" );
    git( $self, 'add', 'one.txt' );
    prefixed( edit( $self, 'commit' ), 'one.txt' );
}

sub tag_message {
    my ($self) = @_;
    seed($self);
    put( $self, 'one.txt', "changed\n" );
    git( $self, 'add', 'one.txt' );
    unchanged( edit( $self, 'tag', '-a', 'example' ) );
}

run_cases(
    {
        one_staged_file                        => \&one_staged_file,
        independent_of_patch_format            => \&independent_of_patch_format,
        unstaged_verbose_diff                  => \&unstaged_verbose_diff,
        preview_stat_is_once_and_not_committed => \&preview_stat_is_once_and_not_committed,
        status_stat_layout                     => \&status_stat_layout,
        stat_paths                             => \&stat_paths,
        binary_stat                            => \&binary_stat,
        malformed_staged_list                  => \&malformed_staged_list,
        no_subprocess                          => \&no_subprocess,
        lazy_loading                           => \&lazy_loading,
        multiple_or_no_files                   => \&multiple_or_no_files,
        shared_directory                       => \&shared_directory,
        deepest_shared_directory               => \&deepest_shared_directory,
        mostly_shared_directory                => \&mostly_shared_directory,
        directory_without_majority             => \&directory_without_majority,
        shared_word                            => \&shared_word,
        shared_word_description                => \&shared_word_description,
        first_path_description                 => \&first_path_description,
        prefer_paths_without_test              => \&prefer_paths_without_test,
        large_staged_list                      => \&large_staged_list,
        most_common_word                       => \&most_common_word,
        underscores_stay_within_words          => \&underscores_stay_within_words,
        shared_underscore_chunk                => \&shared_underscore_chunk,
        directory_component_boundaries         => \&directory_component_boundaries,
        file_replaced_by_directory             => \&file_replaced_by_directory,
        partial_commit                         => \&partial_commit,
        commit_all                             => \&commit_all,
        initial_commit                         => \&initial_commit,
        alt_enter_accepts_prefilled_title      => \&alt_enter_accepts_prefilled_title,
        existing_titles                        => \&existing_titles,
        rename_and_delete                      => \&rename_and_delete,
        mixed_staged_changes                   => \&mixed_staged_changes,
        path_spelling                          => \&path_spelling,
        quoted_path_spelling                   => \&quoted_path_spelling,
        description_replacement                => \&description_replacement,
        linked_worktree                        => \&linked_worktree,
        tag_message                            => \&tag_message,
    },
    \&setup
);
