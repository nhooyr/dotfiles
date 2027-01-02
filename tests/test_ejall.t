use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $source = absolute_path("$FindBin::Bin/../fish/functions/ejall.fish");

sub setup {
    my ($self) = @_;
    my $dir = $self->{temporary} = tempdir( 'ejall-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    write_file( "$dir/diskutil", <<'SH' );
#!/bin/sh
case "$*" in
'list -plist external') cat external.json ;;
'list external physical') cat physical ;;
'eject '*)
    printf '%s\n' "$2" >> ejections
    case "$2" in
        /dev/disk5) printf 'Volume is busy\n' >&2; exit 1 ;;
        /dev/disk4) printf 'Disk %s ejected\n' "$2" ;;
        *) printf 'Disk %s ejected\n' "${2#/dev/}" ;;
    esac
    ;;
*) exit 2 ;;
esac
SH
    chmod 0755, "$dir/diskutil" or die $!;
}

sub eject {
    my ( $self, $containers, @disks ) = @_;
    my $dir = $self->{temporary};
    write_file( "$dir/external.json", encode_json( { AllDisksAndPartitions => $containers } ) );
    write_file( "$dir/physical", join '', map { "/dev/$_ (external, physical):\n" } @disks );
    return run_command(
        [ 'fish', '--no-config', '-c', <<'FISH', '--', $source ],
source "$argv[1]"
function plutil
    cat
end
ejall
FISH
        { cwd => $dir, env => { %ENV, PATH => "$dir:$ENV{PATH}" } }
    );
}

sub labels_only_the_ejected_disks {
    my ($self) = @_;
    my $containers = [
        {
            APFSPhysicalStores => [ { DeviceIdentifier => 'disk4s2' } ],
            APFSVolumes        =>
              [ { MountPoint => q{/Volumes/Sam's A&B | SSD\1} }, { MountPoint => '/Volumes/Backup' } ]
        },
        {
            APFSPhysicalStores => [ { DeviceIdentifier => 'disk6s1' } ],
            APFSVolumes        =>
              [ { VolumeName => 'Photos', MountPoint => '/Volumes/Photos 1' }, { VolumeName => 'Offline' } ]
        },
        {
            APFSPhysicalStores => [ { DeviceIdentifier => 'disk8' } ],
            APFSVolumes        => [ { MountPoint       => '/System/Developer' } ]
        },
    ];
    my $result = eject( $self, $containers, qw(disk4 disk6 disk40) );
    is( $result->{returncode}, 0, $result->{stderr} );
    is_deeply(
        [ sort split /\n/, $result->{stdout} ],
        [
            'Disk /Volumes/Photos 1 ejected',
            q{Disk /Volumes/Sam's A&B | SSD\1, /Volumes/Backup ejected},
            'Disk disk40 ejected'
        ],
        'uses actual APFS mount paths and leaves unknown disk IDs alone'
    );
    is_deeply(
        [ sort split /\n/, read_file("$self->{temporary}/ejections") ],
        [qw(/dev/disk4 /dev/disk40 /dev/disk6)],
        'only external physical disks are ejected, once each'
    );
}

sub preserves_ejection_failures {
    my ($self) = @_;
    my $result = eject( $self, [], qw(disk5 disk6) );
    isnt( $result->{returncode}, 0, 'the output filter preserves ejection failure' );
    is( $result->{stdout}, "Disk disk6 ejected\n", 'only reports successful ejections' );
    like( $result->{stderr}, qr/Volume is busy/, 'preserves diskutil diagnostics' );
}

run_cases(
    {
        labels_only_the_ejected_disks => \&labels_only_the_ejected_disks,
        preserves_ejection_failures   => \&preserves_ejection_failures,
    },
    \&setup
);
