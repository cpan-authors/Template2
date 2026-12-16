#!/usr/bin/perl
#
# t/ident_name.t
#
# Checks that a variable name worked out when the template runs, as in
# [% $name %] or [% ${ expr } %], reaches the stash as a string.  A list
# reference is what the compiler hands the stash for a compound identifier,
# [ name, args, ... ] pairs, so a list stored in a template variable must
# not get there as a name: the data would then pick the methods to call
# and the arguments to call them with.
#
# Runs against Template::Stash and, where it is built, Template::Stash::XS.

use strict;
use warnings;
use lib qw( ./lib ../lib ../blib/lib ../blib/arch ./blib/lib ./blib/arch );
use Test::More;
use Template;
use Template::Config;
use Template::Directive;
use File::Spec;

# MacOS Catalina won't allow Dynaloader to load from relative paths
@INC = map { File::Spec->rel2abs($_) } @INC;

#------------------------------------------------------------------------
# an object that keeps a note of every method call it receives
#------------------------------------------------------------------------

package Probe;
our @CALLS;
sub new  { bless { }, shift }
sub poke { shift; push(@CALLS, [ @_ ]); return 'poked' }

package main;

our $EVALUATED = 0;

#------------------------------------------------------------------------
# generated code: a literal name is left exactly as it was, a run-time
# name is forced to a string, a compound identifier is still a list
#------------------------------------------------------------------------

my $d    = Template::Directive->new({ });
my $name = q{$stash->get('name')};

is( $d->ident([ "'foo'", 0 ]), q{$stash->get('foo')},
    'ident() leaves a literal name alone' );
is( $d->ident([ $name, 0 ]), q{$stash->get(('' . $stash->get('name')))},
    'ident() makes a string of a run-time name' );
is( $d->identref([ $name, 0 ]), q{$stash->getref(('' . $stash->get('name')))},
    'identref() makes a string of a run-time name' );
is( $d->assign([ $name, 0 ], '1'), q{$stash->set(('' . $stash->get('name')), 1)},
    'assign() makes a string of a run-time name' );
is( $d->ident([ "'hash'", 0, $name, 0 ]), q{$stash->get(['hash', 0, $stash->get('name'), 0])},
    'ident() leaves the nodes of a compound identifier alone' );

#------------------------------------------------------------------------
# rendering
#------------------------------------------------------------------------

my @stashes = ('Template::Stash');
push(@stashes, 'Template::Stash::XS')
    if eval { require Template::Stash::XS; 1 };

my @directives = (
    '[% $name %]',
    '[% ${name} %]',
    '[% ${ h.name } %]',
    '[% $name | html %]',
    '[% CALL $name %]',
    '[% IF $name %]yes[% END %]',
    '[% x = $name %]',
    '[% FOREACH i IN $name %][% i %][% END %]',
    '[% r = \$name; r %]',
    '[% $name = 1 %]',
    '[% SET $name = 1 %]',
    '[% DEFAULT $name = 1 %]',
    '[% $name = BLOCK %]text[% END %]',
    '[% USE $name = Math %]',
    '[% VIEW $name %][% END %]',
);

foreach my $stash (@stashes) {
    local $Template::Config::STASH = $stash;

    # name/argument pairs in a variable are not walked as an identifier
    foreach my $directive (@directives) {
        my $ident = [ 'probe', 0, 'poke', [ 'argument' ] ];
        my $vars  = { probe => Probe->new, name => $ident, h => { name => $ident } };
        my $out   = '';
        @Probe::CALLS = ();
        Template->new->process(\$directive, $vars, \$out);
        is( scalar @Probe::CALLS, 0, "$stash: $directive calls no method" );
        unlike( $out, qr/poked/, "$stash: $directive shows no method result" );
    }

    # and they cannot get at the template object to have text run as Perl
    {
        my $perl = '$main::EVALUATED++; sub { q{} }';
        my $vars = { name => [ 'template', 0, 'new', [ { BLOCK => $perl } ] ] };
        my $out  = '';
        Template->new->process(\'[% $name %]', $vars, \$out);
        is( $EVALUATED, 0, "$stash: text held in a variable is not run as Perl" );
    }

    # as a name a list is like any other reference: no variable is called that
    {
        my $tt  = Template->new;
        my $out = '';
        ok( $tt->process(\'[[% $name %]]', { name => [ 'foo', 0 ], foo => 'bar' }, \$out),
            "$stash: a list for a name is processed" ) || diag $tt->error;
        is( $out, '[]', "$stash: a list for a name gives no output" );
    }

    # string names, dotted or plain, and hash slices do what they always did
    {
        my $vars = {
            name   => 'colour',
            dotted => 'user.id',
            colour => 'red',
            user   => { id => 'abw' },
            keys   => [ 'a', 'b' ],
            hash   => { a => 1, b => 2, name => 'colour' },
        };
        my $src = '[% $name %] [% ${name} %] [% ${ hash.name } %] [% $dotted %] '
                . '[% r = \$name; r %] [% $name = "blue"; colour %] '
                . '[% $name = BLOCK %]green[% END; colour %] '
                . '[% USE $name = Math; colour.sqrt(4) %] '
                . '[% hash.$keys.join("+") %]';
        my $tt  = Template->new;
        my $out = '';
        ok( $tt->process(\$src, $vars, \$out), "$stash: names in strings are processed" )
            || diag $tt->error;
        is( $out, 'red red red abw red blue green 2 1+2',
            "$stash: names in strings and hash slices work as before" );
    }
}

done_testing();
