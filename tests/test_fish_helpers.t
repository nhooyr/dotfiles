use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $root    = absolute_path("$FindBin::Bin/..");
my $config  = read_file("$root/fish/config.fish");
my $helpers = join "\n", map {
    my ($function) = $config =~ /^(function \Q$_\E\b.*?^end\n)/msg;
    die "Missing Fish function $_\n" unless defined $function;
    $function;
} qw(diralis_add rendezvous_init);
$helpers .= qq{
set -p fish_function_path "\$TEST_FUNCTIONS"
};
my ($fd_alias) = $config =~ /^(alias fd=.+)$/m;
die "Missing fd alias" unless defined $fd_alias;
$helpers .= "$fd_alias\n";
$helpers .= read_file("$root/fish/functions/rootimg.fish");
$helpers .= read_file("$root/fish/functions/sshv.fish");
$helpers .= read_file("$root/fish/functions/rendezvous.fish");
my ($editor_binding) = $config =~ /^\s*bind -M "\$mode" alt-e '([^'\n]+)'$/m;
die "Missing Alt-e binding\n" unless defined $editor_binding;
$helpers .= "\nfunction test_editor_binding\n    $editor_binding\nend\n";
my $startup = join "\n", map {
    my ($function) = $config =~ /^(function \Q$_\E\b.*?^end\n)/msg;
    die "Missing Fish function $_\n" unless defined $function;
    $function;
} qw(abbrali cd);
my ($save_cd) = $config =~ /^(type -q _cd; or functions -c cd _cd)$/m;
$startup = "$save_cd\n$startup";
$startup .= join( "\n", $config =~ /^(abbrali (?:dt|tabt) .*)$/mg ) . "\n";

