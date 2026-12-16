#============================================================= -*-perl-*-
#
# t/stash_method_name.t
#
# What follows the dot is called as a method when the variable is an
# object.  A template may work that name out for itself, so the name
# must never select a subroutine of some other package (Foo::bar,
# Foo'bar, SUPER::bar), and can() must not give out a reference to one.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ../blib/lib ../blib/arch ./blib/lib ./blib/arch );
use Test::More;
use File::Spec;
use Template;
use Template::Stash;
use Template::Stash::Context;

# MacOS Catalina won't allow Dynaloader to load from relative paths
@INC = map { File::Spec->rel2abs($_) } @INC;

package My::Object;
sub new  { bless { 'a::b' => 'member' }, shift }
sub name { 'name' }
sub AUTOLOAD {
    our $AUTOLOAD;
    (my $name = $AUTOLOAD) =~ s/.*:://;
    return if $name eq 'DESTROY';
    return "autoloaded $name";
}

package My::Other;
our $called = 0;
sub secret { $called++; 'secret' }

package main;

my @classes = qw( Template::Stash Template::Stash::Context );
push(@classes, 'Template::Stash::XS')
    if eval { require Template::Stash::XS; 1 };

my @names = ('My::Other::secret', '::My::Other::secret', "My'Other'secret",
             'My:Other::secret');

foreach my $class (@classes) {
    my $tt = Template->new({ STASH => $class->new() });
    my $process = sub {
        my $text = shift;
        my $out  = '';
        $tt->process(\$text, { obj => My::Object->new, names => \@names }, \$out)
            || return 'ERROR: ' . $tt->error;
        return $out;
    };

    # the object's own methods and members are still found
    is( $process->('[% obj.name %]'), 'name', "$class: method" );
    is( $process->('[% m = "name"; obj.$m %]'), 'name', "$class: method in variable" );
    is( $process->('[% m = "a::b"; obj.$m %]'), 'member', "$class: hash member" );

    # AUTOLOAD only ever sees names the stash would accept
    is( $process->('[% obj.foo %]'), 'autoloaded foo', "$class: AUTOLOAD" );
    unlike( $process->('[% m = ":_secret"; obj.$m %]'), qr/autoloaded/, "$class: :_secret not autoloaded" );
    unlike( $process->('[% m = "x:_secret"; obj.$m %]'), qr/autoloaded/, "$class: x:_secret not autoloaded" );

    # can() remains usable as a test
    is( $process->('[% obj.can("name") ? "yes" : "no" %]'), 'yes', "$class: can" );
    is( $process->('[% obj.can("nothing") ? "yes" : "no" %]'), 'no', "$class: cannot" );

    # wherever a name with a package in it is used, nothing is called
    $My::Other::called = 0;
    $process->('[% FOREACH m IN names; TRY; obj.$m; CATCH; END; TRY; obj.$m(1); CATCH; END; END %]');
    is( $My::Other::called, 0, "$class: get" );
    $process->('[% FOREACH m IN names; TRY; obj.$m = 1; CATCH; END; END %]');
    is( $My::Other::called, 0, "$class: set" );
    $process->('[% FOREACH m IN names; TRY; DEFAULT obj.$m = 1; CATCH; END; END %]');
    is( $My::Other::called, 0, "$class: default" );
    $process->('[% FOREACH m IN names; l = [obj, obj]; l.sort(m); END %]');
    is( $My::Other::called, 0, "$class: sort" );
    $process->('[% FOREACH m IN names; VIEW v method=m; END; TRY; v.print(obj); CATCH; END; END %]');
    is( $My::Other::called, 0, "$class: view method" );

    # the 'template' variable, which every template is given, is no
    # exception: its private methods stay out of reach by that route
    is( $process->('[% template.name %]'), 'input text', "$class: template.name" );
    unlike( $process->('[% template.${"Template::Base::_init"}.name %]'),
        qr/input text/, "$class: private method by qualified name" );

    # nor does can() give out a code reference to call
    $process->('[% FOREACH m IN names; code = obj.can(m); code(obj); END %]');
    is( $My::Other::called, 0, "$class: can(name)" );
    $process->('[% can = obj.can("can"); code = can("My::Other", "secret"); code(obj) %]');
    is( $My::Other::called, 0, "$class: can(can)" );
    $process->('[% TRY; code = (obj.can = "My::Other::secret"); code(obj); CATCH; END %]');
    is( $My::Other::called, 0, "$class: can = name" );
}

done_testing();
