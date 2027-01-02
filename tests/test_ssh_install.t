use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $root = absolute_path("$FindBin::Bin/..");

sub setup {
    my ($self) = @_;
    $self->{temporary} = tempdir( 'ssh-install-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    my $source = absolute_path( $self->{temporary} ) . '/source';
    make_path( "$source/ssh", "$source/bin" );
    copy_preserve( "$root/ssh/$_", "$source/ssh/$_" ) for qw(install.sh 00-sshd-publickey.conf);
    copy_preserve( "$root/bin/$_", "$source/bin/$_" ) for qw(dotln hpath);
    write_file( "$source/ssh/$_", "fixture\n" ) for qw(config allowed_signers);
    write_file( "$source/bin/sudo", <<'SH' );
#!/bin/sh
set -eu
[ "$#" -eq 3 ]
[ "$1" = cp ]
[ "${3%/}" = /etc/ssh/sshd_config.d ]
cp "$2" "$HOME/"
SH
    chmod 0755, "$source/bin/sudo" or die $!;
    $self->{source} = $source;
    $self->{env}    = { %ENV, HOME => "$self->{temporary}/home", NO_OVERWRITE => '' };
}

sub installs_links_and_permissions {
    my ($self) = @_;
    my $ssh    = "$self->{env}{HOME}/.ssh";
    my $policy = "$self->{env}{HOME}/00-sshd-publickey.conf";
    for my $refresh ( 0, 1 ) {
        if ($refresh) {
            write_file( "$self->{temporary}/previous", '' );
            for my $name (qw(config allowed_signers)) {
                unlink "$ssh/$name" or die $!;
                symlink "$self->{temporary}/previous", "$ssh/$name" or die $!;
            }
            chmod 0755, $ssh or die $!;
            write_file( $policy, "AuthenticationMethods any\n" );
        }
        chmod 0644, "$self->{source}/ssh/config" or die $!;
        my $result = run_command( ["$self->{source}/ssh/install.sh"],
            { cwd => $self->{temporary}, env => $self->{env} } );
        is( $result->{returncode}, 0, "installation from another directory succeeds: $result->{stderr}" );
        is( readlink("$ssh/$_"),   "$self->{source}/ssh/$_", "links $_ to the current checkout" )
          for qw(config allowed_signers);
        like( read_file($policy), qr/^AuthenticationMethods\s+publickey\s*$/im, 'requires SSH public keys' );
        ok( -d "$ssh/sockets", 'creates the socket directory' );
        is( ( stat $ssh )[2] & 0777,                         0700, 'keeps the SSH directory private' );
        is( ( stat "$self->{source}/ssh/config" )[2] & 0777, 0600, 'keeps the SSH config private' );
    }
}

sub help_and_invalid_arguments_do_not_install {
    my ($self) = @_;
    my $installer = "$self->{source}/ssh/setup-ssh";
    symlink 'install.sh', $installer or die $!;
    for my $flag (qw(-h --help)) {
        my $result = run_command( [ $installer, $flag ], { env => $self->{env} } );
        is( $result->{returncode}, 0, "$flag succeeds" );
        like( $result->{stdout}, qr/^Usage: setup-ssh\b/, "$flag uses the invoked name" );
    }
    my $result = run_command( [ $installer, '--invalid' ], { env => $self->{env} } );
    is( $result->{returncode}, 2, 'rejects unknown arguments' );
    ok( !-e $self->{env}{HOME}, 'help and invalid arguments leave the home directory untouched' );
}

run_cases(
    {
        installs_links_and_permissions            => \&installs_links_and_permissions,
        help_and_invalid_arguments_do_not_install => \&help_and_invalid_arguments_do_not_install,
    },
    \&setup
);