sub setup {
    my ($self) = @_;
    $self->{temporary} = tempdir( 'fish-helpers-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    $self->{root}      = absolute_path( $self->{temporary} );
    make_path("$self->{root}/bin");
    write_file( "$self->{root}/bin/pbcopy", <<'SH' );
#!/bin/sh
cat > "$TEST_ROOT/clipboard"
SH
    chmod 0755, "$self->{root}/bin/pbcopy";
    $self->{env} = {
        %ENV,
        PATH             => "$self->{root}/bin:$ENV{PATH}",
        TMPDIR           => $self->{root},
        XDG_CONFIG_HOME  => "$self->{root}/config",
        XDG_DATA_HOME    => "$self->{root}/data",
        TEST_ROOT        => $self->{root},
        TEST_HPATH       => "$root/bin/hpath",
        TEST_PBC         => "$root/bin/pbc",
        TEST_GREP        => which('grep'),
        TEST_FUNCTIONS   => "$root/fish/functions",
        TEST_COMPLETIONS => "$root/fish/completions",
        TERM             => 'dumb',
    };
}

sub fish {
    my ( $self, $body, $flags ) = @_;
    $flags //= [];
    return run_command(
        [ 'fish', '--no-config', @$flags, '-c', "$helpers\n$body" ],
        {
            cwd   => $self->{root},
            env   => $self->{env},
            check => 1,
        }
    );
}

sub sshv_preserves_remote_paths {
    my ($self) = @_;
    make_path("$self->{root}/project files");
    my $literal = q{project's $(touch injected); files};
    make_path("$self->{root}/$literal");
    $self->{env}{TEST_REMOTE_PATH} = $literal;
    my $result = fish( $self, <<'FISH' );
function ssh
    command sh -c "$argv[3]"
end
function nvim
    printf '%s\n' $argv
end
sshv server
sshv user@server 'project files'
sshv user@server 'project files/'
sshv server "$TEST_ROOT/project files"
sshv server /etc/hosts
sshv server "$TEST_REMOTE_PATH"
sshv 2>/dev/null
printf '%s\n' "$status"
sshv server first second 2>/dev/null
printf '%s\n' "$status"
FISH
    is(
        $result->{stdout},
        "--\nscp://server/\n--\nscp://user\@server/project files/\n--\nscp://user\@server/project files/\n"
          . "--\nscp://server/$self->{root}/project files/\n--\nscp://server//etc/hosts\n"
          . "--\nscp://server/$literal/\n1\n1\n",
        'remote directories gain a slash while files, quoted paths, and invalid calls remain correct'
    );
    ok( !-e "$self->{root}/injected", 'remote path metacharacters remain literal' );
}

sub sshv_expands_only_remote_home_prefixes {
    my ($self) = @_;
    my $home = "$self->{root}/remote home's \$(literal)";
    make_path( "$home/notes", "$self->{root}/\$HOME" );
    write_file( "$home/report's [draft].txt", 'remote file' );
    write_file( "$self->{root}/\$HOME/notes", 'literal variable path' );
    write_file( "$self->{root}/~someone",     'literal named tilde path' );
    $self->{env}{TEST_REMOTE_HOME} = $home;
    my $result = fish( $self, <<'FISH' );
function ssh
    HOME="$TEST_REMOTE_HOME" command sh -c "$argv[3]"
end
function nvim
    printf '%s\n' $argv
end
sshv server '~'
sshv server '~/'
sshv server '~/notes'
sshv server "~/report's [draft].txt"
sshv server '$HOME/notes'
sshv server '~someone'
FISH
    is(
        $result->{stdout},
        "--\nscp://server/~/\n--\nscp://server/~/\n--\nscp://server/~/notes/\n"
          . "--\nscp://server/~/report's [draft].txt\n--\nscp://server/\$HOME/notes\n"
          . "--\nscp://server/~someone\n",
        'remote home prefixes expand only for the probe while editor URLs and other paths stay literal'
    );
    is( $result->{stderr}, '', 'quoted remote home paths have no filesystem errors' );
}

sub sshv_stops_on_ssh_failure {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
function ssh
    printf 'ssh: Connection refused\n' >&2
    return 255
end
function nvim
    printf 'editor opened\n'
end
sshv server
printf '%s\n' "$status"
FISH
    is( $result->{stdout}, "255\n", 'SSH failure is returned without opening the editor' );
    is( $result->{stderr}, "ssh: Connection refused\n", 'the SSH diagnostic is preserved' );
}

sub sshv_stops_on_missing_paths {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
function ssh
    command sh -c "$argv[3]"
end
function nvim
    printf 'editor opened\n'
end
sshv server 'missing path'
printf '%s\n' "$status"
FISH
    like( $result->{stdout}, qr/\A[1-9][0-9]*\n\z/,
        'a missing remote path fails without opening the editor' );
    like(
        $result->{stderr},
        qr/missing path.*No such file|No such file.*missing path/,
        'the remote filesystem error is preserved'
    );
}

sub nvim_preserves_native_command_line_options {
    my ($self) = @_;
    $self->{env}{TEST_NVIM_WRAPPER} = "$root/fish/functions/nvim.fish";
    write_file( "$self->{root}/bin/nvim", '#!' . perl_executable() . "\n" . <<'PERL' );
use JSON::PP;
open my $log, '>>', "$ENV{TEST_ROOT}/nvim-calls" or die $!;
print {$log} encode_json(\@ARGV), "\n";
exit 23;
PERL
    chmod 0755, "$self->{root}/bin/nvim";
    my $result = fish( $self, <<'FISH' );
source "$TEST_NVIM_WRAPPER"
set -e NVIM
nvim -- 'outside file'
printf '%s\n' "$status"
set -gx NVIM "$TEST_ROOT/socket"
nvim -u NONE 'inside file'
printf '%s\n' "$status"
nvim +42 'inside file'
printf '%s\n' "$status"
FISH
    is_deeply(
        [ map { decode_json($_) } split /\n/, read_file("$self->{root}/nvim-calls") ],
        [ [ '--', 'outside file' ], [ '-u', 'NONE', 'inside file' ], [ '+42', 'inside file' ] ],
        'ordinary launches and native options reach Neovim unchanged'
    );
    is( $result->{stdout}, "23\n23\n23\n", 'native exit statuses are preserved' );
}

sub fd_defaults_respect_ignores_and_follow_symlinks {
    my ($self) = @_;
    plan skip_all => 'fd is needed to test filename search' unless which('fd');
    make_path( "$self->{root}/ignored", "$self->{root}/target" );
    write_file( "$self->{root}/.gitignore",    "ignored/\n" );
    write_file( "$self->{root}/.hidden",       'contents' );
    write_file( "$self->{root}/ignored/found", 'contents' );
    write_file( "$self->{root}/target/found",  'contents' );
    symlink 'target', "$self->{root}/link" or die $!;
    my $result = fish( $self, <<'FISH' );
fd --type file -- '^[.]|found' | sort
printf 'glob:\n'
fd -g '*found*' | sort
FISH
    is(
        $result->{stdout},
        ".gitignore\n.hidden\nlink/found\ntarget/found\nglob:\nlink/found\ntarget/found\n",
        'fd follows links and respects ignores outside Git, including hidden paths'
    );

    make_path("$self->{root}/.git");
    write_file( "$self->{root}/.git/found", 'contents' );
    $result = fish( $self, q{fd -g '*found*' | sort} );
    is( $result->{stdout}, "link/found\ntarget/found\n",
        'fd glob searches exclude .git and respect ignores' );
}

sub find_names_respect_ignores {
    my ($self) = @_;
    plan skip_all => 'fd is needed to test filename search' unless which('fd');
    make_path("$self->{root}/match-dir");
    write_file( "$self->{root}/.gitignore",         "ignored*\n" );
    write_file( "$self->{root}/ignored-match-file", 'contents' );
    write_file( "$self->{root}/match-file",         'contents' );
    write_file( "$self->{root}/.match-hidden",      'contents' );
    write_file( "$self->{root}/Match-upper",        'contents' );
    my $result = fish( $self, <<'FISH' );
fd -g '*match*' | sort
printf 'uppercase:\n'
fd -g '*Match*'
printf 'glob:\n'
fd -g 'match-?ile'
FISH
    is(
        $result->{stdout},
        ".match-hidden\nMatch-upper\nmatch-dir/\nmatch-file\nuppercase:\nMatch-upper\nglob:\nmatch-file\n",
        'fd finds files, directories and hidden entries with glob smart case while respecting ignores'
    );
}

sub rendezvous_routes_both_file_pickers {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
set -gx RENDEZVOUS_FISH "$TEST_ROOT/request"
function _fzf
    printf '%s\n' $argv
end
function commandline
    printf 'commandline:%s\n' "$(string join , -- $argv)"
end
for request in path-widget recents-widget exec
    set -g fish_bind_mode default
    printf '%s\n' "$request" > "$RENDEZVOUS_FISH"
    rendezvous
    printf '%s:%s\n' "$status" "$fish_bind_mode"
end
FISH
    is(
        $result->{stdout},
        "fzf-path-widget\n0:default\nfzf-recents-widget\n0:default\ncommandline:-f,execute\n0:insert\n",
        'rendezvous routes each picker request and enters Insert mode for execution'
    );
}

sub failed_rendezvous_preserves_mode {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
set -gx RENDEZVOUS_FISH "$TEST_ROOT/request"
function _fzf
    return 1
end
for mode in default insert
    set -g fish_bind_mode "$mode"
    rendezvous
    printf '%s:%s\n' "$status" "$fish_bind_mode"
    for request in '' unknown path-widget recents-widget
        set -g fish_bind_mode "$mode"
        printf '%s' "$request" > "$RENDEZVOUS_FISH"
        rendezvous
        printf '%s:%s\n' "$status" "$fish_bind_mode"
    end
    command rm "$RENDEZVOUS_FISH"
end
FISH
    is(
        $result->{stdout},
        "0:insert\n0:insert\n" . ( "1:default\n" x 3 ) . "0:insert\n0:insert\n" . ( "1:insert\n" x 3 ),
        'missing and empty requests enter Insert mode; unknown and cancelled requests preserve the mode'
    );
}

sub command_editor_status_controls_rendezvous {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
function edit_command_buffer
    test -z "$test_request"; or printf '%s' "$test_request" > "$RENDEZVOUS_FISH"
    return "$test_editor_status"
end
function commandline
    set -g executed yes
    return 0
end
function _fzf
    return 1
end
for mode in default insert
    for request in '' exec path-widget
        for editor_status in 0 7
            set -g test_request "$request"
            set -g test_editor_status "$editor_status"
            set -g fish_bind_mode "$mode"
            set -g executed no
            test_editor_binding
            printf '%s:%s:%s\n' "$status" "$fish_bind_mode" "$executed"
        end
    end
end
FISH
    is(
        $result->{stdout},
        "0:insert:no\n7:default:no\n0:insert:yes\n7:default:no\n1:default:no\n7:default:no\n"
          . "0:insert:no\n7:insert:no\n0:insert:yes\n7:insert:no\n1:insert:no\n7:insert:no\n",
        'editor success enters Insert mode while editor and picker failures preserve the mode'
    );
    is( $result->{stderr}, '', 'command editing reports no diagnostics' );
}

sub command_editor_preserves_insertion_positions {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
fish_vi_key_bindings
function edit_command_buffer
    printf '%s:%s\n' "$fish_bind_mode" "$fish_cursor_end_mode"
    return "$editor_status"
end
for code in 7 0
    set -g editor_status "$code"
    set -g fish_bind_mode default
    test_editor_binding
    printf '%s:%s:%s\n' "$status" "$fish_bind_mode" "$fish_cursor_end_mode"
end
FISH
    is(
        $result->{stdout},
        "default:exclusive\n7:default:inclusive\ndefault:exclusive\n0:insert:exclusive\n",
        'editing permits insertion positions and restores the proper cursor rule afterward'
    );
    is( $result->{stderr}, '', 'temporary cursor mode has no diagnostics' );
}

sub aliases_added_after_initialization_are_exported {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
set -eg diralis
diralis_add HOME
rendezvous_init; or exit 1
set -l original "$__rendezvous_dir"
set -g project "$TEST_ROOT"
diralis_add project; or exit 2
diralis_add project; or exit 3
fish --no-config -c 'printf "%s\n%s\n" "$DIRALIS" "$project"'
rendezvous_init; or exit 4
test "$original" = "$__rendezvous_dir"; or exit 5
FISH
    is(
        $result->{stdout},
        "HOME:project\n$self->{root}\n",
        'new aliases reach children without duplicating names or recreating the handoff directory'
    );
    is( $result->{stderr}, '', 'alias initialization has no diagnostics' );
}

sub realpath_failure_does_not_clear_the_clipboard {
    my ($self) = @_;
    write_file( "$self->{root}/clipboard", 'keep' );
    my $result = fish( $self, <<'FISH' );
function hpath
    command "$TEST_HPATH"
end
function pbc
    command "$TEST_PBC"
end
realpathc "$TEST_ROOT/missing-parent/file" 2>/dev/null
printf '%s\n' "$status"
FISH
    like( $result->{stdout}, qr/^[1-9][0-9]*\n$/, 'failed resolution returns a failing status' );
    is( read_file("$self->{root}/clipboard"), 'keep', 'pbc preserves the clipboard after failed resolution' );
}

sub realpath_success_preserves_spaces_and_leading_dashes {
    my ($self) = @_;
    write_file( "$self->{root}/-file with spaces", 'contents' );
    my $result = fish( $self, <<'FISH' );
function hpath
    command "$TEST_HPATH"
end
function pbc
    tee "$TEST_ROOT/clipboard"
end
realpathc '-file with spaces'
FISH
    is( $result->{stdout}, "$self->{root}/-file with spaces\n",  'resolved path is still printed' );
    is( read_file("$self->{root}/clipboard"), $result->{stdout}, 'the same complete path is copied' );
}

sub rgw_matches_indented_lines {
    my ($self)      = @_;
    my ($expansion) = $config =~ /^abbr -a --set-cursor rgw "([^"]+)"$/m;
    die "Missing rgw abbreviation\n" unless defined $expansion;
    $expansion =~ s/%/needle/;
    my $result = fish( $self, "printf '  needle\\nneedle\\n +needle\\n' | $expansion\n" );
    is( $result->{stdout}, "1:  needle\n", 'rgw matches indented lines' );
}

