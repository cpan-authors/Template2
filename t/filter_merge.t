#!/usr/bin/perl -w
#
# t/filter_merge.t
#
# Check that Template::Plugin::Filter's merge_config() and merge_args()
# methods, and the Date plugin's constructor, accept nothing but an
# unblessed hash or list reference, so that an object handed to them by
# a template is never expanded into a copy of its (private) members.
#

use strict;
use lib qw( ./lib ../lib ./blib/arch ../blib/arch );
use Test::More;

use Template;
use Template::Stash;
use Template::Plugin::Date;

my @stashes = ('Template::Stash');
push @stashes, 'Template::Stash::XS' if eval { require Template::Stash::XS; 1 };

plan tests => 10 * @stashes;

for my $class (@stashes) {
    my $tt = Template->new({ STASH => $class->new });

    my $process = sub {
        my ($text) = @_;
        my $output = '';
        $tt->process(\$text, { }, \$output) || return 'ERROR: ' . $tt->error;
        return $output;
    };

    # tail of each directive: print the hash in c as sorted "key=value " pairs
    my $dump = q{ FOREACH p IN c.pairs; p.key; '='; p.value; ' '; END %]};

    #--------------------------------------------------------------------
    # merge_config()
    #--------------------------------------------------------------------

    is( $process->(q{[% USE f = Filter(a = 1); c = f.merge_config({ b = 2 });} . $dump),
        'a=1 b=2 ', "$class: merge_config() merges a plain hash" );

    is( $process->(q{[% USE f = Filter(a = 1); c = f.merge_config;} . $dump),
        'a=1 ', "$class: merge_config() without an argument gives own config" );

    is( $process->(q{[% USE f = Filter(a = 1); VIEW v; END; c = f.merge_config(v);} . $dump),
        'a=1 ', "$class: merge_config() does not expand a view" );

    is( $process->(q{[% USE f = Filter(a = 1); c = f.merge_config(template);} . $dump),
        'a=1 ', "$class: merge_config() does not expand a document" );

    is( $process->(q{[% USE f = Filter(a = 1); c = f.merge_config('b');} . $dump),
        'a=1 ', "$class: merge_config() ignores a plain string" );

    #--------------------------------------------------------------------
    # merge_args()
    #--------------------------------------------------------------------

    is( $process->(q{[% USE f = Filter(1, 2); f.merge_args([3]).join %]}),
        '1 2 3', "$class: merge_args() merges a plain list" );

    is( $process->(q{[% USE f = Filter(1, 2); f.merge_args.join %]}),
        '1 2', "$class: merge_args() without an argument gives own args" );

    is( $process->(q{[% USE f = Filter(1, 2); TRY; THROW food 'cheese'; CATCH; f.merge_args(error).join; END %]}),
        '1 2', "$class: merge_args() does not expand an exception" );

    #--------------------------------------------------------------------
    # Date plugin constructor
    #--------------------------------------------------------------------

    my $context = $tt->context;
    my $view    = $context->view;

    is_deeply( { %{ Template::Plugin::Date->new($context, { format => '%Y' }) } },
        { format => '%Y' }, "$class: Date->new() keeps a plain hash of params" );

    is_deeply( { %{ Template::Plugin::Date->new($context, $view) } },
        { }, "$class: Date->new() does not expand a view" );
}
