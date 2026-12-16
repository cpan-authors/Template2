#============================================================= -*-perl-*-
#
# t/quoted_backslash.t
#
# Test single-quoted strings that end in a backslash, e.g. 'a\'.  Such a
# string must compile to a complete Perl string whose value is a\, and the
# template text after the directive must stay text.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib );
use Test::More tests => 33;
use Template;
use Template::Parser;

# NOTE: backslashes are written twice in all q{ } and q! ! strings below:
# q{'a\\'} is the template text 'a\' and q{'a\\\\'} is the text 'a\\'.

my $parser = Template::Parser->new();

# strings that are complete already must not be altered
foreach my $text (
    q{'a'},
    q{'a\\\\'},             # 'a\\'
    q{'a\\'b'},             # 'a\'b'
    q{'a\\\\\\'b'},         # 'a\\\'b'
    q{'\\d+\\.'},           # '\d+\.'
    q{'a\\b'},              # 'a\b'
) {
    is_deeply( $parser->tokenise_directive($text), [ LITERAL => $text ],
               "$text is unchanged" );
}

# an odd number of backslashes at the end gets one more
foreach my $test (
    [ q{'a\\'},             q{'a\\\\'}          ],  # 'a\'     => 'a\\'
    [ q{'\\'},              q{'\\\\'}           ],  # '\'      => '\\'
    [ q{'a\\\\\\'},         q{'a\\\\\\\\'}      ],  # 'a\\\'   => 'a\\\\'
    [ q{'a\\'b\\'},         q{'a\\'b\\\\'}      ],  # 'a\'b\'  => 'a\'b\\'
    [ qq{'a\n\\'},          qq{'a\n\\\\'}       ],  # with a newline inside
) {
    my ($text, $expect) = @$test;
    (my $name = $text) =~ s/\n/\\n/g;
    is_deeply( $parser->tokenise_directive($text), [ LITERAL => $expect ],
               "$name is terminated" );
}

# whatever comes after the directive is output as text and never run
our $injected;
sub injected { $injected++ }

foreach my $test (
    [ q![% x = 'a\\' %]); main::injected(); #[% x %]!,
      q!); main::injected(); #a\\! ],
    [ q![% x = { 'a\\' => 1 } %]}); main::injected(); #[% x.keys.0 %]!,
      q!}); main::injected(); #a\\! ],
    [ q![% 'a\\' = 1 %], 1); main::injected(); #!,
      q!, 1); main::injected(); #! ],
    [ q![% x.y('a\\') %]]]); main::injected(); #!,
      q!]]); main::injected(); #! ],
    [ q![% BLOCK b; y; END; INCLUDE b y='a\\' %]); main::injected(); #!,
      q!a\\); main::injected(); #! ],
) {
    my ($template, $expect) = @$test;
    my $tt  = Template->new();
    my $out = '';
    $injected = 0;
    ok( $tt->process(\$template, { }, \$out), "processed $template" )
        || diag $tt->error();
    is( $out, $expect, "output of $template" );
    is( $injected, 0, "no Perl executed by $template" );
}

# likewise where the string is the name of a template
{
    my $template = q![% INCLUDE 'a\\' %], { x => main::injected() }); #!;
    my $tt  = Template->new();
    my $out = '';
    $injected = 0;
    ok( ! $tt->process(\$template, { }, \$out), "no such template as 'a\\'" );
    like( $tt->error(), qr/file error - a\\: not found/, 'file not found' );
    is( $injected, 0, "no Perl executed by $template" );
}

# a final backslash has the same value in single and in double quotes
foreach my $test (
    [ q![% x = 'a\\'; x %]!,        q!a\\! ],
    [ q![% x = "a\\"; x %]!,        q!a\\! ],
    [ q![% x = 'a\\\\'; x %]!,      q!a\\! ],
    [ q![% x = 'a\\'b'; x %]!,      q!a'b! ],
) {
    my ($template, $expect) = @$test;
    my $tt  = Template->new();
    my $out = '';
    $tt->process(\$template, { }, \$out) || diag $tt->error();
    is( $out, $expect, "value of $template" );
}