sub rootimg_treats_a_leading_dash_as_a_filename {
    my ($self) = @_;
    for my $paths (
        [ '-photo with spaces.png',               './-photo with spaces-root.png' ],
        [ 'photo with spaces.png',                './photo with spaces-root.png' ],
        [ "$self->{root}/-photo with spaces.png", "$self->{root}/-photo with spaces-root.png" ],
      )
    {
        $self->{env}{TEST_IMAGE} = $paths->[0];
        my $result = fish( $self, <<'FISH' );
function magick
    printf '%s\0' $argv > "$TEST_ROOT/magick-arguments"
end
rootimg "$TEST_IMAGE"
FISH
        is_deeply(
            [ split /\0/, read_file("$self->{root}/magick-arguments") ],
            [ '--', $paths->[0], '-resize', '50%', $paths->[1] ],
            "ImageMagick receives $paths->[0] unchanged after the option separator"
        );
        is( $result->{stderr}, '', 'the image path produces no option diagnostics' );
    }
}

sub grep_smart_case_respects_the_option_separator {
    my ($self) = @_;
    write_file( "$self->{root}/-FILE", "ME\n" );
    my $result = fish( $self, <<'FISH' );
function ggrep
    command "$TEST_GREP" $argv
end
printf '%s\n' -me -ME | grep -- -me
grep -e me -- -FILE
FISH
    is( $result->{stdout}, "1:-me\n2:-ME\n1:ME\n",
        'literal leading dashes and uppercase filenames keep smart case after the option separator' );
}

