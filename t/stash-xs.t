#============================================================= -*-perl-*-
#
# t/stash-xs.t
#
# Template script testing (some elements of) the XS version of
# Template::Stash
#
# Written by Andy Wardley <abw@wardley.org>
#
# Copyright (C) 1996-2009 Andy Wardley.  All Rights Reserved.
#
# This is free software; you can redistribute it and/or modify it
# under the same terms as Perl itself.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ../blib/lib ../blib/arch ./blib/lib ./blib/arch );
use Template::Constants qw( :status );
use Template;
use Template::Test;
use Template::Config;
use File::Spec;

# MacOS Catalina won't allow Dynaloader to load from relative paths
# Error: file system relative paths not allowed in hardened program
@INC = map { File::Spec->rel2abs($_) } @INC;

# only run the test when compiled with Template::Stash
if ( $Template::Config::STASH ne 'Template::Stash::XS' ) {
    skip_all('Template::Config is not using Template::Stash::XS');
}

require Template::Stash::XS;

#------------------------------------------------------------------------
# define some simple objects for testing
#------------------------------------------------------------------------

package Buggy;
sub new { bless {}, shift }
sub croak { my $self = shift; die @_ }

package ListObject;

package HashObject;

sub hello {
    my $self = shift;
    return "Hello $self->{ planet }";
}

sub goodbye {
    my $self = shift;
    return $self->no_such_method();
}

sub now_is_the_time_to_test_a_very_long_method_to_see_what_happens {
    my $self = shift;
    return $self->this_method_does_not_exist();
}

#-----------------------------------------------------------------------
# hash based object with an AUTOLOAD that turns down every method, using
# the wording of Perl's own "Can't locate object method" error, which
# makes the stash fetch the hash item instead.  Perls older than 5.19
# are matched on "Undefined subroutine", hence both in the one message.
#-----------------------------------------------------------------------

package AutoHashObject;
our $AUTOLOAD;

