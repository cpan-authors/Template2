#============================================================= -*-perl-*-
#
# t/dumper.t
#
# Test the Dumper plugin.
#
# Written by Simon Matthews <sam@knowledgepool.com>
#
# This is free software; you can redistribute it and/or modify it
# under the same terms as Perl itself.
#
# $Id$
#
#========================================================================

use strict;
use lib qw( ./lib ../lib );
our $DEBUG;
use Template::Test;
use Template::Stash;
$^W = 1;

my $params = {
    'baz' => 'boo',
};

$DEBUG = 0;

# run on the default stash (XS when it was built) and on the Perl stash
my $engines = [
    default => Template->new(),
    perl    => Template->new( STASH => Template::Stash->new() ),
];

test_expect(\*DATA, $engines, { params => $params });

#------------------------------------------------------------------------

__DATA__
[% USE Dumper -%]
Dumper

-- expect --
Dumper

-- test --
[% USE Dumper -%]
[% Dumper.dump({ foo = 'bar' }, 'hello' ) -%]

-- expect --
$VAR1 = {
          'foo' => 'bar'
        };
$VAR2 = 'hello';


-- test --
[% USE Dumper -%]
[% Dumper.dump(params) -%]

-- expect --
$VAR1 = {
          'baz' => 'boo'
        };

-- test --
[% USE Dumper -%]
[% Dumper.dump_html(params) -%]

-- expect --
$VAR1 = {<br>
          &#39;baz&#39; =&gt; &#39;boo&#39;<br>
        };<br>

-- test --
[% USE dumper(indent=1, pad='> ', varname="frank") -%]
[% dumper.dump(params) -%]

-- expect --
> $frank1 = {
>   'baz' => 'boo'
> };

-- test --
[% USE dumper(Pad='>> ', Varname="bob") -%]
[% dumper.dump(params) -%]

-- expect --
>> $bob1 = {
>>           'baz' => 'boo'
>>         };

-- test --
[% USE Dumper -%]
[% Dumper.dump(params) -%]

-- expect --
$VAR1 = {
          'baz' => 'boo'
        };

-- test --
-- name Sortkeys flag --
[% USE dumper(Sortkeys=1, Indent=0) -%]
[% dumper.dump({ c = 'C', a = 'A', d = 'D', b = 'B' }) %]
-- expect --
$VAR1 = {'a' => 'A','b' => 'B','c' => 'C','d' => 'D'};

-- test --
-- name Sortkeys code reference is not called --
[% seen = [ 'a' ];
   USE dumper(Sortkeys = \seen.splice(0, 1), Indent=0);
   dumper.dump({ c = 'C', a = 'A', d = 'D', b = 'B' }) %]
[% seen.join %]
-- expect --
$VAR1 = {'a' => 'A','b' => 'B','c' => 'C','d' => 'D'};
a

-- test --
-- name sortkeys code reference does not receive private members --
[% seen = [ '_CONTEXT' ];
   USE dumper(sortkeys = \seen.splice(0, 1));
   text = dumper.dump(dumper);
   seen.join %]
-- expect --
_CONTEXT

-- test --
-- name Freezer method is not called --
[% USE dumper(Freezer='DESTROY', Indent=0);
   text = dumper.dump(dumper);
   dumper.dump('thawed') %]
-- expect --
$VAR1 = 'thawed';

-- test --
-- name Data::Dumper object is not returned --
[% USE Dumper -%]
[[% Dumper.get_dump_obj(params) %]]
-- expect --
[]

-- test --
-- use perl --
-- name Perl stash: Sortkeys flag --
[% USE dumper(Sortkeys=1, Indent=0) -%]
[% dumper.dump({ c = 'C', a = 'A', d = 'D', b = 'B' }) %]
-- expect --
$VAR1 = {'a' => 'A','b' => 'B','c' => 'C','d' => 'D'};

-- test --
-- use perl --
-- name Perl stash: Sortkeys code reference is not called --
[% seen = [ 'a' ];
   USE dumper(Sortkeys = \seen.splice(0, 1), Indent=0);
   dumper.dump({ c = 'C', a = 'A', d = 'D', b = 'B' }) %]
[% seen.join %]
-- expect --
$VAR1 = {'a' => 'A','b' => 'B','c' => 'C','d' => 'D'};
a

-- test --
-- use perl --
-- name Perl stash: sortkeys code reference does not receive private members --
[% seen = [ '_CONTEXT' ];
   USE dumper(sortkeys = \seen.splice(0, 1));
   text = dumper.dump(dumper);
   seen.join %]
-- expect --
_CONTEXT

-- test --
-- use perl --
-- name Perl stash: Freezer method is not called --
[% USE dumper(Freezer='DESTROY', Indent=0);
   text = dumper.dump(dumper);
   dumper.dump('thawed') %]
-- expect --
$VAR1 = 'thawed';

-- test --
-- use perl --
-- name Perl stash: Data::Dumper object is not returned --
[% USE Dumper -%]
[[% Dumper.get_dump_obj(params) %]]
-- expect --
[]