sub cd_preserves_options_and_literal_paths {
    my ($self) = @_;
    make_path( "$self->{root}/-", "$self->{root}/files" );
    write_file( "$self->{root}/--help",           '' );
    write_file( "$self->{root}/files/report.txt", '' );
    my $result = fish( $self, $startup . <<'FISH' );
function _cd
    printf '%s\n' "$(string join -- ' ' $argv)"
end
cd --
cd -
cd -- -
cd -h
cd --help
cd -- --help
cd files/report.txt
cd -- files/report.txt extra
cd files/report.txt extra
FISH
    is(
        $result->{stdout},
        "--\n-\n-- -\n-h\n--help\n-- .\n-- files\n-- files/report.txt extra\nfiles/report.txt extra\n",
        'cd handles a single file operand and forwards native arguments unchanged'
    );
}

sub mcd_rejects_multiple_arguments_before_creating_anything {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
mcd -m 700 newdir 2>/dev/null
printf '%s\n' "$status"
mcd first second 2>/dev/null
printf '%s\n' "$status"
mcd 2>/dev/null
printf '%s\n' "$status"
printf '%s\n' "$PWD"
FISH
    is( $result->{stdout}, "1\n1\n1\n$self->{root}\n",
        'invalid argument counts fail without changing directory' );
    ok( !-e "$self->{root}/-m 700 newdir" && !-e "$self->{root}/first second",
        'invalid arguments create no directories' );
}

