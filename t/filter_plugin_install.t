#============================================================= -*-perl-*-
#
# t/filter_plugin_install.t
#
# A filter plugin installs itself as a named filter by calling
# Template::Plugin::Filter::install_filter() from its own init() method.
# Templates must not be able to make that call on a plugin object: it
# would overwrite the filter of that name in the filters provider (and in
# the application's FILTERS hash), both of which every later request uses.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ./blib/lib ../blib/lib ./blib/arch ../blib/arch );
use Test::More;
use Template;
use Template::Config;
use Template::Stash;

# the documented case: install_filter() called from init()
package Template::Plugin::TestShout;
use base 'Template::Plugin::Filter';

sub init {
    my $self = shift;
    $self->install_filter($self->{ _ARGS }->[0] || 'shout');
    return $self;
}

sub filter { return uc $_[1] }

# install_filter() called from new(), after the base constructor
package Template::Plugin::TestLate;
use base 'Template::Plugin::Filter';

sub new {
    my $class = shift;
    my $self  = $class->SUPER::new(@_);
    $self->install_filter('late');
    return $self;
}

# init() builds a second filter plugin before installing its own object;
# the inner constructor returning must leave the outer init() able to do so
package Template::Plugin::TestNested;
use base 'Template::Plugin::Filter';

sub init {
    my $self = shift;
    $self->{ inner } = Template::Plugin::TestShout->new($self->{ _CONTEXT }, 'inner');
    $self->install_filter('nested');
    return $self;
}

sub filter { return "<$_[1]>" }

package main;

my %seen;
foreach my $stash (grep { ! $seen{ $_ }++ } 'Template::Stash', $Template::Config::STASH) {
    eval "require $stash" or next;

    my %filters = ( bracket => sub { "[$_[0]]" } );
    my $tt = Template->new( FILTERS => \%filters, STASH => $stash->new )
        || die Template->error;
    my $out = '';

    ok( $tt->process(\'[% USE TestShout; "abc" | shout %]', { }, \$out),
        "$stash: init() may install the plugin" ) || diag $tt->error;
    is( $out, 'ABC', "$stash: the installed filter works" );

    $out = '';
    ok( $tt->process(\'[% USE TestShout "yell"; "abc" | yell %]', { }, \$out),
        "$stash: init() may install the plugin under a USE argument" ) || diag $tt->error;
    is( $out, 'ABC', "$stash: the filter works under that name" );

    $out = '';
    ok( $tt->process(\'[% USE TestNested; "a" | nested; "b" | inner %]', { }, \$out),
        "$stash: init() may install the plugin after building another" ) || diag $tt->error;
    is( $out, '<a>B', "$stash: inner and outer filters both work" );

    # a template holding a plugin object cannot install it, under any name
    foreach my $plugin ('Filter', 'TestShout') {
        foreach my $name ('html', 'bracket', 'other') {
            $out = '';
            ok( ! $tt->process(\"[% USE f = $plugin; CALL f.install_filter('$name') %]", { }, \$out),
                "$stash: $plugin not installed as $name by a template" );
            is( $tt->error->type, 'plugin', "$stash: exception type is plugin" );
            like( $tt->error->info, qr/can only be called by the filter plugin/,
                "$stash: exception says why" );
        }
    }

    # a plugin's own new() may install it too
    $out = '';
    ok( $tt->process(\'[% USE TestLate; "x" | late %]', { }, \$out),
        "$stash: install from the plugin's own new()" ) || diag $tt->error;

    $out = '';
    ok( $tt->process(\'[% "<b>" | html %] [% "x" | bracket %]', { }, \$out),
        "$stash: a following request is processed" ) || diag $tt->error;
    is( $out, '&lt;b&gt; [x]', "$stash: html and the application filter still work" );
    is( join(' ', sort keys %filters), 'bracket inner late nested shout yell',
        "$stash: FILTERS hash holds only what init() installed" );
}

done_testing();
