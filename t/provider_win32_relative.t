#============================================================= -*-perl-*-
#
# t/provider_win32_relative.t
#
# Win32 accepts a backslash as a directory separator, and reads 'C:foo'
# as a name relative to the current directory of drive C.  Template names
# that get out of the INCLUDE_PATH by either route must be turned down
# unless the RELATIVE option is set, the same as '../foo' is.
#
# None of this needs a Windows machine: File::Spec::Win32 is pure Perl,
# and Template::Provider and Template::Context make up their minds about
# the platform at the moment they are loaded.  Loading all three while
# $^O says 'MSWin32' is therefore enough to exercise the Win32 code.
#
# This is free software; you can redistribute it and/or modify it
# under the same terms as Perl itself.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ./blib/arch ../blib/arch );

# require, not use: the modules must be loaded after $^O has been changed
BEGIN {
    local $^O = 'MSWin32';
    require File::Spec;
    require Template;
    require Template::Context;
}

use Test::More;
use Template::Constants qw( :status );

# something loaded File::Spec before we could, so this is not Win32
plan skip_all => 'File::Spec::Win32 is not in use'
    unless File::Spec->isa('File::Spec::Win32');

#------------------------------------------------------------------------
# a provider whose "file system" is the %FILES hash, and which records
# every path it is asked to look at in @PATHS
#------------------------------------------------------------------------

package My::Provider;
use base 'Template::Provider';

our %FILES = (
    'C:\app\templates\page.tt'     => 'This is the page',
    'C:\app\templates\sub\page.tt' => 'This is the sub page',
    'C:\app\secret.txt'            => 'SECRET outside the INCLUDE_PATH',
    'D:secret.txt'                 => 'SECRET on another drive',
    'D:..\secret.txt'              => 'SECRET on another drive',
);
our @PATHS;

sub _template_modified {
    my ($self, $path) = @_;
    push @PATHS, $path;
    return exists $FILES{ $path } ? 1 : undef;
}

sub _template_content {
    my ($self, $path) = @_;
    push @PATHS, $path;
    my @result = exists $FILES{ $path }
        ? ($FILES{ $path }, undef, 1)
        : (undef, "$path: not found");
    return wantarray ? @result : $result[0];
}

package main;

my @incpath  = ('C:/app/templates', '.');

# names that leave the INCLUDE_PATH, or are relative in some other way
my @relative = (
    '../secret.txt',
    '..\secret.txt',
    '..\../secret.txt',
    'sub\..\..\secret.txt',
    'sub/..\..\secret.txt',
    'sub\../..\secret.txt',
    '.\page.tt',
    'D:secret.txt',
    'D:..\secret.txt',
    'D:../secret.txt',
);

# ordinary names of templates that exist
my @plain = (
    'page.tt',
    'sub\page.tt',
    'sub/page.tt',
);

# ordinary names of templates that do not, dots and all
my @missing = (
    'missing.tt',
    'sub\..missing',
    '..missing',
);

#------------------------------------------------------------------------
# straight at the provider
#------------------------------------------------------------------------

my $provider = My::Provider->new({ INCLUDE_PATH => \@incpath });

foreach my $method (qw( fetch load )) {
    foreach my $name (@relative) {
        @My::Provider::PATHS = ();
        my ($data, $error) = $provider->$method($name);
        is( $error, STATUS_ERROR, "$method('$name') is an error" );
        like( $data, qr/relative paths are not allowed/,
              "$method('$name') is refused as a relative path" );
        is( "@My::Provider::PATHS", '',
            "$method('$name') does not look for a file" );
    }
    foreach my $name (@missing) {
        @My::Provider::PATHS = ();
        my ($data, $error) = $provider->$method($name);
        is( $error, STATUS_DECLINED, "$method('$name') is declined" );
        is( $My::Provider::PATHS[0], "C:\\app\\templates\\$name",
            "$method('$name') looks in the INCLUDE_PATH" );
    }
}

