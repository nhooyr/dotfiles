use strict;
use warnings;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

sub restore_microphone {
    my $dir = tempdir( 'aqair-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    local $ENV{PATH} = "$dir:/usr/bin:/bin";
    write_file( "$dir/SwitchAudioSource", <<'SH' );
#!/bin/sh
case "$*" in
'-t input -c') cat mic ;;
'-t input -a') cat inputs ;;
'-t input -s '*) echo "$4" >mic; echo "$4" >>changes ;;
*) echo "Unexpected audio command: $*" >>changes; exit 1 ;;
esac
SH
    write_file( "$dir/sleep", <<'SH' );
#!/bin/sh
read -r count <polls
count=$((count + 1))
echo "$count" >polls
case "$count" in
1) echo 'USB Microphone' >mic ;;
2) echo aqair >mic ;;
3) echo 'MacBook Pro Microphone' >inputs; echo aqair >mic ;;
esac
SH
    chmod 0755, "$dir/$_" or die $! for qw(SwitchAudioSource sleep);
    my $display = 'Studio Display XDR Microphone';
    my $laptop  = 'MacBook Pro Microphone';
    write_file( "$dir/inputs", "$laptop\n$display\n" );
    write_file( "$dir/mic",    "aqair\n" );
    write_file( "$dir/polls",  "0\n" );
    run_command( ["$FindBin::Bin/../bin/aqair-on-connect.sh"], { cwd => $dir, check => 1 } );
    is(
        read_file("$dir/changes"),
        "$display\n$display\n$laptop\n",
        'restores the preferred mic after each takeover, respects USB input and handles display removal'
    );
}

run_cases( { restore_microphone => \&restore_microphone } );
