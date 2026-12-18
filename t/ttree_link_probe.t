#============================================================= -*-perl-*-
#
# t/ttree_link_probe.t
#
# Run t/ttree_link.t where links do not work as it expects: where
# symlink() fails without dying (Windows without the right to create
# symbolic links), and where link() is not implemented (Haiku).  The
# tests that need them must be skipped there, not die.
#
# This is free software; you can redistribute it and/or modify it
# under the same terms as Perl itself.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib );

use Config;
use File::Spec;
use File::Temp qw( tempdir );
use FindBin qw( $Bin );
use Test::More;

plan skip_all => 'AppConfig is required for ttree'
    unless eval { require AppConfig; 1 };

my $test = File::Spec->catfile($Bin, 'ttree_link.t');

# code run before the test file is compiled, and the output expected
my %platform = (
    'symlink fails' => [
        '*CORE::GLOBAL::symlink = sub { $! = 1; return 0 }',
        qr/^1\.\.0 # SKIP symbolic links are not supported/m,
    ],
    'link is unimplemented' => [
        '*CORE::GLOBAL::link = sub { die "The link function is unimplemented\n" }',
        qr/^ok 12 # skip hard links are not supported/m,
    ],
);

my $dir = tempdir( CLEANUP => 1 );

# ttree_link.t skips everything where real symbolic links cannot be
# created, so it never gets as far as the hard link test there
delete $platform{ 'link is unimplemented' }
    unless eval { symlink('target', "$dir/link") };

plan tests => 3 * keys %platform;

local $ENV{ PERL5LIB } = join($Config{ path_sep }, @INC);

foreach my $name (sort keys %platform) {
    my ($override, $expect) = @{ $platform{ $name } };
    # the override must be in place before the test file is compiled
    my $script = File::Spec->catfile($dir, 'run.pl');
    open(my $fh, '>', $script) || die "$script: $!\n";
    print $fh "BEGIN { $override }\n",
              'do $ARGV[0]; die $@ if $@;', "\n";
    close($fh);
    my $output = qx{"$^X" "$script" "$test" 2>&1};
    is( $?, 0, "$name: test exits without error" )
        || diag($output);
    unlike( $output, qr/^not ok/m, "$name: no test fails" );
    like( $output, $expect, "$name: tests that need it are skipped" );
}
