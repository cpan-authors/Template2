#============================================================= -*-perl-*-
#
# t/stash_key_object.t
#
# Test the stash implementations with a variable key which is an object
# whose overloaded stringification runs template code (a String plugin
# object with a filter that runs its text as a template).  A key like
# that may give different text on every reading and may change the
# variables being resolved.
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
use Template::Stash;
use Template::Stash::Context;
use File::Spec;
use Test::More;

# String refuses the eval filter in its options; reread runs the text the same way
my $FILTERS = { reread => [ \&Template::Filters::eval_filter_factory, 1 ] };

# MacOS Catalina won't allow Dynaloader to load from relative paths
# Error: file system relative paths not allowed in hardened program
@INC = map { File::Spec->rel2abs($_) } @INC;

my @stashes = ('Template::Stash');
push(@stashes, 'Template::Stash::XS')
    if eval { require Template::Stash::XS; 1 };

plan tests => 8 * @stashes + 1;

sub render {
    my ($stash, $source, $vars) = @_;
    local $Template::Config::STASH = $stash;
    my $tt  = Template->new({ FILTERS => $FILTERS }) || die Template->error();
    my $out = '';
    $tt->process(\$source, $vars, \$out) || return 'ERROR: ' . $tt->error();
    $out =~ s/\n\z//;
    return $out;
}

sub hash_vars {
    return { hash => { public => 'public value', _secret => 'private value' } };
}

# The templates are written with [* ... *] tags, which leaves the
# [% ... %] inside the text of the key for the reread filter to run, every
# time the key is turned into text.

# a key which reads 'public' the first $n times and '_secret' from then on
sub fickle_key {
    my $n = shift;
    return <<"EOF_TT";
[% TAGS star -%]
[* reads = 0;
   USE key = String('[% reads = reads + 1; reads > $n ? "_secret" : "public" %]', filter => 'reread') -*]
EOF_TT
}

my $get_private = fickle_key(1) . '[* hash.$key *]';
my $set_private = fickle_key(1) . '[* hash.$key = "changed" *]';
my $item_private = fickle_key(1) . '[* hash.item(key) *]';

# a key which reads 'k' the first time and is 1000 characters long after
my $set_long = <<'EOF_TT';
[% TAGS star -%]
[* reads = 0; long = 'x'; long = long.repeat(1000);
   USE key = String('[% reads = reads + 1; reads > 1 ? long : "k" %]', filter => 'reread');
   hash = { }; hash.$key = 1; name = hash.keys.first -*]
[* name.length *]:[* hash.k *]
EOF_TT

# keys which, when read, delete the only reference to the hash or list
# that they are just about to be looked up in
my $removes = <<'EOF_TT';
[% TAGS star -%]
[* outer = { inner => { item => 'value' }, things => [ 'zero', 'one' ] };
   USE key   = String('[% CALL outer.delete("inner") %]item', filter => 'reread');
   USE index = String('[% CALL outer.delete("things") %]1', filter => 'reread') -*]
EOF_TT

my $get_removed   = $removes . '[* outer.inner.$key *]';
my $set_removed   = $removes . '[* outer.inner.$key = "changed"; outer.inner.defined ? "kept" : "gone" *]';
my $slice_removed = $removes . '[* keys = [ key, "item" ]; outer.inner.$keys.join(", ") *]';
my $list_removed  = $removes . '[* outer.things.$index *]:[* outer.things.defined ? "kept" : "gone" *]';

foreach my $stash (@stashes) {
    my $vars = hash_vars();

    is( render($stash, $get_private, $vars), 'public value',
        "$stash: private member check and lookup use one reading of the key" );

    is( render($stash, $set_private, $vars) . ":$vars->{ hash }->{ _secret }",
        ':private value',
        "$stash: private member check and assignment use one reading of the key" );

    is( render($stash, $item_private, hash_vars()), 'public value',
        "$stash: hash.item uses one reading of the key" );

    is( render($stash, $set_long), '1:1',
        "$stash: assigned key has the length of the text that was read" );

    is( render($stash, $get_removed), 'value',
        "$stash: key removes the hash it is looked up in" );

    is( render($stash, $set_removed), 'gone',
        "$stash: key removes the hash it is assigned in" );

    is( render($stash, $slice_removed), 'value, value',
        "$stash: key in a slice removes the hash it is looked up in" );

    is( render($stash, $list_removed), 'one:gone',
        "$stash: key removes the list it is looked up in" );
}

# Template::Stash::Context reads the key again when it looks ahead for a
# following .scalar or .ref, so the key gets more chances to change there
my @leaked = grep {
    render('Template::Stash::Context', fickle_key($_) . '[* hash.$key *]', hash_vars())
        =~ /private/
} 1..6;

is( "@leaked", '', 'Template::Stash::Context: private member check and lookup use one reading of the key' );
