#!/usr/bin/perl -w
#
# t/document_class_methods.t
#
# The Template::Document constructor, new(), evaluates Perl source, and
# write_perl_file() writes a file.  Both are class methods.  A template
# holds document objects in its 'template' and 'component' variables, so
# calling either method on an object must have no effect.
#

use strict;
use lib qw( ./lib ../lib ../blib/lib ../blib/arch ./blib/lib ./blib/arch );
use Test::More;
use File::Spec;
use File::Temp qw( tempdir );

use Template;
use Template::Config;
use Template::Document;

# MacOS Catalina won't allow Dynaloader to load from relative paths
@INC = map { File::Spec->rel2abs($_) } @INC;

our $EVALUATED = 0;

my $dir     = tempdir( CLEANUP => 1 );
my $file    = File::Spec->catfile($dir, 'written');
my $perl    = q{'$main::EVALUATED++; sub { 1 }'};
my $content = { BLOCK => 'sub { "compiled" }', DEFBLOCKS => { }, METADATA => { } };

#------------------------------------------------------------------------
# object invocant, called from Perl
#------------------------------------------------------------------------

{
    my $doc = Template::Document->new({ BLOCK => sub { 'main' } });
    isa_ok($doc, 'Template::Document');

    # the guard runs before BLOCK is evaluated
    my $new = eval { $doc->new({ BLOCK => '$main::EVALUATED++; sub { 1 }' }) };
    is($@, '', 'new() on an object does not die');
    ok(! defined $new, 'new() on an object returns undef');
    like($doc->error(), qr/new\(\) can only be called as a class method/,
        'new() on an object sets the error');

    $new = eval {
        $doc->new({
            BLOCK     => sub { 1 },
            DEFBLOCKS => { x => '$main::EVALUATED++; sub { 1 }' },
        })
    };
    ok(! defined $new, 'new() with DEFBLOCKS on an object returns undef');
    is($EVALUATED, 0, 'no Perl was evaluated');

    ok(! defined $doc->write_perl_file($file, $content),
        'write_perl_file() on an object returns undef');
    like($doc->error(), qr/write_perl_file\(\) can only be called as a class method/,
        'write_perl_file() on an object sets the error');
    ok(! -e $file, 'file was not written');
    is_deeply([ glob(File::Spec->catfile($dir, '*')) ], [ ], 'no temporary file remains');
}

#------------------------------------------------------------------------
# the same calls made by a template on 'template' and 'component'
#------------------------------------------------------------------------

my @stashes = ('Template::Stash');
push @stashes, 'Template::Stash::XS'
    if eval { require Template::Stash::XS; 1 };

foreach my $stash (@stashes) {
    local $Template::Config::STASH = $stash;
    my $tt = Template->new() || die Template->error();

    foreach my $doc (qw( template component )) {
        foreach my $call (
            "$doc.new({ 'BLOCK' => $perl })",
            "$doc.new({ 'BLOCK' => 'sub { 1 }', 'DEFBLOCKS' => { x => $perl } })",
            "$doc.write_perl_file(file, { 'BLOCK' => 'x', 'DEFBLOCKS' => { }, 'METADATA' => { } })",
        ) {
            my $out = '';
            $EVALUATED = 0;
            ok($tt->process(\"[% TRY; CALL $call; CATCH; END %]done", { file => $file }, \$out),
                "$stash: $call") || diag $tt->error();
            is($out, 'done', 'template was processed');
            is($EVALUATED, 0, 'no Perl was evaluated');
            ok(! -e $file, 'file was not written');
        }
    }
}

#------------------------------------------------------------------------
# class invocant: nothing changes
#------------------------------------------------------------------------

{
    my $doc = Template::Document->new({ BLOCK => '$main::EVALUATED++; sub { "compiled" }' });
    isa_ok($doc, 'Template::Document');
    is($EVALUATED, 1, 'new() on the class evaluates BLOCK');
    is($doc->block->(), 'compiled', 'BLOCK was compiled');

    ok(Template::Document->write_perl_file($file, $content),
        'write_perl_file() on the class returns true');
    ok(-s $file, 'compiled template was written');
}

done_testing();