sub occasional_helpers_load_lazily {
    my ($self) = @_;
    write_file( "$self->{root}/lines", "a\nlong\n" );
    make_path( "$self->{root}/config/fish", "$self->{root}/repo", "$self->{root}/super" );
    write_file( "$self->{root}/config/fish/config.fish", "set -g loaded yes\n" );
    my $result = fish( $self, $startup . <<'FISH' );
set -l autoload_path $fish_function_path
set fish_function_path $(string match -v -- "$TEST_FUNCTIONS" $fish_function_path)
for name in gby gbins up mcd biglines dirt _dirt realpathc reload noti colors gcd scd papp multicd
    functions -q "$name"; and exit 3
end
functions -q dt tabt; or exit 4
set fish_function_path $autoload_path
function git
    switch "$argv[1]"
        case hash-object
            echo empty-tree
        case diff-index
            printf '%s\t%s\t%s\n' - - binary.bin
        case rev-parse
            switch "$argv[2]"
                case --show-toplevel
                    echo "$TEST_ROOT/repo"
                case --show-superproject-working-tree
                    echo "$TEST_ROOT/super"
            end
        case apply
            test "$argv[2]" = --check; or return 1
            command cat > "$TEST_ROOT/applied"
    end
end
gby --invalid 2>/dev/null
test "$status" -eq 2; or exit 5
gbins; or exit 6
up 0; or exit 7
test "$(multicd ...)" = 'cd -- ../../'; or exit 23
cd -- "$TEST_ROOT/lines"; or exit 24
test "$PWD" = "$TEST_ROOT"; or exit 25
mcd newdir; or exit 8
test "$PWD" = "$TEST_ROOT/newdir"; or exit 9
function set_color
end
function less
    command cat
end
biglines "$TEST_ROOT/lines"; or exit 10
set -lx HOME "$TEST_ROOT/home"
mkdir -p "$HOME/code/team/dirty/.git"
function cdc
    echo 'main +'
end
function column
    command cat
end
dt; or exit 11
function history
end
reload; or exit 12
test "$loaded" = yes; or exit 13
function hpath
    command cat
end
function pbc
    command cat >/dev/null
end
realpathc "$TEST_ROOT/lines"; or exit 14
noti false >/dev/null 2>&1
test "$status" -eq 1; or exit 15
colors >/dev/null; or exit 16
gcd; or exit 17
test "$PWD" = "$TEST_ROOT/repo"; or exit 18
scd; or exit 19
test "$PWD" = "$TEST_ROOT/super"; or exit 20
function pbpaste
    printf 'patch\n'
end
papp --check; or exit 21
functions -q gby gbins up mcd biglines dirt _dirt realpathc reload noti colors gcd scd papp multicd; or exit 22
FISH
    is(
        $result->{stdout},
        "binary.bin\n4 long\n1 a\nteam/dirty\t+\n",
        'startup leaves occasional helpers unloaded and their first calls retain their behavior'
    );
    is( read_file("$self->{root}/applied"), "patch\n", 'autoloaded papp passes clipboard input to Git' );
}

