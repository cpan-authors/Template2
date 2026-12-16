#!/usr/bin/perl -w
#
# t/parser_filename.t
#
# Test that Template::Parser treats the name of a template file as data
# in the Perl code it generates, never as code: in the "#line" comments
# that location() writes (FILE_INFO, on by default) and in the DEBUG
# directives that are added for DEBUG_DIRS.
#

use strict;
use warnings;
use lib qw( ./lib ../lib ./blib/lib ../blib/lib ./blib/arch ../blib/arch );
use Test::More;
use File::Temp qw( tempdir );
use Template;
use Template::Parser;
use Template::Constants qw( :debug );

our $executed = 0;

my $dir = tempdir( CLEANUP => 1 );

sub write_template {
    my $name = shift;
    open(my $fh, '>', "$dir/$name") || return 0;
    print $fh '[% x = 10 %][% x %]';
    close($fh);
}

my @stashes = ('Template::Stash');
unshift(@stashes, 'Template::Stash::XS')
    if eval { require Template::Stash::XS; 1 };


#------------------------------------------------------------------------
# location() must return a single "#line" comment
#------------------------------------------------------------------------

my $parser = Template::Parser->new();
my $doc;

$doc = $parser->parse('[% x %]', { name => 'bar.html', path => 'foo/bar.html' })
    || die $parser->error;
like( $doc->{ BLOCK }, qr{^#line 1 "foo/bar\.html"$}m,
      'ordinary path is unchanged' );

foreach my $nl ("\n", "\r\n", "\r") {
    (my $show = $nl) =~ s/\r/CR/; $show =~ s/\n/LF/;
    my $name = "foo${nl}\$main::executed++; #.html";
    foreach my $info ({ name => $name }, { name => 'foo', path => "dir/$name" }) {
        $doc = $parser->parse('[% x %]', $info) || die $parser->error;
        my @lines = grep { /main::executed/ } split(/\n/, $doc->{ BLOCK });
        is( scalar @lines, 1, "$show: name is on one line" );
        like( $lines[0], qr/^#line 1 "/, "$show: name is in the #line comment" );
    }
}


#------------------------------------------------------------------------
# line break in the name of a template file or of its directory
#------------------------------------------------------------------------

my %names = (
    'LF in the file name'      => "index\n\$main::executed++; #.html",
    'CR LF in the file name'   => "index\r\n\$main::executed++; #.html",
    'LF in the directory name' => "sub\n\$main::executed++; #/index.html",
);

foreach my $what (sort keys %names) {
    my $name = $names{ $what };

    SKIP: {
        ($name !~ m{^(.*)/}s || mkdir("$dir/$1")) && write_template($name)
            || skip "cannot create a file with a line break in its name: $!",
                    3 * @stashes;

        foreach my $stash (@stashes) {
            local $Template::Config::STASH = $stash;
            my $tt  = Template->new( INCLUDE_PATH => $dir );
            my $out = '';
            $executed = 0;

            ok( $tt->process($name, { }, \$out), "$what: processed ($stash)" )
                || diag( $tt->error );
            is( $out, '10', "$what: output ($stash)" );
            is( $executed, 0, "$what: name was not executed ($stash)" );
        }
    }
}


#------------------------------------------------------------------------
# quote or backslash in the name of a template file with DEBUG_DIRS
#------------------------------------------------------------------------

%names = (
    'quote in the file name'     => "page'.(\$main::executed++).'.html",
    'backslash in the file name' => "page\\'.(\$main::executed++).'.html",
);

foreach my $what (sort keys %names) {
    my $name = $names{ $what };

    SKIP: {
        write_template($name)
            || skip "cannot create a file with a quote in its name: $!",
                    3 * @stashes;

        foreach my $stash (@stashes) {
            local $Template::Config::STASH = $stash;
            my $tt  = Template->new( INCLUDE_PATH => $dir, DEBUG => DEBUG_DIRS );
            my $out = '';
            $executed = 0;

            ok( $tt->process($name, { }, \$out), "$what: processed ($stash)" )
                || diag( $tt->error );
            like( $out, qr/^## \Q$name\E line 1 : \[% x %\] ##$/m,
                  "$what: debug message has the name ($stash)" );
            is( $executed, 0, "$what: name was not executed ($stash)" );
        }
    }
}

done_testing();
