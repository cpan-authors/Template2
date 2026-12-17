#============================================================= -*-perl-*-
#
# t/vmethods/object.t
#
# Testing the hash virtual methods when they are called on an object that
# is built on a hash.  The stash uses them whenever the object has no
# method of the name asked for.  The private members of the object, such
# as the _CONTEXT that plugin objects hold, must stay out of their reach.
#
# This is free software; you can redistribute it and/or modify it
# under the same terms as Perl itself.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ../../lib ./blib/lib ./blib/arch ../blib/lib ../blib/arch );
use Test::More;
use File::Spec;
use Template;
use Template::Config;
use Template::Filters;
use Template::Stash;

# String refuses the eval filter in its options; reread runs the text the same way
my $FILTERS = { reread => [ \&Template::Filters::eval_filter_factory, 1 ] };

# MacOS Catalina won't allow Dynaloader to load from relative paths
@INC = map { File::Spec->rel2abs($_) } @INC;

my @stashes = ('Template::Stash');
push @stashes, 'Template::Stash::XS'
    if eval { require Template::Stash::XS; 1 };

foreach my $class (@stashes) {
    local $Template::Config::STASH = $class;
    my $tt = Template->new({ FILTERS => $FILTERS }) || die Template->error;
    my $obj;

    my $render = sub {
        my ($text, $out) = (shift, '');
        my $vars = {
            obj  => $obj,
            hash => { name => 'plain', _secret => 'hidden' },
        };
        $tt->process(\$text, $vars, \$out)
            || return 'ERROR: ' . $tt->error;
        return $out;
    };
    my $new_obj = sub {
        $obj = bless {
            name      => 'thing',
            colour    => 'red',
            _secret   => 'hidden',
            '.hidden' => 'hidden',
        }, 'Local::Thing';
    };
    $new_obj->();

    #--------------------------------------------------------------------
    # reading an object shows its public members and nothing else
    #--------------------------------------------------------------------

    foreach my $vmeth ('values', 'items', 'each', 'list("values")', 'list("each")') {
        my $out = $render->("[% obj.$vmeth.sort.join(' ') %]");
        like(   $out, qr/red.*thing/, "$class: obj.$vmeth has the public members" );
        unlike( $out, qr/hidden/,     "$class: obj.$vmeth has no private members" );
    }

    foreach my $vmeth ('pairs', 'list', 'hash.pairs') {
        is( $render->("[% FOREACH p IN obj.$vmeth; p.key; '='; p.value; ' '; END %]"),
            'colour=red name=thing ', "$class: obj.$vmeth" );
    }

    foreach my $vmeth ('keys', 'list("keys")', 'sort', 'hash.keys') {
        is( $render->("[% obj.$vmeth.sort.join(' ') %]"),
            'colour name', "$class: obj.$vmeth" );
    }

    is( $render->('[% obj.size %]'), 2, "$class: obj.size" );

    is( $render->('[% obj.item("name") %]<[% obj.item("_secret") %]><[% obj.item(".hidden") %]>'),
        'thing<><>', "$class: obj.item" );

    is( $render->('[% obj.exists("name") %]<[% obj.exists("_secret") %]>'),
        '1<>', "$class: obj.exists" );

    is( $render->('[% obj.defined("name") %]<[% obj.defined("_secret") %]>'),
        '1<>', "$class: obj.defined" );

    #--------------------------------------------------------------------
    # private members cannot be deleted either
    #--------------------------------------------------------------------

    is( $render->('[% CALL obj.delete("_secret", "colour", ".hidden") %]'),
        '', "$class: obj.delete" );
    is( $obj->{ _secret }, 'hidden', "$class: obj.delete keeps a _ member" );
    is( $obj->{'.hidden'}, 'hidden', "$class: obj.delete keeps a . member" );
    ok( ! exists $obj->{ colour }, "$class: obj.delete removes a public member" );
    $new_obj->();

    #--------------------------------------------------------------------
    # a key can be an object that stringifies differently every time, so
    # the key that is tested has to be the very key that is then used
    #--------------------------------------------------------------------

    foreach my $reads (1..3) {
        my $key = "[% n = 0;
                      USE key = String('[' _ '% n = n + 1;'
                                           _ ' n > $reads ? \"_secret\" : \"name\" %' _ ']',
                                       filter => 'reread') -%]";
        is( $render->("$key\[% obj.item(key) %]"),
            'thing', "$class: obj.item, key differs after $reads read(s)" );
        $render->("$key\[% CALL obj.delete(key) %]");
        is( $obj->{ _secret }, 'hidden',
            "$class: obj.delete, key differs after $reads read(s)" );
        $new_obj->();
    }

    #--------------------------------------------------------------------
    # the context held by a plugin object is not handed to the template
    #--------------------------------------------------------------------

    foreach my $plugin ('Dumper', 'Filter', 'String("x")', 'List([1])') {
        foreach my $vmeth ('values.join', 'items.join', 'each.join',
                           'pairs.0.value', 'list.0.value') {
            unlike( $render->("[% USE p = $plugin; p.$vmeth %]"),
                    qr/Template::Context/, "$class: $plugin $vmeth" );
        }
    }
    unlike( $render->('[% USE p = Dumper; p.item("_CONTEXT") %]'),
            qr/Template::Context/, "$class: Dumper item" );

    #--------------------------------------------------------------------
    # the variable stash is an object as well: import must leave its
    # private members alone, just as an assignment does
    #--------------------------------------------------------------------

    is( $render->('[% import({ name => "imported", _PARENT => 0 }); name %]'),
        'imported', "$class: import into the stash" );
    is( $render->('[% name %]'), '', "$class: import did not replace _PARENT" );

    #--------------------------------------------------------------------
    # an ordinary hash is still listed with all of its keys; only item
    # refuses a private key, as hash._secret always has
    #--------------------------------------------------------------------

    is( $render->('[% hash.values.sort.join(" ") %]'),
        'hidden plain', "$class: hash.values" );
    is( $render->('[% hash.keys.sort.join(" ") %]'),
        '_secret name', "$class: hash.keys" );
    is( $render->('[% hash.size %]'), 2, "$class: hash.size" );
    is( $render->('[% hash.item("name") %]<[% hash.item("_secret") %]>'),
        'plain<>', "$class: hash.item" );

    #--------------------------------------------------------------------
    # undefining $Template::Stash::PRIVATE makes every member public
    #--------------------------------------------------------------------

    {
        local $Template::Stash::PRIVATE = undef;
        is( $render->('[% obj.keys.sort.join(" ") %]'),
            '.hidden _secret colour name', "$class: obj.keys, PRIVATE undefined" );
        is( $render->('[% obj.values.sort.join(" ") %]'),
            'hidden hidden red thing', "$class: obj.values, PRIVATE undefined" );
        is( $render->('[% obj.item("_secret") %] [% hash.item("_secret") %]'),
            'hidden hidden', "$class: item, PRIVATE undefined" );
    }
}

done_testing();
