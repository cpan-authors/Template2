#!/usr/bin/perl -w
#
# t/stash_import_private.t
#
# A stash stores its own members (_PARENT, _STRICT, _DEBUG) alongside
# the template variables, in one and the same hash.  Whenever a whole
# hash is copied into the stash (FOREACH with no loop variable, import(),
# an 'import' parameter, PROCESS arguments) those members have to stay
# as they are.  declone() returns _PARENT to the context as the stash to
# carry on with, so a data record that has a '_PARENT' key could either
# keep the variables of one request alive for the following one, or
# leave the Template object unusable from then on.
#

use strict;
use warnings;
use lib qw( ./lib ../lib ../blib/lib ../blib/arch ./blib/lib ./blib/arch );
use Test::More;
use File::Spec;

use Template;
use Template::Config;
use Template::Stash;
use Template::Stash::Context;

# MacOS Catalina won't allow Dynaloader to load from relative paths
@INC = map { File::Spec->rel2abs($_) } @INC;

my @stashes = qw( Template::Stash Template::Stash::Context );
push @stashes, 'Template::Stash::XS'
    if eval { require Template::Stash::XS; 1 };

#------------------------------------------------------------------------
# one Template object renders a record that has a _PARENT key, and is
# then asked to serve another request
#------------------------------------------------------------------------

my @templates = (
    '[% FOREACH rows %][% name %][% END %]',
    '[% FOREACH rows; INCLUDE row; END %]',
    '[% import(rows.0) %][% name %]',
    '[% INCLUDE row import=rows.0 %]',
    '[% WRAPPER row import=rows.0 %]x[% END %]',
    '[% MACRO m(import) BLOCK; name; END; m(rows.0) %]',
    '[% PROCESS row import=rows.0 %]',
    '[% PROCESS row _PARENT=parent %][% PROCESS row %]',
    '[% FOREACH _PARENT IN [parent] %][% PROCESS row %][% END %]',
    '[% import.name %]',        # 'import' given to process() as a variable
);

foreach my $class (@stashes) {
    local $Template::Config::STASH = $class;

    foreach my $template (@templates) {
        foreach my $parent (0, 'x', { }) {
            my $tt = Template->new( BLOCKS => { row => '[% name %]' } )
                || die Template->error;
            my $root   = $tt->context->stash;
            my $what   = "$class, $template, _PARENT => "
                       . (ref $parent ? '{ }' : "'$parent'");
            my $record = { name => 'bob', _PARENT => $parent };
            my $vars   = { rows => [$record], parent => $parent, user => 'alice' };
            $vars->{ import } = $record if $template =~ /^\[% import\.name/;
            my ($first, $second) = ('', '');

            ok( eval { $tt->process(\$template, $vars, \$first) },
                "$what: processed" ) || diag($@ || $tt->error);
            like( $first, qr/^(bob)?$/, "$what: output" );
            is( $tt->context->stash, $root, "$what: back on the root stash" );

            ok( eval { $tt->process(\'user=[% user %]', { }, \$second) },
                "$what: next request processed" ) || diag($@ || $tt->error);
            is( $second, 'user=', "$what: no variables left over" );
        }
    }
}

#------------------------------------------------------------------------
# update() and the 'import' parameter do not touch private members, and
# go on copying all the other keys
#------------------------------------------------------------------------

foreach my $class (@stashes) {
    my $root  = $class->new({ a => 1 });
    my $stash = $root->clone();

    $stash->update({
        b       => 2,
        _PARENT => 0,
        _STRICT => 1,
        import  => { c => 3, _PARENT => 'x', _DEBUG => 1, '.hidden' => 1 },
    });
    is( $stash->get('b'), 2, "$class update: variable is set" );
    is( $stash->get('c'), 3, "$class update: variable is imported" );
    is( $stash->{ _PARENT }, $root, "$class update: _PARENT is kept" );
    ok( ! $stash->{ _STRICT }, "$class update: _STRICT is not set" );
    ok( ! $stash->{ _DEBUG }, "$class update: _DEBUG is not imported" );
    ok( ! exists $stash->{'.hidden'}, "$class update: .hidden is not imported" );
    is( $stash->declone, $root, "$class update: declone() returns the parent" );

    my $clone = $root->clone({ import => { d => 4, _PARENT => 0 }, _STRICT => 1, _PARENT => 0 });
    is( $clone->get('d'), 4, "$class clone: variable is imported" );
    ok( ! $clone->{ _STRICT }, "$class clone: _STRICT parameter is not copied" );
    is( $clone->declone, $root, "$class clone: declone() returns the parent" );

    $clone->get(['import', [{ e => 5, _PARENT => 0, _STRICT => 1 }]]);
    is( $clone->get('e'), 5, "$class import(): variable is imported" );
    ok( ! $clone->{ _STRICT }, "$class import(): _STRICT is not imported" );
    is( $clone->declone, $root, "$class import(): declone() returns the parent" );
}

#------------------------------------------------------------------------
# when private variables are disabled a _name key is copied like any
# other key, yet the link to the parent stash remains off limits
#------------------------------------------------------------------------

foreach my $class (@stashes) {
    local $Template::Stash::PRIVATE = undef;
    my $root  = $class->new();
    my $stash = $root->clone();

    $stash->update({ _foo => 1, import => { _bar => 2, _PARENT => 0 } });
    is( $stash->{ _foo }, 1, "$class, no \$PRIVATE: _foo is set" );
    is( $stash->{ _bar }, 2, "$class, no \$PRIVATE: _bar is imported" );
    is( $stash->declone, $root, "$class, no \$PRIVATE: declone() returns the parent" );
}

#------------------------------------------------------------------------
# import into a plain hash behaves as it always did
#------------------------------------------------------------------------

{
    my $tt  = Template->new() || die Template->error;
    my $out = '';
    my $vars = { hash => { }, more => { a => 1, _b => 2 } };
    ok( $tt->process(\'[% hash.import(more) %][% hash.a %]', $vars, \$out),
        'hash.import() processed' ) || diag($tt->error);
    is( $out, '1', 'hash.import() imports into a hash' );
    is( $vars->{ hash }->{ _b }, 2, 'hash.import() copies every key of a plain hash' );
}

done_testing();
