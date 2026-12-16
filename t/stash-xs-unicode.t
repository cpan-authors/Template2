#============================================================= -*-perl-*-
#
# t/stash-xs-unicode.t
#
# Template script to test unicode data with the XS Stash
#
# Written by Andy Wardley <abw@wardley.org> based on code provided
# by Максим Вуец.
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
use utf8;
use Template;
use Template::Test;
use Template::Config;
use File::Spec;

# MacOS Catalina won't allow Dynaloader to load from relative paths
# Error: file system relative paths not allowed in hardened program
@INC = map { File::Spec->rel2abs($_) } @INC;

BEGIN {
    unless ($] > 5.007) {
        skip_all("perl < 5.8 can't do unicode well enough\n");
    }
}

# only run the test when compiled with Template::Stash
if ( $Template::Config::STASH ne 'Template::Stash::XS' ) {
    skip_all('Template::Config is not using Template::Stash::XS');
}

require Template::Stash::XS;

binmode STDOUT, ':utf8';

my $data = {
    ascii => 'key',
    utf8  => 'ключ',
    hash  => {
        key  => 'value',
        ключ => 'значение'
    },
    str => 'щука',
    wide   => [ "\x{263a}", '', 'b' ],
    bytes  => [ "\xE9", 'b' ],
    latin1 => "\xB7",              # a Latin-1 byte string, UTF8 flag off
    arrow  => "\x{2192}",
    jose   => 'José',
    # what the UTF-8 bytes of 'José' spell when taken for Latin-1: another key
    other  => 'JosÃ©',
};


test_expect(\*DATA, undef, $data);

__DATA__
-- test --
-- name ASCII key --
ascii = [% ascii %]
hash.$ascii = [% hash.$ascii %]
-- expect --
ascii = key
hash.$ascii = value

-- test --
-- name UTF8 length --
str.length = [% str.length %]
-- expect --
str.length = 4

-- test --
-- name UTF8 key fetch --
utf8 = [% utf8 %]
hash.$utf8 = hash.[% utf8 %] = [% hash.$utf8 %]
-- expect --
utf8 = ключ
hash.$utf8 = hash.ключ = значение

-- test --
-- name UTF8 key assign --
[% value = hash.$utf8; hash.$value = utf8 -%]
value = [% value %]
hash.$value = hash.[% value %] = [% hash.$value %]
-- expect --
value = значение
hash.$value = hash.значение = ключ

-- test --
-- name join UTF8 items with a non-UTF8 separator --
[% joined = wide.join(latin1) -%]
joined = [% joined %]
joined.length = [% joined.length %]
joined.substr(-2) = [% joined.substr(-2) %]
-- expect --
joined = ☺··b
joined.length = 4
joined.substr(-2) = ·b

-- test --
-- name join non-UTF8 items with a UTF8 separator --
[% joined = bytes.join(arrow) -%]
joined = [% joined %]
joined.length = [% joined.length %]
-- expect --
joined = é→b
joined.length = 3

-- test --
-- name UTF8 key intermediate hash --
[% tree.$utf8.one = 1; tree.$utf8.two = 2 -%]
tree.keys = [% tree.keys.join(', ') %]
tree.$utf8.one = [% tree.$utf8.one %]
tree.$utf8.two = [% tree.$utf8.two %]
-- expect --
tree.keys = ключ
tree.$utf8.one = 1
tree.$utf8.two = 2

-- test --
-- name UTF8 key intermediate hash is not visible under another key --
[% notes.$jose.text = 'private' -%]
jose reads [[% notes.$jose.text %]]
other reads [[% notes.$other.text %]]
-- expect --
jose reads [private]
other reads []

-- test --
-- name UTF8 key hash slice --
[% keys = [ascii, utf8]; hash.$keys.join(', ') %]
-- expect --
value, значение

-- test --
-- name UTF8 key hash slice does not return another key --
[% users.$other = 'private'; keys = [jose]; users.$keys.size %]
-- expect --
0
