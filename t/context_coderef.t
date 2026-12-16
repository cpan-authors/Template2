#============================================================= -*-perl-*-
#
# t/context_coderef.t
#
# A template can create CODE references of its own: a variable reference,
# [% \foo %], and a MACRO.  Neither is a compiled template, and the context
# must refuse to process one as a template, because a compiled template is
# called with the context object as its argument.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ../blib/lib ../blib/arch ./blib/lib ./blib/arch );

use Test::More;
use Template;
use Template::Config;

my $macro = '[% MACRO grab(ctx) BLOCK; "got $ctx"; END; refs = [ \grab ]; ';

my @refused = (
    INCLUDE => $macro . 'INCLUDE $refs.first %]',
    PROCESS => $macro . 'PROCESS $refs.first %]',
    WRAPPER => $macro . 'WRAPPER $refs.first; "content"; END %]',
    hash    => $macro . 'hash = { ref = refs.first }; INCLUDE $hash.values.first %]',
    vmethod => '[% got = [ ]; refs = [ \got.push ]; INCLUDE $refs.first; got.first %]',
    block   => $macro . 'template.blocks.evil = refs.first; INCLUDE evil %]',
    view    => $macro . 'VIEW v blocks={ evil = refs.first }; END; v.include("evil") %]',
    # slicing the stash hands over the MACRO's own sub (pure Perl stashes)
    slice   => $macro . 'keys = [["grab"], 0]; s = ${keys}; INCLUDE $s.first %]',
);

my @stashes = ('Template::Stash', 'Template::Stash::Context');
unshift @stashes, 'Template::Stash::XS'
    if eval { require Template::Stash::XS; 1 };

foreach my $stash (@stashes) {
    local $Template::Config::STASH = $stash;
    my @tests = @refused;

    while (my ($name, $text) = splice(@tests, 0, 2)) {
        my $tt  = Template->new() || die Template->error;
        my $out = '';
        ok( ! $tt->process(\$text, { }, \$out), "$stash: $name refused" );
        # the XS stash cannot be sliced, and template.blocks is a copy, so
        # INCLUDE finds no template there
        like( $tt->error, $name eq 'block' || ($name eq 'slice' && $stash =~ /XS/)
                ? qr/^file error - .*not found/
                : qr/^file error - invalid template reference: variable or macro/,
              "$stash: $name error" );
        unlike( $out, qr/Template::Context/,
                "$stash: $name does not expose the context" );
    }

    # what is supported keeps working: compiled blocks, code blocks, and
    # references and macros used as variables; the error is a catchable one
    my $tt   = Template->new({ BLOCKS => { code => sub { 'code block' } } })
        || die Template->error;
    my $out  = '';
    my $text = '[% BLOCK b; "block"; END; INCLUDE b; " "; INCLUDE code; " ";'
             . ' INCLUDE $template.blocks.values.first; " ";'
             . ' a = 10; r = \a; r;'
             . ' MACRO m(x) BLOCK; " <$x>"; END; m(1); mr = \m; mr(2);'
             . ' refs = [ \m ]; TRY; INCLUDE $refs.first; CATCH file; " caught"; END %]';
    ok( $tt->process(\$text, { }, \$out), "$stash: blocks processed" )
        || diag $tt->error;
    is( $out, 'block code block block 10 <1> <2> caught', "$stash: block output" );
}

# an object that is not a Template::Document is not processed as a template
{
    package My::Processor;
    our @SEEN;
    sub new     { bless { }, shift }
    sub process { push @SEEN, $_[1]; 'processed' }
}

{
    my $tt  = Template->new({ BLOCKS => { obj => My::Processor->new } })
        || die Template->error;
    my $out = '';
    ok( ! $tt->process(\'[% INCLUDE obj %]', { }, \$out), 'object block refused' );
    like( $tt->error, qr/^file error - invalid template reference/, 'object block error' );
    is( scalar @My::Processor::SEEN, 0, 'object process() not called with the context' );
}

done_testing();
