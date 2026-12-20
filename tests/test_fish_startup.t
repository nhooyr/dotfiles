use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $root = absolute_path("$FindBin::Bin/..");

sub setup {
    my ($self) = @_;
    $self->{temporary} = tempdir( 'fish-startup-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my $temp = $self->{temporary};
    $self->{brew} = "$temp/homebrew";
    make_path( "$temp/dotfiles/fish", "$temp/home", "$self->{brew}/bin", "$self->{brew}/sbin" );
    my $config = read_file("$root/fish/config.fish");
    $config =~ s{\Q/opt/homebrew\E}{$self->{brew}}g;
    write_file( "$temp/dotfiles/fish/config.fish", $config );

    for my $command (qw(brew tabs)) {
        write_file( "$self->{brew}/bin/$command", <<'SH' );
#!/bin/sh
printf '%s\n' "$0" >> "$TEST_CALLS"
exit 99
SH
        chmod 0755, "$self->{brew}/bin/$command" or die $!;
    }
    write_file( "$temp/__ssh_keychain_loaded", '' );
    $self->{env} = {
        ( map { $_ => $ENV{$_} } grep { !/^HOMEBREW_/ && $_ ne 'MANPATH' && $_ ne 'INFOPATH' } keys %ENV ),
        HOME            => "$temp/home",
        PATH            => "$self->{brew}/bin:$ENV{PATH}",
        TMPDIR          => $temp,
        XDG_CONFIG_HOME => "$temp/config",
        XDG_DATA_HOME   => "$temp/data",
        TEST_CONFIG     => "$temp/dotfiles/fish/config.fish",
        TEST_CALLS      => "$temp/calls",
        TEST_OUTPUT     => "$temp/environment.json",
        TEST_PERL       => perl_executable(),
        TERM            => 'dumb',
    };
}

sub startup {
    my ($self) = @_;
    my $script = <<'FISH';
source "$TEST_CONFIG"; or exit "$status"
source "$TEST_CONFIG"; or exit "$status"
command "$TEST_PERL" -MJSON::PP -e 'print encode_json({map {$_ => $ENV{$_}} qw(HOMEBREW_PREFIX HOMEBREW_CELLAR HOMEBREW_REPOSITORY MANPATH INFOPATH PATH)})' > "$TEST_OUTPUT"
FISH
    my $result = run_command( [ 'fish', '--no-config', '-c', $script ],
        { cwd => $self->{temporary}, env => $self->{env}, check => 1 } );
    is( $result->{stderr}, '', 'startup has no diagnostics' );
    ok( !-e $self->{env}{TEST_CALLS}, 'startup does not invoke brew or tabs' );
    my $env = decode_json( read_file( $self->{env}{TEST_OUTPUT} ) );
    is( $env->{$_}, $self->{env}{$_}, "leaves $_ unchanged" )
      for qw(HOMEBREW_PREFIX HOMEBREW_CELLAR HOMEBREW_REPOSITORY MANPATH INFOPATH);
    return $env;
}

sub fresh_environment {
    my ($self) = @_;
    my $env    = startup($self);
    my @path   = grep { $_ eq "$self->{brew}/bin" || $_ eq "$self->{brew}/sbin" } split /:/, $env->{PATH};
    is_deeply(
        \@path,
        [ "$self->{brew}/bin", "$self->{brew}/sbin" ],
        'reloading keeps Homebrew paths in order without duplicates'
    );
}

sub existing_search_paths {
    my ($self) = @_;
    $self->{env}{MANPATH}  = '::/custom/man::';
    $self->{env}{INFOPATH} = '/custom/info:/other/info';
    startup($self);
}

sub inherited_environment {
    my ($self) = @_;
    $self->{env}{HOMEBREW_PREFIX}     = '/inherited/brew';
    $self->{env}{HOMEBREW_CELLAR}     = '/inherited/cellar';
    $self->{env}{HOMEBREW_REPOSITORY} = '/inherited/repository';
    $self->{env}{MANPATH}             = '/inherited/man';
    $self->{env}{INFOPATH}            = '/inherited/info';
    startup($self);
}

run_cases(
    {
        fresh_environment     => \&fresh_environment,
        existing_search_paths => \&existing_search_paths,
        inherited_environment => \&inherited_environment,
    },
    \&setup
);
