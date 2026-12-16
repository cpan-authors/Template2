#!/usr/bin/perl -w
#============================================================= -*-perl-*-
#
# t/ttree_preserve_mode.t
#
# Test that ttree --preserve keeps the setuid, setgid and sticky bits of
# a source file only when it could also give the output file the source
# file's owner; otherwise only the rwx bits are applied.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ./blib/lib ../blib/lib ./blib/arch ../blib/arch );
use Test::More;
use File::Temp qw( tempdir );

# chown() fails as it does for an unprivileged user given another's file
our $CHOWN_FAILS = 0;
BEGIN {
    *CORE::GLOBAL::chown = sub { $CHOWN_FAILS ? 0 : CORE::chown(@_) };
}

BEGIN {
    plan skip_all => 'AppConfig is required for ttree'
        unless eval { require AppConfig; 1 };
}

use Template::App::ttree;

plan skip_all => 'needs Unix file permissions'
    if $^O eq 'MSWin32' || $^O eq 'cygwin';

# the mode is set last, as writing to a file may clear its setuid bit
sub write_file {
    my ($path, $text, $mode) = @_;
    open(my $fh, '>', $path) or die "$path: $!";
    print $fh $text;
    close($fh) or die "$path: $!";
    chmod($mode, $path) or die "chmod($path): $!";
}

# all twelve mode bits, so that a special bit left on a file shows up
sub mode { sprintf '%04o', (stat(shift))[2] & 07777 }

my $tmp = tempdir(CLEANUP => 1);
mkdir "$tmp/$_" or die "$tmp/$_: $!" for qw( src dest dest2 );

# an empty config file of our own keeps the user's ~/.ttreerc out of this
write_file("$tmp/ttreerc", '', 0644);
local $ENV{ TTREERC } = "$tmp/ttreerc";

# one template to be processed, two files for the copy list
write_file("$tmp/src/page.html", "hello [% 'world' %]\n", 04755);
write_file("$tmp/src/logo.png",  "image\n",               04750);
write_file("$tmp/src/plain.png", "image\n",               0640);

plan skip_all => 'cannot set the setuid bit on a file here'
    unless mode("$tmp/src/page.html") eq '4755'
        && mode("$tmp/src/logo.png")  eq '4750';

sub run_ttree {
    my $dest = shift;
    local @ARGV = ('--preserve', '--copy=\.png$', "--src=$tmp/src", "--dest=$dest");
    local $SIG{ __WARN__ } = sub { };
    Template::App::ttree->new->run;
}

{
    local $CHOWN_FAILS = 1;
    run_ttree("$tmp/dest");
}

ok(-f "$tmp/dest/page.html", 'template was processed');
ok(-f "$tmp/dest/logo.png",  'file was copied');
is(mode("$tmp/dest/page.html"), '0755',
   'chown failed: processed file has the rwx bits only');
is(mode("$tmp/dest/logo.png"),  '0750',
   'chown failed: copied file has the rwx bits only');
is(mode("$tmp/dest/plain.png"), '0640',
   'copied file keeps ordinary permissions as they are');

run_ttree("$tmp/dest2");

is(mode("$tmp/dest2/page.html"), '4755',
   'chown worked: processed file keeps the setuid bit');
is(mode("$tmp/dest2/logo.png"),  '4750',
   'chown worked: copied file keeps the setuid bit');

done_testing();
