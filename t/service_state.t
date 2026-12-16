#============================================================= -*-perl-*-
#
# t/service_state.t
#
# A process() call must end on the stash it started with, whatever the
# template did, so that no variable of one request reaches the next one
# served by the same Template object.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ./blib/lib ../blib/lib ./blib/arch ../blib/arch );
use Test::More;
use File::Spec;
use Template;
use Template::Config;

# MacOS Catalina won't allow Dynaloader to load from relative paths
@INC = map { File::Spec->rel2abs($_) } @INC;

my @stashes = ('Template::Stash');
push @stashes, 'Template::Stash::XS'
    if eval { require Template::Stash::XS; 1 };

my $next = 'user=[% user %]';

foreach my $class (@stashes) {
    local $Template::Config::STASH = $class;

    my %leaky = (
        'LAST in a top-level macro' =>
            '[% MACRO row(o) BLOCK; LAST IF o == 2; o; END;'
          . ' FOREACH o IN [1, 2, 3]; row(o); END %]',
    );

    foreach my $name (sort keys %leaky) {
        my $tt  = Template->new || die Template->error;
        my $out = '';
        $tt->process(\$leaky{ $name }, { user => 'alice' }, \$out);
        $out = '';
        ok( $tt->process(\$next, { }, \$out), "$class, $name: next request" )
            || diag $tt->error;
        is( $out, 'user=', "$class, $name: no variable left over" );
    }

    # a bare LAST in a top-level macro ends the macro only
    my $tt  = Template->new || die Template->error;
    my $out = '';
    ok( $tt->process(\$leaky{ 'LAST in a top-level macro' }, { }, \$out),
        "$class: LAST in a macro processed" ) || diag $tt->error;
    is( $out, '13', "$class: LAST ends the macro body" );

    # a parse error inside a loop leaves no open loop for the next parse
    $tt  = Template->new || die Template->error;
    $out = '';
    ok( ! $tt->process(\'[% FOREACH o IN [1] %][% INCLUDE %]', { }, \$out),
        "$class: parse error" );
    ok( $tt->process(\$leaky{ 'LAST in a top-level macro' }, { user => 'bob' }, \$out),
        "$class: macro after a parse error" ) || diag $tt->error;
    $out = '';
    ok( $tt->process(\$next, { }, \$out), "$class: request after it" )
        || diag $tt->error;
    is( $out, 'user=', "$class: no variable left over after a parse error" );
}

{
    package Local::FailingCleanup;
    use base 'Template::Context';
    sub delocalise { die "request cleanup failed\n" }
}

my $context = Local::FailingCleanup->new({ STASH => Template::Stash->new })
    || die Local::FailingCleanup->error;
my $original = $context->stash;
my $engine = Template->new({ CONTEXT => $context });
my $output = '';
ok( ! $engine->process(\$next, { user => 'alice' }, \$output),
    'cleanup failure prevents success' );
like( $engine->error, qr/request cleanup failed/, 'cleanup error reported' );
is( $context->stash, $original, 'original stash restored after cleanup failure' );
is( $output, '', 'failed request produces no output' );

my $broken = '[% THROW example "render failed" %]';
ok( ! $engine->process(\$broken, { }, \$output), 'render and cleanup fail' );
like( $engine->error, qr/render failed/, 'render error takes priority' );

done_testing();