sub gg_abbr_preserves_git_grep {
    my ($self)        = @_;
    my ($declaration) = $config =~ /^((?:abbrali|abbr -a) gg .*)$/m;
    die "Missing gg abbreviation\n" unless defined $declaration;
    my $result = fish( $self, "$startup\n$declaration\n" . <<'FISH' );
abbr --query gg; or exit 1
function git
    printf '%s\n' "$argv[1]"
end
function rg
    printf 'rg\n'
end
gg example
FISH
    is( $result->{stdout}, "grep\n",
        'gg remains callable as Git grep when startup registers the abbreviation' );
}

sub mcd_enters_one_literal_directory {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
mcd '-project name'; or exit 1
printf '%s\n' "$PWD"
FISH
    is(
        $result->{stdout},
        "$self->{root}/-project name\n",
        'a single leading-dash path with spaces is created and entered'
    );
    ok( -d "$self->{root}/-project name", 'the intended directory exists' );
}

sub reload_skips_history_merge_in_private_mode {
    my ($self) = @_;
    make_path("$self->{root}/config/fish");
    write_file( "$self->{root}/config/fish/config.fish", "set -g loaded yes\n" );
    my $result = fish( $self, <<'FISH', ['--private'] );
reload; or exit 1
printf '%s\n' "$loaded"
FISH
    is( $result->{stdout}, "yes\n", 'private reload still sources the configuration' );
    is( $result->{stderr}, '',      'private reload does not attempt the forbidden history merge' );
}

sub reload_merges_history_and_preserves_source_failures {
    my ($self) = @_;
    make_path("$self->{root}/config/fish");
    write_file( "$self->{root}/config/fish/config.fish", "set -g loaded yes\n" );
    my $result = fish( $self, <<'FISH' );
set -e fish_private_mode
function history
    printf '%s\n' $argv
end
reload; or exit 1
printf '%s\n' "$loaded"
FISH
    is( $result->{stdout}, "merge\nyes\n",
        'ordinary reload still merges history after sourcing configuration' );
    write_file( "$self->{root}/config/fish/config.fish", "return 7\n" );
    $result = fish( $self, <<'FISH' );
set -e fish_private_mode
function history
    printf 'unexpected merge\n'
end
reload
printf '%s\n' "$status"
FISH
    is( $result->{stdout}, "7\n", 'source failure is returned without running history merge' );
}

sub configured_temp_directory_is_aliased {
    my ($self) = @_;
    $self->{env}{TEST_DOTFILES} = $root;
    my ($registration) = $config =~ /^(diralis_add .+)$/m;
    my $result = fish( $self, $registration . "\n" . <<'FISH' );
set -p fish_function_path "$TEST_DOTFILES/fish/functions"
fish --no-config -c 'contains -- TMPDIR $(string split : -- "$DIRALIS"); or exit 1'; or exit
dirali "$TMPDIR/example"
FISH
    is( $result->{returncode}, 0, 'the configured temporary-directory alias reaches child processes' );
    is( $result->{stdout}, "\$TMPDIR/example\0", 'temporary paths use the automatically registered alias' );
}