foreach my $name (@plain) {
    my ($data, $error) = $provider->load($name);
    ok( ! $error, "load('$name') is not an error" );
    like( $data, qr/^This is the (sub )?page$/, "load('$name') loads the page" );
}

# an INCLUDE_PATH without a drive letter must make no difference
$provider = My::Provider->new({ INCLUDE_PATH => 'templates', TOLERANT => 1 });

foreach my $name (@relative) {
    @My::Provider::PATHS = ();
    my ($data, $error) = $provider->fetch($name);
    is( $error, STATUS_DECLINED, "fetch('$name') is declined when TOLERANT" );
    is( "@My::Provider::PATHS", '', "fetch('$name') does not look for a file" );
}

# with RELATIVE set the very same names are welcome, and used untouched
$provider = My::Provider->new({ INCLUDE_PATH => \@incpath, RELATIVE => 1 });

foreach my $name ('..\secret.txt', 'D:secret.txt') {
    @My::Provider::PATHS = ();
    my ($data, $error) = $provider->fetch($name);
    is( $My::Provider::PATHS[0], $name,
        "fetch('$name') looks for the file as named when RELATIVE is set" );
}

#------------------------------------------------------------------------
# through process() and the directives that end up at the provider
#------------------------------------------------------------------------

my $tt = Template->new({
    LOAD_TEMPLATES => [ My::Provider->new({ INCLUDE_PATH => \@incpath }) ],
}) || die Template->error;

foreach my $name ('..\secret.txt', 'sub\..\..\secret.txt', 'D:secret.txt', 'D:..\secret.txt') {
    my %input = (
        'process()' => $name,
        'INCLUDE'   => \ "[% INCLUDE '$name' %]",
        'PROCESS'   => \ "[% PROCESS '$name' %]",
        'INSERT'    => \ "[% INSERT '$name' %]",
        'WRAPPER'   => \ "[% WRAPPER '$name' %]content[% END %]",
    );
    foreach my $via (sort keys %input) {
        my $output = '';
        ok( ! $tt->process($input{ $via }, { }, \$output), "$via of '$name' fails" );
        like( $tt->error, qr/relative paths are not allowed/,
              "$via of '$name' is refused as a relative path" );
        unlike( $output, qr/SECRET/, "$via of '$name' does not read the file" );
    }
}

foreach my $name (@plain) {
    my $output = '';
    ok( $tt->process(\ "[% INCLUDE '$name' %] / [% INSERT '$name' %]", { }, \$output),
        "INCLUDE and INSERT of '$name' work" ) || diag $tt->error;
    like( $output, qr{^(This is the (sub )?page) / \1$}, "'$name' is the page" );
}

#------------------------------------------------------------------------
# compiled file names: a drive letter keeps its ':' where the compiled
# file goes beside its source, and becomes a directory below COMPILE_DIR
#------------------------------------------------------------------------

$provider = Template::Provider->new({ COMPILE_EXT => '.ttc' });

is( $provider->_compiled_filename('C:\app\templates\page.tt'),
    'C:\app\templates\page.tt.ttc',
    'COMPILE_EXT alone: compiled file beside the source, path still absolute' );
is( $provider->_compiled_filename('C:\app\a:b.tt'), 'C:\app\ab.tt.ttc',
    'COMPILE_EXT alone: any other colon is still dropped' );

# no INCLUDE_PATH, so that new() creates no directory below COMPILE_DIR
$provider = Template::Provider->new({
    INCLUDE_PATH => [], COMPILE_DIR => 'C:\cache', COMPILE_EXT => '.ttc',
});

is( $provider->_compiled_filename('C:\app\templates\page.tt'),
    'C:\cache\C\app\templates\page.tt.ttc',
    'COMPILE_DIR: the drive letter loses its colon below COMPILE_DIR' );

done_testing();
