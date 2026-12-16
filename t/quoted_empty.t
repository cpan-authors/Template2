#============================================================= -*-perl-*-
#
# t/quoted_empty.t
#
# Test double-quoted strings which hold a '$' but leave nothing to
# interpolate, e.g. "$" and "${ }".  Each must compile to an empty Perl
# string, so that a following '/' stays a TT operator.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib );
use Test::More tests => 16;
use Template;

my $tt = Template->new({ EVAL_PERL => 0 });

my $vars = {
    nargs => sub { scalar @_ },
};

my @empty = ('"$"', '"${ }"', '"${;}"');

# on its own the string is a value: the empty string
foreach my $empty (@empty) {
    my $out = '';
    ok($tt->process(\"[[% $empty %]]", $vars, \$out), "$empty compiles")
        || diag $tt->error;
    is($out, '[]', "$empty is an empty string");
}

# ...and it holds its position as an operand, a value and an argument
my %expect = (
    q{[% "$" _ 'a' _ "${ }" %]}        => 'a',
    q{[% x = "$"; x.defined %]}        => '1',
    q{[% nargs('a', "$", 'b') %]}      => '3',
    q{[% "$" == '' ? 'eq' : 'ne' %]}   => 'eq',
);
foreach my $text (sort keys %expect) {
    my $out = '';
    $tt->process(\$text, $vars, \$out) || diag $tt->error;
    is($out, $expect{ $text }, $text);
}

# an operator following the string remains a TT operator: here a division
# by a (non-numeric) string, which Perl must not take for a pattern match
our $injected;
sub injected { $injected++ }

foreach my $empty (@empty) {
    my $out = '';
    $injected = 0;
    local $SIG{__WARN__} = sub { };     # non-numeric operands
    my $ok = $tt->process(
        \"[% $empty / '|(?{ main::injected() })|' / -1 %]", $vars, \$out
    );
    ok(! $injected, "text after $empty is not executed as Perl");
    ok(! $ok && $tt->error =~ /division by zero/, "$empty / 'text' is a division")
        || diag "output: $out, error: ", $tt->error || '<none>';
}
