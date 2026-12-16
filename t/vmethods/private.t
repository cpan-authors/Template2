#============================================================= -*-perl-*-
#
# t/vmethods/private.t
#
# Check that the hash virtual methods which are handed a key as an
# argument (item, exists, defined and delete) apply the private member
# rule in $Template::Stash::PRIVATE just as the dot operator does, with
# the modules loaded as 'use Template' loads them: Template::Stash first.
#
# This is free software; you can redistribute it and/or modify it
# under the same terms as Perl itself.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ../../lib );
use Template;
use Template::Config;
use Test::More;

my $text = <<'EOT';
[% FOREACH key IN ['name', '_secret', '.hidden', '_undef', 'none'] -%]
[% hash.$key or 'none' %],
[%- hash.item(key) or 'none' %],
[%- hash.exists(key)  ? 'exists'  : 'none' %],
[%- hash.defined(key) ? 'defined' : 'none' %]
[% END -%]
[% CALL hash.delete('city', '_secret', '.hidden') -%]
EOT

foreach my $class ('Template::Stash', 'Template::Stash::XS') {
    SKIP: {
        skip "$class not available", 6 unless eval "require $class";
        local $Template::Config::STASH = $class;
        my $tt = Template->new();

        # first with the default rule in force, then with it switched off
        foreach my $private ($Template::Stash::PRIVATE, undef) {
            local $Template::Stash::PRIVATE = $private;
            my $name = $class . ($private ? '' : ', PRIVATE disabled');
            my $out  = '';
            my $vars = {
                hash => {
                    name      => 'bob',
                    city      => 'Oslo',
                    _secret   => 'x',
                    '.hidden' => 'y',
                    _undef    => undef,
                },
            };

            ok( $tt->process(\$text, $vars, \$out), "$name: processed" )
                || diag $tt->error;

            is( $out, join("\n",
                    'bob,bob,exists,defined',
                    $private
                        ? ('none,none,none,none') x 3
                        : ('x,x,exists,defined',
                           'y,y,exists,defined',
                           'none,none,exists,none'),
                    'none,none,none,none',
                    ''
                ), "$name: private members read" );

            is_deeply( $vars->{ hash },
                $private
                    ? { name => 'bob', _secret => 'x', '.hidden' => 'y', _undef => undef }
                    : { name => 'bob', _undef => undef },
                "$name: private members deleted" );
        }
    }
}

# list.sort and list.nsort do not order by a private field
foreach my $class ('Template::Stash', 'Template::Stash::XS') {
    next unless eval "require $class";
    local $SIG{__WARN__} = sub { };    # nsort compares the empty keys
    local $Template::Config::STASH = $class;
    my $tt   = Template->new();
    my $vars = { list => [ { n => 'a', _r => 2 }, { n => 'b', _r => 1 } ] };
    my $out  = '';
    ok( $tt->process(\'[% FOREACH i IN list.sort("_r"); i.n; END %] [% FOREACH i IN list.nsort("_r"); i.n; END %]', $vars, \$out),
        "$class: sorted by a private field" ) || diag $tt->error;
    is( $out, 'ab ab', "$class: a private sort field is ignored" );
}

done_testing();
