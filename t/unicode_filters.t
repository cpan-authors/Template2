#============================================================= -*-perl-*-
#
# t/unicode_filters.t
#
# Test that case-changing filters (upper, lower, ucfirst, lcfirst) work
# correctly with Unicode characters, leave undecoded UTF-8 byte strings
# alone, and don't produce wide character warnings.  See GH #137.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib );
use Test::More tests => 24;
use Template;

my $tt = Template->new();

# Process $template with { s => $input } and return the output along
# with any warnings raised along the way.
sub run_filter {
    my ($template, $input) = @_;
    my @warnings;
    local $SIG{__WARN__} = sub { push @warnings, $_[0] };
    my $out;
    $tt->process(\$template, { s => $input }, \$out)
        || die $tt->error();
    return ($out, \@warnings);
}

# Return a character string with the UTF8 flag on, as a string decoded
# from input would be.
sub decoded {
    my $s = shift;
    utf8::upgrade($s);
    return $s;
}

# Decoded Latin-1 characters (e.g. accented letters)
{
    my ($out) = run_filter("[% FILTER upper %][% s %][% END %]", decoded("caf\x{e9}"));
    is($out, "CAF\x{c9}", 'upper filter handles decoded Latin-1 e-acute');
}

{
    my ($out) = run_filter("[% FILTER lower %][% s %][% END %]", decoded("CAF\x{c9}"));
    is($out, "caf\x{e9}", 'lower filter handles decoded Latin-1 E-acute');
}

{
    my ($out) = run_filter("[% s | ucfirst %]", decoded("\x{e9}cole"));
    is($out, "\x{c9}cole", 'ucfirst handles decoded Latin-1 e-acute');
}

{
    my ($out) = run_filter("[% s | lcfirst %]", decoded("\x{c9}COLE"));
    is($out, "\x{e9}COLE", 'lcfirst handles decoded Latin-1 E-acute');
}

# Wide characters (codepoints > 0xFF) — these triggered the warning in GH #137
# Cyrillic де (U+0434 U+0435) / ДЕ (U+0414 U+0415)
{
    my ($out, $warnings) = run_filter("[% FILTER upper %][% s %][% END %]", "\x{434}\x{435}");
    is($out, "\x{414}\x{415}", 'upper filter handles Cyrillic');
    is(scalar @$warnings, 0, 'no warnings from upper filter on Cyrillic');
}

{
    my ($out, $warnings) = run_filter("[% FILTER lower %][% s %][% END %]", "\x{414}\x{415}");
    is($out, "\x{434}\x{435}", 'lower filter handles Cyrillic');
    is(scalar @$warnings, 0, 'no warnings from lower filter on Cyrillic');
}

{
    my ($out, $warnings) = run_filter("[% s | ucfirst %]", "\x{434}\x{435}");
    is($out, "\x{414}\x{435}", 'ucfirst handles Cyrillic');
    is(scalar @$warnings, 0, 'no warnings from ucfirst on Cyrillic');
}

{
    my ($out, $warnings) = run_filter("[% s | lcfirst %]", "\x{414}\x{415}");
    is($out, "\x{434}\x{415}", 'lcfirst handles Cyrillic');
    is(scalar @$warnings, 0, 'no warnings from lcfirst on Cyrillic');
}

# Undecoded UTF-8 byte strings must pass through unchanged: case-mapping
# the individual bytes would corrupt the encoding or create wide characters.
{
    # bytes of Cyrillic "Де"
    my $bytes = "\xd0\x94\xd0\xb5";
    for my $filter (qw( upper lower ucfirst lcfirst )) {
        my ($out, $warnings) = run_filter("[% s | $filter %]", $bytes);
        is($out, $bytes, "$filter leaves UTF-8 bytes unchanged");
        is(scalar @$warnings, 0, "no warnings from $filter on UTF-8 bytes");
    }
}

{
    # bytes of "µg" (U+00B5 MICRO SIGN uppercases to U+039C if decoded)
    my ($out, $warnings) = run_filter("[% s | upper %]", "\xc2\xb5g");
    is($out, "\xc2\xb5G", 'upper only changes ASCII in UTF-8 byte string');
    is(scalar @$warnings, 0, 'no warnings from upper on UTF-8 micro sign');
}

# ASCII still works as before
{
    my ($out) = run_filter("[% FILTER upper %]hello world[% END %]");
    is($out, 'HELLO WORLD', 'upper filter still works for ASCII');
}

{
    my ($out) = run_filter("[% FILTER lower %]HELLO WORLD[% END %]");
    is($out, 'hello world', 'lower filter still works for ASCII');
}
