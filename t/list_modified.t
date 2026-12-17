#============================================================= -*-perl-*-
#
# t/list_modified.t
#
# Test list virtual methods, stash slices and plugins against a list
# that shrinks while they are working on it.  Looking at an item can
# run template code (an object with overloaded stringification, such
# as a String plugin object with an output filter, or a method called
# for a sort field) and that code can remove the items that have not
# been looked at yet.  What comes back must still be built from the
# items that were in the list, never from values that have since taken
# over their memory.
#
# This is free software; you can redistribute it and/or modify it
# under the same terms as Perl itself.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ../blib/lib ../blib/arch ./blib/lib ./blib/arch );
use Template;
use Template::Config;
use Template::Filters;
use Test::More;

# String refuses the eval filter in its options; reread runs the text the same way
my $FILTERS = { reread => [ \&Template::Filters::eval_filter_factory, 1 ] };

# Every test starts from the list [ s, 9 ].  s is a String whose text is
# evaluated as a template each time it is read: it comes out as 5, but
# on the way it drops the 9 from the list (and the rows from 6 onwards)
# and then allocates a few new values.
my $setup = <<'EOF';
[% TAGS <* *> -%]
<*- callback = '[% CALL list.splice(1); CALL rows.splice(6); CALL obj.splice(6);
                   CALL h.delete("b"); x = 1; y = 2; z = 3; USE other = String("0") %]5';
    USE s = String(callback);
    CALL s.output_filter('reread');
    list = [s];
    CALL list.push(9);
    rows  = [ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9 ];
    names = { '5' = 'five', '9' = 'nine' };
    h     = { a = s, b = 9 };
EOF

# Slices are only tested for the stashes written in Perl.  The XS stash
# has an implementation of its own which fetches from the list of keys
# afresh for every item, and so simply ends where that list now ends.
# A slice of an object is something only Template::Stash provides.
my $PERL   = qr/^Template::Stash(::Context)?$/;
my $OBJECT = qr/^Template::Stash$/;

my @tests = (
    # [ expression, template to print the result, expected output,
    #   extra setup, stash classes it applies to ]
    [ "list.sort",            "got.join(' ')",                '5 9'           ],
    [ "list.sort('text')",    "got.join(' ')",                '5 9'           ],
    [ "list.nsort('text')",   "got.join(' ')",                '5 9'           ],
    [ "list.grep('5|9')",     "got.join(' ')",                '5 9'           ],
    [ "list.unique",          "got.join(' ')",                '5 9'           ],
    [ "h.sort",               "got.join(' ')",                'a b'           ],
    [ "h.nsort",              "got.join(' ')",                'a b'           ],

    # the XS stash joins with code of its own, which stops at the new end
    [ "list.join",            "got",                          '5 9',
      '', $PERL                                                               ],

    # the items are taken in pairs: s => 'one', 9 => 'two'
    [ "list.hash",            '"$got.5 $got.9"',              'one two',
      "CALL list.splice(1, 0, 'one'); CALL list.push('two');"                 ],

    # hash slice
    [ 'names.$list',          "got.join(' ')",                'five nine',
      '', $PERL                                                               ],

    # array slice of rows 8, 5 and 9; row 9 no longer exists by the
    # time it is asked for
    [ 'rows.$list',           '"$got.0 $got.1 $got.size"',    '8 5 3',
      "CALL list.unshift(8);", $PERL                                          ],
    [ 'obj.$list',            '"$got.0 $got.1 $got.size"',    '8 5 3',
      "CALL list.unshift(8);", $OBJECT                                        ],

    # plugins
    [ "l.text",               "got",                          '5, 9',
      "USE l = List(list);"                                                   ],
    [ "url(n = list)",        "got",                          '/x?n=5&amp;n=9',
      "USE url('/x');"                                                        ],
);

foreach my $class (qw( Template::Stash Template::Stash::XS Template::Stash::Context )) {
    SKIP: {
        skip "$class not available", 1
            unless eval "require $class; 1";

        local $Template::Config::STASH = $class;

        foreach my $test (@tests) {
            my ($expr, $show, $expect, $more, $classes) = @$test;
            next if $classes && $class !~ $classes;

            # the callback changes list, rows and obj, so each test gets
            # a new engine and new data
            my $tt   = Template->new({ FILTERS => $FILTERS }) || die Template->error;
            my $vars = { obj => bless([ 0 .. 9 ], 'My::Rows') };
            my $text = $setup . ($more || '') . "\n    got = $expr;\n    $show -*>";
            my $out  = '';
            $tt->process(\$text, $vars, \$out) || diag $tt->error;
            is( $out, $expect, "$class: $expr" );
        }
    }
}

done_testing();