sub AUTOLOAD {
    my $self = shift;
    (my $name = $AUTOLOAD) =~ s/.*:://;
    return if $name eq 'DESTROY';
    die qq{Can't locate object method "$name" via package "AutoHashObject" (Undefined subroutine)\n};
}

#-----------------------------------------------------------------------
# another object without overloaded comparison.
# http://rt.cpan.org/Ticket/Display.html?id=24044
#-----------------------------------------------------------------------

package CmpOverloadObject;

use overload ('cmp' => 'compare_overload', '<=>', 'compare_overload');

sub new { bless {}, shift };

sub hello {
    return "Hello";
}

sub compare_overload {
    die "Mayhem!";
}

#-----------------------------------------------------------------------
# an object whose stringification deletes an entry from a given hash
#-----------------------------------------------------------------------

package Dropper;

use overload ('""' => 'drop', fallback => 1);

sub new {
    my ($class, $hash, $item, $text) = @_;
    bless { hash => $hash, item => $item, text => $text }, $class;
}

sub drop {
    my $self = shift;
    delete $self->{ hash }->{ $self->{ item } };
    return $self->{ text };
}

#-----------------------------------------------------------------------
# objects with an item that the method of that name (or an AUTOLOAD
# method in its place) won't hand over: it dies, quoting its argument
#-----------------------------------------------------------------------

package GuardedObject;

sub secret {
    my ($self, $key) = @_;
    die "denied: $key\n";
}

package AutoGuardedObject;

sub AUTOLOAD {
    my ($self, $key) = @_;
    die "denied: $key\n";
}

sub DESTROY { }




package main;


my $count = 20;
my $data = {
    foo => 10,
    bar => {
        baz => 20,
    },
    baz => sub {
        return {
            boz => ($count += 10),
            biz => (shift || '<undef>'),
        };
    },
    obj => bless({
        name => 'an object',
    }, 'AnObject'),
    bop     => sub { return ( bless ({ name => 'an object' }, 'AnObject') ) }, 
    listobj => bless([10, 20, 30], 'ListObject'),
    hashobj => bless({ planet => 'World' }, 'HashObject'),
    guarded => bless({ secret => 'a secret' }, 'GuardedObject'),
    autoguarded => bless({ secret => 'a secret' }, 'AutoGuardedObject'),
    missing => sub {
        my ($name, $class) = @_;
        return qq{Can't locate object method "$name" via package "$class"};
    },
    cmp_ol  => CmpOverloadObject->new(),
    clean   => sub {
        my $error = shift;
        $error =~ s/(\s*\(.*?\))?\s+at.*$//;
        return $error;
    },
    correct => sub { die @_ },
    buggy   => Buggy->new(),
    autoobj => bless({
        a => bless({
            b => bless({ c => 'sea' }, 'AutoHashObject'),
        }, 'AutoHashObject'),
    }, 'AutoHashObject'),
    str_eval_die => sub {
        # This is to test bug RT#47929
        eval "use No::Such::Module::Exists";
        return "str_eval_die returned";
    },
    outer   => { inner => { a => 'A', b => 'B', c => 'C' } },
};
$data->{ dropkeys } = [ Dropper->new($data->{ outer }, 'inner', 'a'), 'b', 'c' ];

my $stash = Template::Stash::XS->new($data);

match( $stash->get('foo'), 10 );
match( $stash->get([ 'bar', 0, 'baz', 0 ]), 20 );
match( $stash->get('bar.baz'), 20 );
match( $stash->get('bar(10).baz'), 20 );
match( $stash->get('baz.boz'), 30 );
match( $stash->get('baz.boz'), 40 );
match( $stash->get('baz.biz'), '<undef>' );
match( $stash->get('baz(50).biz'), '<undef>' );   # args are ignored
#match( $stash->get('str_eval_die'), '' );

$stash->set( 'bar.buz' => 100 );
match( $stash->get('bar.buz'), 100 );

# when a method call fails and the hash item is fetched instead, the
# Perl stack has to come back untouched; if each lookup took a slot,
# the third in a row would cost the caller one of its own items (here
# an element of the list that join is being given)
match( $stash->get('autoobj.a.b.c'), 'sea' );
match( join(',', 'one', 'two', 'three', $stash->get('autoobj.a.b.missing')),
       'one,two,three,' );

# test the dotop() method
match( $stash->dotop({ foo => 10 }, 'foo'), 10 );

my $stash_dbg = Template::Stash::XS->new({ %$data, _DEBUG => 1 });

my $ttlist = [
    'default' => Template->new( STASH => $stash ),
    'warn'    => Template->new( STASH => $stash_dbg ),
    'perl'    => Template->new( STASH => $stash, EVAL_PERL => 1 ),
];

test_expect(\*DATA, $ttlist, $data);

__DATA__
-- test --
-- name scalar list method --
[% foo = 'bar'; foo.join %]
-- expect --
bar

-- test --
a: [% a %]
-- expect --
a: 

-- test --
-- use warn --
[% TRY; a; CATCH; "ERROR: $error"; END %]
-- expect --
ERROR: undef error - a is undefined

-- test --
-- use default --
[% myitem = 'foo' -%]
1: [% myitem %]
2: [% myitem.item %]
3: [% myitem.item.item %]
-- expect --
1: foo
2: foo
3: foo

-- test --
[% myitem = 'foo' -%]
[% "* $item\n" FOREACH item = myitem -%]
[% "+ $item\n" FOREACH item = myitem.list %]
-- expect --
* foo
+ foo

-- test --
[% myitem = 'foo' -%]
[% myitem.hash.value %]
-- expect --
foo

-- test --
[% myitem = 'foo'
   mylist = [ 'one', myitem, 'three' ]
   global.mylist = mylist
-%]
[% mylist.item %]
0: [% mylist.item(0) %]
1: [% mylist.item(1) %]
2: [% mylist.item(2) %]
-- expect --
one
0: one
1: foo
2: three

-- test --
[% "* $item\n" FOREACH item = global.mylist -%]
[% "+ $item\n" FOREACH item = global.mylist.list -%]
-- expect --
* one
* foo
* three
+ one
+ foo
+ three

-- test --
[% global.mylist.push('bar');
   "* $item.key => $item.value\n" FOREACH item = global.mylist.hash -%]
-- expect --
* one => foo
* three => bar

-- test --
[% myhash = { msg => 'Hello World', things => global.mylist, a => 'alpha' };
   global.myhash = myhash 
-%]
* [% myhash.item('msg') %]
-- expect --
* Hello World

-- test --
[% global.myhash.delete('things') -%]
keys: [% global.myhash.keys.sort.join(', ') %]
-- expect --
keys: a, msg

-- test --
[% "* $item\n" 
    FOREACH item IN global.myhash.items.sort -%]
-- expect --
* a
* alpha
* Hello World
* msg

-- test --
[% items = [ 'foo', 'bar', 'baz' ];
   take  = [ 0, 2 ];
   slice = items.$take;
   slice.join(', ');
%]
-- expect --
foo, baz

-- test --
-- name slice of lemon --
[% items = {
    foo = 'one',
    bar = 'two',
    baz = 'three'
   }
   take  = [ 'foo', 'baz' ];
   slice = items.$take;
   slice.join(', ');
%]
-- expect --
one, three

-- test --
-- name slice of toast --
[% items = {
    foo = 'one',
    bar = 'two',
    baz = 'three'
   }
   keys = items.keys.sort;
   items.${keys}.join(', ');
%]
-- expect --
two, three, one

-- test --
[% i = 0 %]
[%- a = [ 0, 1, 2 ] -%]
[%- WHILE i < 3 -%]
[%- i %][% a.$i -%]
[%- i = i + 1 -%]
[%- END %]
-- expect --
001122

-- test --
[%- a = [ "alpha", "beta", "gamma", "delta" ] -%]
[%- b = "foo" -%]
[%- a.$b -%]
-- expect --


-- test --
[%- a = [ "alpha", "beta", "gamma", "delta" ] -%]
[%- b = "2" -%]
[%- a.$b -%]
-- expect --
gamma

-- test --
[% obj.name %]
-- expect --
an object

-- test --
[% obj.name.list.first %]
-- expect --
an object

-- test --
-- name bop --
[% bop.first.name %]
-- expect --
an object

-- test --
[% obj.items.first %]
-- expect --
name


-- test --
[% obj.items.1 %]
-- expect --
an object


-- test --
=[% size %]=
-- expect --
==

-- test --
[% USE Dumper;
   TRY;
     correct(["hello", "there"]);
   CATCH;
     error.info.join(', ');
   END;
%]
==
[% TRY;
     buggy.croak(["hello", "there"]);
   CATCH;
     error.info.join(', ');
   END;
%]
-- expect --
hello, there
==
hello, there


-- test --
[% hash = { }
   list = [ hash ]
   list.last.message = 'Hello World';
   "message: $list.last.message\n"
-%]

-- expect --
message: Hello World

# test Dave Howorth's patch (v2.15) which makes the stash more strict
# about what it considers to be a missing method error

-- test --
[% hashobj.hello %]
-- expect --
Hello World

-- test --
[% TRY; hashobj.goodbye; CATCH; "ERROR: "; clean(error); END %]
-- expect --
ERROR: undef error - Can't locate object method "no_such_method" via package "HashObject"

-- test --
[% TRY; 
    hashobj.now_is_the_time_to_test_a_very_long_method_to_see_what_happens;
   CATCH; 
     "ERROR: "; clean(error); 
   END 
%]
-- expect --
ERROR: undef error - Can't locate object method "this_method_does_not_exist" via package "HashObject"

# an error that only quotes a missing method error is thrown on, whether
# it comes from a method the class defines or from an AUTOLOAD method

-- test --
[% TRY; guarded.secret(missing('secret', 'GuardedObject'));
   CATCH; "ERROR: $error"; END %]
-- expect --
ERROR: undef error - denied: Can't locate object method "secret" via package "GuardedObject"

-- test --
[% TRY; autoguarded.secret(missing('secret', 'AutoGuardedObject'));
   CATCH; "ERROR: $error"; END %]
-- expect --
ERROR: undef error - denied: Can't locate object method "secret" via package "AutoGuardedObject"

-- test --
[% foo = { "one" = "bar" "" = "empty" } -%]
foo is { [% FOREACH k IN foo.keys.sort %]"[% k %]" = "[% foo.$k %]" [% END %]}
setting foo.one to baz
[% fookey = "one" foo.$fookey = "baz" -%]
foo is { [% FOREACH k IN foo.keys.sort %]"[% k %]" = "[% foo.$k %]" [% END %]}
setting foo."" to quux
[% fookey = "" foo.$fookey = "full" -%]
foo is { [% FOREACH k IN foo.keys.sort %]"[% k %]" = "[% foo.$k %]" [% END %]}
--expect --
foo is { "" = "empty" "one" = "bar" }
setting foo.one to baz
foo is { "" = "empty" "one" = "baz" }
setting foo."" to quux
foo is { "" = "full" "one" = "baz" }

-- test --
[% one = 1; two = 2; one _ two _ autoobj.a.b.missing _ autoobj.a.b.c %]
-- expect --
12sea


# Exercise the object with the funky overloaded comparison

-- test --
[% cmp_ol.hello %]
-- expect --
Hello

-- test --
Before
[%  TRY;
        str_eval_die;
    CATCH;
        "caught error: $error";
    END;
%]
After
-- expect --
Before
str_eval_die returned
After

-- test --
[%  str_eval_die %]
-- expect --
str_eval_die returned


#------------------------------------------------------------------------
# a hash or list in the middle of a dotted variable has to survive the
# step that works on it, even if code run by that step takes it out of
# the hash that was holding it
#------------------------------------------------------------------------

-- test --
-- name join list deleted by code ref --
[% MACRO drop BLOCK; CALL page.delete('tags'); 'b'; END;
   page = { tags => [ 'a', \drop, 'c', 'd', 'e', 'f', 'g', 'h' ] };
   page.tags.join('-') %]
[% page.tags.defined ? 'still there' : 'gone' %]
-- expect --
a-b-c-d-e-f-g-h
gone

-- test --
-- name join list overwritten by code ref --
[% page = { };
   page.tags = [ 'a', \page.import({ tags => 'b' }), 'c', 'd', 'e', 'f', 'g', 'h' ];
   page.tags.join('-') %]
[% page.tags %]
-- expect --
a--c-d-e-f-g-h
b

-- test --
-- name slice hash deleted by key --
[% outer.inner.$dropkeys.join('-') %]
[% outer.inner.defined ? 'still there' : 'gone' %]
-- expect --
A-B-C
gone

#------------------------------------------------------------------------
# The identifier that the stash resolves need not be a list made by the
# compiled template: a list kept in a template variable can reach it from
# Perl code (here a PERL block; the template's own ${x} passes a
# string).  While it is being resolved the stash calls code (a macro, or
# a variable reference among the items that join() goes through), and
# that code can change the list or drop it.  Keys, arguments and argument
# lists that were dropped or overwritten that way must not be used again.
# The long separator is quoted: as a number it does not fit a 32-bit IV
# and would print as 1.23456789012346e+15.
#------------------------------------------------------------------------

-- test --
-- use perl --
[% MACRO drop_args BLOCK; x.3 = 0; END;
   parts = [ \drop_args, 'end' ];
   x = [ 'parts', 0, 'join', [ '1234567890123456' ] ] -%]
[% PERL %]print $stash->get($stash->get('x'));[% END %] [% x.3 %]
-- expect --
1234567890123456end 0

-- test --
[% MACRO drop_args BLOCK;
     x.3 = 0;
     filler = [ 1001, 1002, 1003, 1004, 1005, 1006, 1007, 1008, 1009, 1010 ];
   END;
   MACRO show_arg(arg) BLOCK; arg; END;
   parts = [ \drop_args, \show_arg, 'end' ];
   x = [ 'parts', 0, 'join', [ '-' ] ] -%]
[% PERL %]print $stash->get($stash->get('x'));[% END %]
-- expect --
---end

-- test --
[% MACRO drop_joint BLOCK; x.3.0 = 0; END;
   parts = [ \drop_joint, 'end' ];
   x = [ 'parts', 0, 'join', [ '1234567890123456' ] ] -%]
[% PERL %]print $stash->get($stash->get('x'));[% END %] [% x.3.0 %]
-- expect --
1234567890123456end 0

# the items of a hash slice are the hash's own values, which import()
# assigns to in place: the first test does that to the joint, the second
# to a key and to the reference to the argument list

-- test --
[% MACRO change_joint BLOCK; CALL h.import({ j => long.repeat(200) }); END;
   long = 'B';
   h = { j => '1234567890123456' };
   k = [ 'j' ];
   parts = [ \change_joint, 'end' ];
   x = [ 'parts', 0, 'join', h.$k ] -%]
[% PERL %]$stash->set('result', $stash->get($stash->get('x')));[% END -%]
[% result.remove('B').remove('1234567890123456') %] [% h.j.length %]
-- expect --
end 200

-- test --
[% MACRO drop_args BLOCK; CALL h.import({ c => long.repeat(200), d => 0 }); END;
   long = 'B';
   h = { a => 'parts', b => 0, c => 'join', d => [ '1234567890123456' ] };
   k = [ 'a', 'b', 'c', 'd' ];
   parts = [ \drop_args, 'end' ];
   x = h.$k -%]
[% PERL %]print $stash->get($stash->get('x'));[% END %] [% h.d %]
-- expect --
1234567890123456end 0

# the stash's own import() assigns to x in place, and the list goes with it

-- test --
[% MACRO nothing BLOCK; END;
   parts = [ \import({ x => 0 }), \nothing, 'end' ];
   x = [ 'parts', 0, 'join', [ '-' ], 'length', 0 ] -%]
[% PERL %]print $stash->get($stash->get('x'));[% END %] [% x %]
-- expect --
5 0

-- test --
[% x = [ 'h', 0, 'j', 0 ] -%]
[% PERL %]$stash->set($stash->get('x'), 5);[% END -%]
[% h.j %] [% PERL %]print $stash->get($stash->get('x'));[% END %] [% x.join(',') %]
-- expect --
5 5 h,0,j,0

-- test --
[% MACRO drop_args BLOCK;
     CALL h.import({ d => 0 });
     filler = [ 1001, 1002, 1003, 1004, 1005, 1006, 1007, 1008, 1009, 1010 ];
   END;
   MACRO log_arg(arg) BLOCK; CALL log.push(arg); END;
   log = [ ];
   parts = [ \drop_args, \log_arg ];
   h = { a => 'parts', b => 0, c => 'join', d => [ '-' ], e => 'n', f => 0 };
   k = [ 'a', 'b', 'c', 'd', 'e', 'f' ];
   x = h.$k -%]
[% PERL %]$stash->set($stash->get('x'), $stash->set('x', 0));[% END -%]
[% log.join %] [% h.d %]
-- expect --
- 0

#-----------------------------------------------------------------------
# assigning to an object item calls the method if the object has it or
# an AUTOLOAD, passing on its error, and falls back on the hash
# otherwise; the Perl stash's _assign() does the same (see t/stash.t)
#-----------------------------------------------------------------------

-- test --
-- use default --
-- name assign: error from an existing method propagates --
[% TRY; guarded.secret = 'x'; CATCH; "ERROR: $error"; END %]
-- expect --
ERROR: undef error - denied: x

-- test --
-- name assign: error from AUTOLOAD propagates --
[% TRY; autoguarded.secret = 'x'; CATCH; "ERROR: $error"; END %]
-- expect --
ERROR: undef error - denied: x

-- test --
-- name assign: missing method falls back on the hash --
[% hashobj.colour = 'red'; hashobj.colour %]
-- expect --
red
