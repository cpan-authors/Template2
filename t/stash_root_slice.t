#!/usr/bin/perl -w
#
# t/stash_root_slice.t
#
# Checks that the stash itself cannot be sliced.  Using a list as a
# variable name slices a hash, and a slice gives back the stored values
# untouched.  Applied to the stash, that would hand a template the code
# reference behind a MACRO instead of the macro's output, and INCLUDE or
# PROCESS would go on to run it as a compiled template with the context
# object as argument.  Hash virtual methods (bar import) are covered too.
#

use strict;
use lib qw( ./lib ../lib ../blib/lib ../blib/arch ./blib/lib ./blib/arch );
use Test::More;
use File::Spec;

use Template;
use Template::Config;

# MacOS Catalina won't allow Dynaloader to load from relative paths
@INC = map { File::Spec->rel2abs($_) } @INC;

my @stashes = ('Template::Stash', 'Template::Stash::Context');
unshift @stashes, 'Template::Stash::XS'
    if eval { require Template::Stash::XS; 1 };

my $macro = '[% MACRO grab(ctx) BLOCK; "got $ctx"; END; name = [ "grab" ]; ';

# expressions a template could use in the hope of being given the
# macro's code reference and not what the macro returns
my @code = (
    '${name}.slice(0)',
    '\${name}.slice(0)',        # XS too: its getref() is Perl's _dotop()
    '\${name}',
    '\item("grab")',
    'item("grab").list',
);

foreach my $stash (@stashes) {
    local $Template::Config::STASH = $stash;

    foreach my $code (@code) {
        my $tt   = Template->new() || die Template->error;
        my $text = $macro . "code = $code; TRY; PROCESS \$code; CATCH; END %]";
        my $out  = '';
        $tt->process(\$text, { }, \$out);
        unlike( $out, qr/Template::Context/, "$stash: $code" );
    }

    # no slice, no vmethod on the stash, and its variables stay intact
    my $tt   = Template->new() || die Template->error;
    my $text = '[% a = 1; b = 2; k = [ "a", "b" ]; s = ${k}.join(",");'
             . ' n = list.size; "[$s] [$n] $a $b" %]';
    my $out  = '';
    $tt->process(\$text, { }, \$out) || diag $tt->error;
    is( $out, '[] [] 1 2', "$stash: no slice or vmethod of the root stash" );

    # a plain hash can be sliced as before, and import is still there
    $text = '[% h = { a = 1, b = 2, c = 3 }; k = [ "a", "c" ]; h.$k.join(",");'
          . ' import(h); " $b" %]';
    $out  = '';
    $tt->process(\$text, { }, \$out) || diag $tt->error;
    is( $out, '1,3 2', "$stash: hash slice and import" );
}

# a template's ${name} is a string, but Perl code can still pass get() a
# list as the variable name
foreach my $stash (@stashes) {
    eval "require $stash; 1" || die $@;
    my $s   = $stash->new({ grab => sub { 'out' }, a => 1 });
    my $got = $s->get([ [ 'grab', 'a' ], 0 ]);
    ok( ref $got ne 'ARRAY', "$stash: get() with a list name does not slice the root" );
}

done_testing();
