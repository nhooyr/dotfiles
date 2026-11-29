perl_files() {
	git ls-files --cached --others --exclude-standard -z |
		perl -0ne '
			chomp;
			next unless -f && !-l;
			unless (/\.(?:pl|pm|t)\z/) {
				next unless -x;
				open my $file, "<", $_ or die "$_: $!\n";
				read $file, my $header, 128 or next;
				next unless $header =~ m{\A#![^\n]*[\h/]perl(?:[\h\n]|\z)};
			}
			print "./$_\0";
		'
}
