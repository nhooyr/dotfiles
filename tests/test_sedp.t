use strict;
use warnings;
use utf8;
use FindBin;
use lib $FindBin::Bin;
use TestHelpers;
use Test::More;

my $program = absolute_path("$FindBin::Bin/../bin/sedp");

sub setup {
    my ($self) = @_;
    $self->{directory} = tempdir( 'sedp-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
}

sub sedp {
    my ( $self, $input, @arguments ) = @_;
    return run_command( [ $program, @arguments ], { cwd => $self->{directory}, input => $input, check => 1 } )
      ->{stdout};
}

sub perl_patterns_and_sed_replacements {
    my ($self) = @_;
    my $input = "error 12 ERROR 34\n";
    is(
        sedp( $self, $input, '-e', 's/(?<=error)\s+(\d+)/ [\1]/g' ),
        "error [12] ERROR [34]\n",
        'Perl lookbehind and smart case work with sed capture references'
    );
    is( sedp( $self, $input, 's/ERROR/[&]/g' ), "error 12 [ERROR] 34\n", 'uppercase patterns match exactly' );
    is( sedp( $self, $input, 's/ERROR/[&]/ig' ), "[error] 12 [ERROR] 34\n", 'i overrides smart case' );
    is( sedp( $self, 'É é',  's/é/letter/' ),    'letter é', 'first-match substitution supports Unicode' );
    is( sedp( $self, 'a/b',  '-e', 's/[/]/-/g', '-e', 's#-#\&#' ),
        'a&b', 'character classes, alternate delimiters, and literal ampersands work' );
    is(
        sedp( $self, 'foo foobar', 's/foo(bar)?/[\1](&)/g' ),
        '[](foo) [bar](foobar)',
        'optional captures expand to empty strings when absent'
    );
    is(
        sedp( $self, 'old/path OLD/PATH', '-e', join( "\x1f", 's', 'old/(path)', 'new/\1', 'g' ) ),
        'new/path new/PATH',
        'the unit separator works as a delimiter'
    );
}

sub backups_are_optional {
    my ($self) = @_;
    my $file   = "$self->{directory}/with space";
    my $other  = "$self->{directory}/unmatched";
    write_file( $file,  "Keep\nError 12" );
    write_file( $other, "Keep\n" );
    is(
        sedp( $self, undef, 's/error/fixed/g', $file ),
        "Keep\nfixed 12",
        'ordinary use prints the edited text'
    );
    is( read_file($file), "Keep\nError 12", 'ordinary use leaves the file intact' );
    sedp( $self, undef, '-i.bak', 's/error/fixed/g', $file, $other );
    is( read_file($file),       "Keep\nfixed 12", 'in-place editing preserves a missing final newline' );
    is( read_file("$file.bak"), "Keep\nError 12", 'the backup contains the original' );
    ok( !-e "$other.bak", 'unmatched files have no backup' );
    sedp( $self, undef, '-i', 's/fixed/done/', $file );
    is( read_file($file),       "Keep\ndone 12",  'bare -i edits the file' );
    is( read_file("$file.bak"), "Keep\nError 12", 'bare -i leaves the existing backup intact' );
}

sub help {
    my ($self) = @_;
    for my $option ( '-h', '--help' ) {
        like( sedp( $self, undef, $option ), qr/^Usage: sedp\b/, 'help prints usage' );
    }
}

run_cases(
    {
        perl_patterns_and_sed_replacements => \&perl_patterns_and_sed_replacements,
        backups_are_optional               => \&backups_are_optional,
        help                               => \&help,
    },
    \&setup
);
