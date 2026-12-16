#============================================================= -*-perl-*-
#
# t/stash_slice_private.t
#
# Check that private members stay out of reach when the item after the
# dot is a list of keys (a hash slice), in every stash implementation.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ../blib/lib ../blib/arch ./blib/lib ./blib/arch );
use Test::More;
use Template;
use Template::Stash;
use Template::Stash::Context;
use File::Spec;

# MacOS Catalina won't allow Dynaloader to load from relative paths
@INC = map { File::Spec->rel2abs($_) } @INC;

# include the XS stash whenever this build has one
my @stashes = ('Template::Stash', 'Template::Stash::Context');
push @stashes, 'Template::Stash::XS' if eval { require Template::Stash::XS; 1 };

foreach my $class (@stashes) {
    my $tt = Template->new( STASH => $class->new({
        hash    => { one => 1, two => 2, _private => 'secret', '.hidden' => 'secret' },
        public  => [ 'one', 'two' ],
        private => [ '_private', '.hidden', 'one' ],
        _secret => 'secret',
    }) ) || die Template->error;

    my $process = sub {
        my ($text, $out) = (shift, '');
        $tt->process(\$text, undef, \$out) ? $out : 'ERROR: ' . $tt->error;
    };

    # a slice made of public keys only works as it always did
    is( $process->('[% hash.$public.join(", ") %]'), '1, 2',
        "$class: public keys can be sliced" );

    # a private key inside a slice gets the same answer as one on its own
    is( $process->('[% key = "_private"; "[" _ hash.$key _ "]" %]'), '[]',
        "$class: single private key yields nothing" );
    unlike( $process->('[% hash.$private.join(", ") %]'), qr/secret/,
        "$class: slice does not yield private members" );
    like( $process->('[% hash.$private.join(", ") %]'), qr/1$/,
        "$class: slice still yields the public member next to them" );
    is( $process->('[% hash.$private.join(",") %]'), ',,1',
        "$class: a private key keeps its position in the slice" );
    unlike( $process->('[% FOREACH v IN hash.$private; v; END %]'), qr/secret/,
        "$class: iterating over a slice does not yield private members" );

    # the same holds when the hash being sliced is the stash itself
    unlike( $process->('[% keys = ["_secret"]; $keys.join(", ") %]'), qr/secret/,
        "$class: private variables cannot be sliced out of the stash" );
    unlike( $process->('[% keys = ["_PARENT"]; $keys.0 %]'), qr/Stash/,
        "$class: _PARENT cannot be sliced out of the stash" );

    # ...or else a template could plant variables for the one after it
    $process->('[% keys = ["_PARENT"]; parent = $keys.0; parent.left_behind = "still here" %]');
    is( $process->('[% left_behind %]'), '',
        "$class: nothing is carried over into the next process()" );
}

# switching the check off affects slices the way it affects single keys
{
    local $Template::Stash::PRIVATE = undef;
    my $stash = Template::Stash->new({ hash => { _private => 'secret', one => 1 } });
    is_deeply( $stash->get(['hash', 0, ['_private', 'one'], 0]), ['secret', 1],
        'Template::Stash: private members are sliced when $PRIVATE is undefined' );
}

done_testing();