sub fzf_picker_helpers_load_lazily {
    my ($self) = @_;
    $self->{env}{TEST_DOTFILES} = $root;
    my $result = fish( $self, <<'FISH' );
set -p fish_function_path "$TEST_DOTFILES/fish/functions"
set -g diralis
functions -q __fzf_defaults; and exit 1
dirali "$PWD" >/dev/null; or exit 2
functions -q __fzf_defaults; and exit 3
function rendezvous_init
end
function rendezvous
end
function test_widget
end
_fzf test_widget
functions -q __fzf_defaults fzf_path_widget; or exit 4
FISH
    is( $result->{returncode}, 0, $result->{stderr} );
}

sub alias_registration_updates_the_exported_name_list {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
set -eg diralis
diralis_add HOME
diralis_add test_late test_late
printf '%s\n' "$DIRALIS"
set -qx test_late; or exit 1
test -z "$test_late"
FISH
    is( $result->{stdout},     "HOME:test_late\n", 'registration immediately exports unique names' );
    is( $result->{returncode}, 0, 'unset aliases are marked exported before their values are assigned' );
}

sub alias_values_defined_later_keep_the_export_attribute {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
set -eg diralis
diralis_add HOME
diralis_add test_late
set -g test_late /first
sh -c 'printf "%s\n" "$test_late"'
set -g test_late /second
sh -c 'printf "%s\n" "$test_late"'
set -gu test_late /third
diralis_add test_late
sh -c 'printf "%s\n" "$test_late"'
FISH
    is( $result->{stdout}, "/first\n/second\n/third\n",
        'later assignments retain export and re-registration exports explicitly unexported values' );
}

sub alias_registration_appends_only_new_names {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
set -eg diralis
set -gx DIRALIS inherited:stale
diralis_add HOME first HOME
printf '%s\n' "$DIRALIS"
set -g changes 0
function name_changed --on-variable DIRALIS
    set -g changes "$(math "$changes + 1")"
end
diralis_add first HOME
diralis_add
printf '%s\n' "$changes"
diralis_add second second third
printf '%s\n' "$DIRALIS"
sh -c 'printf "%s\n" "$DIRALIS"'
printf '%s\n' "$(count $diralis)"
FISH
    is(
        $result->{stdout},
        "HOME:first\n0\nHOME:first:second:third\nHOME:first:second:third\n4\n",
        'fresh registration discards inherited names, preserves order, and does not rewrite duplicates'
    );
}

sub initialized_alias_exports_are_not_rewritten {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
set -eg diralis
diralis_add HOME
set -gx test_exported /existing
diralis_add test_exported
set -g changes 0
function name_changed --on-variable DIRALIS
    set -g changes "$(math "$changes + 1")"
end
function value_changed --on-variable test_exported
    set -g changes "$(math "$changes + 1")"
end
diralis_add HOME test_exported
diralis_add test_exported
rendezvous_init
rendezvous_init
printf '%s\n' "$changes"
FISH
    is( $result->{stdout}, "0\n", 'registration and initialization do not rewrite exported names or values' );
}

sub relative_directory_aliases_are_rejected {
    my ($self) = @_;
    my $result = fish( $self, <<'FISH' );
source "$TEST_FUNCTIONS/dirali.fish"
set -g diralis
set -g project relative
diralis_add project 2> "$TEST_ROOT/registration-error"
printf '%s\n' "$status"
contains -- project $diralis; and exit 1
set -g project "$TEST_ROOT"
diralis_add project
printf '%s\n' "$status"
set -g project relative
dirali "$TEST_ROOT/file" 2> "$TEST_ROOT/lookup-error"
printf '%s\n' "$status"
FISH
    is( $result->{stdout}, "1\n0\n1\n", 'registration and lookup reject relative aliases' );
    is(
        read_file("$self->{root}/registration-error"),
        "diralis_add: alias project requires an absolute path: relative\n",
        'registration explains the error'
    );
    is(
        read_file("$self->{root}/lookup-error"),
        "dirali: alias project requires an absolute path: relative\n",
        'retargeting an alias to a relative path is rejected'
    );
}

