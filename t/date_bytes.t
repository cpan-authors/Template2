#============================================================= -*-perl-*-
#
# t/date_bytes.t
#
# Tests how the Date plugin flags locale strftime bytes on perl < 5.22:
# valid UTF-8 is decoded, other bytes (an ANSI code page on MSWin32)
# are left as plain bytes (GH #466).
#
#========================================================================

use strict;
use warnings;

use lib qw( ./lib ../lib );

use Test::More;
use Template::Plugin::Date;

# Latin-1 bytes for "mercredi été", as strftime returns them on MSWin32
my $latin1 = "mercredi \xe9t\xe9";
my $str    = $latin1;
Template::Plugin::Date::_decode_utf8_bytes($str);
ok( !utf8::is_utf8($str), 'non-UTF-8 bytes do not get the UTF-8 flag' );
is( $str, $latin1, 'non-UTF-8 bytes are unchanged' );

my $stripped = eval { (my $s = $str) =~ s/[\n\r]*\Z//mg; 1 };
ok( $stripped, 'the Template::Test trailing newline strip survives' )
    or diag $@;

# UTF-8 bytes for "среда" (Wednesday in Russian)
my $utf8 = "\xd1\x81\xd1\x80\xd0\xb5\xd0\xb4\xd0\xb0";
Template::Plugin::Date::_decode_utf8_bytes($utf8);
ok( utf8::is_utf8($utf8), 'valid UTF-8 bytes get the UTF-8 flag' );
is( $utf8, "\x{441}\x{440}\x{435}\x{434}\x{430}", 'valid UTF-8 bytes are decoded' );

my $ascii = 'Wednesday';
Template::Plugin::Date::_decode_utf8_bytes($ascii);
is( $ascii, 'Wednesday', 'ASCII is unchanged' );

done_testing;
