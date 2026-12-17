#============================================================= -*-perl-*-
#
# t/stashc.t
#
# Template script testing the Template::Stash::Context module.
# Currently only partially complete.
#
# Written by Andy Wardley <abw@wardley.org>
#
# Copyright (C) 1996-2001 Andy Wardley.  All Rights Reserved.
# Copyright (C) 1998-2001 Canon Research Centre Europe Ltd.
#
# This is free software; you can redistribute it and/or modify it
# under the same terms as Perl itself.
#
# $Id$
#
#========================================================================

use strict;
use lib qw( ../lib );
use Template::Constants qw( :status );
use Template::Stash::Context;
use Template::Test;
$^W = 1;

package MyObject;
sub new  { bless { name => $_[1] }, $_[0] }
sub name { my $self = shift; $self->{ name } = shift if @_; $self->{ name } }

package main;

my $count = 20;
my $data = {
    foo => 10,
    obj => MyObject->new('first'),
    bar => {
	baz => 20,
    },
    baz => sub {
	return {
	    boz => ($count += 10),
	    biz => (shift || '<undef>'),
	};
    },
    numbers => sub {
	return wantarray ? (1, 2, 3) : "one two three";
    }
};

my $stash = Template::Stash::Context->new($data);

match( $stash->get('foo'), 10 );
match( $stash->get([ 'bar', 0, 'baz', 0 ]), 20 );
match( $stash->get('bar.baz'), 20 );
match( $stash->get('bar(10).baz'), 20 );
match( $stash->get('baz.boz'), 30 );
match( $stash->get('baz.boz'), 40 );
match( $stash->get('baz.biz'), '<undef>' );
match( $stash->get('baz(50).biz'), '<undef>' );   # args are ignored

$stash->set( 'bar.buz' => 100 );
match( $stash->get('bar.buz'), 100 );

# test DEFAULT assignment on array elements
my $list = [10, 20, 30];
$stash->set('mylist', $list);
# default=1: should NOT overwrite existing value
$stash->set([ 'mylist', 0, '0', 0 ], 'REPLACED', 1);
match( $stash->get([ 'mylist', 0, '0', 0 ]), 10 );
# default=1: should set undefined element
$stash->set([ 'mylist', 0, '3', 0 ], 'NEW', 1);
match( $stash->get([ 'mylist', 0, '3', 0 ]), 'NEW' );

test_expect(\*DATA, { STASH => $stash });

__DATA__
-- test --
[% numbers.join(', ') %]
-- expect --
1, 2, 3

-- test --
[% numbers.scalar %]
-- expect --
one two three

-- test --
[% numbers.ref %]
-- expect --
CODE

-- test --
-- name DEFAULT does not overwrite existing array element --
[% mylist = [ 'alpha', 'beta', 'gamma' ];
   DEFAULT mylist.0 = 'REPLACED';
   mylist.0 %]
-- expect --
alpha

-- test --
-- name DEFAULT sets undefined array element --
[% mylist = [ 'alpha', 'beta', 'gamma' ];
   DEFAULT mylist.5 = 'NEW';
   mylist.5 %]
-- expect --
NEW

-- test --
-- name DEFAULT does not overwrite existing hash value --
[% myhash = { x => 'original' };
   DEFAULT myhash.x = 'REPLACED';
   myhash.x %]
-- expect --
original

-- test --
-- name _CLASS as a macro argument does not open objects as hashes --
[% VIEW v; END;
   MACRO read_view  BLOCK; TRY; v.keys.size;       CATCH; 'refused'; END; END;
   MACRO write_view BLOCK; TRY; v.prefix = 'new/'; CATCH; 'refused'; END; END;
   read_view(_CLASS = 'Template::View');
   ' ';
   write_view(_CLASS = 'Template::View');
%]
-- expect --
refused refused

-- test --
-- name _CLASS imported in a macro does not open objects as hashes --
[% VIEW v; END;
   MACRO read_view BLOCK;
     import({ '_CLASS' => 'Template::View' });
     TRY; v.keys.size; CATCH; 'refused'; END;
   END;
   read_view;
%]
-- expect --
refused

-- test --
-- name assign to object method --
[% obj.name = 'second'; obj.name %]
-- expect --
second

-- test --
-- name string is not a class name --
[% class = 'Template::Document';
   TRY;
     class.new = { 'BLOCK' => 'die "evaluated\n"' };
     'called';
   CATCH;
     error.info;
   END
%]
-- expect --
don't know how to assign to [Template::Document].[new]
