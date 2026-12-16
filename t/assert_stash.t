#============================================================= -*-perl-*-
#
# t/assert_stash.t
#
# Test that the .assert vmethods defined by the assert plugin, which are
# shared by the whole process and live longer than the request that loaded
# the plugin, neither keep that request's stash and variables alive nor
# pass them on to the templates of later requests.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ../blib/lib ../blib/arch );
use Test::More;
use Scalar::Util qw( weaken refaddr );

use Template;
use Template::Config;
use Template::Stash;

my @stashes = ('Template::Stash');
unshift @stashes, 'Template::Stash::XS'
    if eval { require Template::Stash::XS; 1 };

for my $class (@stashes) {
    local $Template::Config::STASH = $class;
    my $tt = Template->new() || die Template->error;

    # first request: the one that loads the plugin and defines the vmethods
    my $secret = { token => 'alice' };
    my $first  = '[% USE assert; secret.assert.token %]';
    my $output = '';
    ok( $tt->process(\$first, { secret => $secret }, \$output),
        "$class: first request processed" ) || diag $tt->error;
    is( $output, 'alice', "$class: assert returns value in first request" );

    # second request: must see none of the variables given to the first
    my $second = '[% USE assert; USE Dumper; h = { a => 1 }; Dumper.dump(h.assert) %]';
    $output = '';
    ok( $tt->process(\$second, { }, \$output),
        "$class: second request processed" ) || diag $tt->error;
    unlike( $output, qr/alice/,
        "$class: monad holds no data of the first request" );

    # the vmethods must go on working in the requests that follow
    $output = '';
    ok( $tt->process(\'[% USE assert; h = { a => 1 }; h.assert.a; l = [ 2 ]; l.assert.first %]', { }, \$output),
        "$class: hash and list assert in a later request" ) || diag $tt->error;
    is( $output, '12', "$class: defined values are returned" );

    $output = '';
    ok( ! $tt->process(\'[% USE assert; h = { a => 1 }; h.assert.b %]', { }, \$output),
        "$class: undefined value rejected in a later request" );
    is( $tt->error->type, 'assert', "$class: error is an assert error" );
    is( $tt->error->info, 'undefined value for b', "$class: assert error info" );

    weaken($secret);
    ok( ! defined $secret, "$class: first request's data has been freed" );

    # each monad calls dotop() on a stash of its own: same class as the
    # context's stash, but neither that stash nor another monad's
    my ($one, $two) = map { $Template::Stash::HASH_OPS->{ assert }->({ }) } 1, 2;
    is( ref $one->[0], $class, "$class: monad's stash is of the same class" );
    isnt( refaddr $one->[0], refaddr $tt->context->stash,
        "$class: monad's stash is not the context's stash" );
    isnt( refaddr $one->[0], refaddr $two->[0],
        "$class: two monads have two different stashes" );
}

done_testing();