sub alias_reregistration_refreshes_resolved_paths {
    my ($self) = @_;
    make_path( "$self->{root}/first", "$self->{root}/second" );
    symlink 'first', "$self->{root}/logical" or die $!;
    my $result = fish( $self, <<'FISH' );
source "$TEST_FUNCTIONS/dirali.fish"
set -g diralis
set -g project "$TEST_ROOT/logical"
diralis_add project
dirali "$TEST_ROOT/first/file"
command rm -- "$project"
command ln -s second "$project"
diralis_add project
dirali "$TEST_ROOT/second/file"
set -g project "$TEST_ROOT/first"
dirali "$TEST_ROOT/first/file"
FISH
    is(
        $result->{stdout},
        "\$project/file\0" x 3,
        're-registration and changed values refresh resolved aliases'
    );
}

run_cases(
    {
        relative_directory_aliases_are_rejected         => \&relative_directory_aliases_are_rejected,
        alias_reregistration_refreshes_resolved_paths   => \&alias_reregistration_refreshes_resolved_paths,
        fd_defaults_respect_ignores_and_follow_symlinks => \&fd_defaults_respect_ignores_and_follow_symlinks,
        find_names_respect_ignores                      => \&find_names_respect_ignores,
        rendezvous_routes_both_file_pickers             => \&rendezvous_routes_both_file_pickers,
        failed_rendezvous_preserves_mode                => \&failed_rendezvous_preserves_mode,
        command_editor_status_controls_rendezvous       => \&command_editor_status_controls_rendezvous,
        command_editor_preserves_insertion_positions    => \&command_editor_preserves_insertion_positions,
        sshv_preserves_remote_paths                     => \&sshv_preserves_remote_paths,
        sshv_stops_on_ssh_failure                       => \&sshv_stops_on_ssh_failure,
        sshv_expands_only_remote_home_prefixes          => \&sshv_expands_only_remote_home_prefixes,
        sshv_stops_on_missing_paths                     => \&sshv_stops_on_missing_paths,
        nvim_preserves_native_command_line_options      => \&nvim_preserves_native_command_line_options,
        configured_temp_directory_is_aliased            => \&configured_temp_directory_is_aliased,
        fzf_picker_helpers_load_lazily                  => \&fzf_picker_helpers_load_lazily,
        alias_registration_updates_the_exported_name_list =>
          \&alias_registration_updates_the_exported_name_list,
        alias_registration_appends_only_new_names            => \&alias_registration_appends_only_new_names,
        alias_values_defined_later_keep_the_export_attribute =>
          \&alias_values_defined_later_keep_the_export_attribute,
        initialized_alias_exports_are_not_rewritten => \&initialized_alias_exports_are_not_rewritten,
        cd_preserves_options_and_literal_paths      => \&cd_preserves_options_and_literal_paths,
        mcd_rejects_multiple_arguments_before_creating_anything =>
          \&mcd_rejects_multiple_arguments_before_creating_anything,
        occasional_helpers_load_lazily                      => \&occasional_helpers_load_lazily,
        gg_abbr_preserves_git_grep                          => \&gg_abbr_preserves_git_grep,
        mcd_enters_one_literal_directory                    => \&mcd_enters_one_literal_directory,
        reload_skips_history_merge_in_private_mode          => \&reload_skips_history_merge_in_private_mode,
        reload_merges_history_and_preserves_source_failures =>
          \&reload_merges_history_and_preserves_source_failures,
        aliases_added_after_initialization_are_exported => \&aliases_added_after_initialization_are_exported,
        realpath_failure_does_not_clear_the_clipboard   => \&realpath_failure_does_not_clear_the_clipboard,
        realpath_success_preserves_spaces_and_leading_dashes =>
          \&realpath_success_preserves_spaces_and_leading_dashes,
        rgw_matches_indented_lines                    => \&rgw_matches_indented_lines,
        grep_smart_case_respects_the_option_separator => \&grep_smart_case_respects_the_option_separator,
        rootimg_treats_a_leading_dash_as_a_filename   => \&rootimg_treats_a_leading_dash_as_a_filename,
    },
    \&setup
);
