#============================================================= -*-perl-*-
#
# t/block_context.t
#
# Every template and BLOCK is compiled to a subroutine whose one argument
# is the context.  Templates can reach these subroutines themselves, for
# instance through template.blocks.name, and pass whatever object they
# like: a view answers stash(), localise() and delocalise() from its own
# data items.  Since FOREACH assigns the loop variable straight into the
# hash those methods return, the compiled code has to turn down anything
# that is not a Template::Context.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ./blib/lib ../blib/lib ./blib/arch ../blib/arch );
use Test::More;
use Template;
use Template::Stash;

package My::Context;
use base 'Template::Context';
BEGIN { $INC{'My/Context.pm'} = __FILE__ }

package My::Record;
sub new { bless { _secret => 'original', EVAL_PERL => 0 }, shift }

package main;

my @stashes = ('Template::Stash');
push @stashes, 'Template::Stash::XS' if eval { require Template::Stash::XS; 1 };

plan tests => 10 * @stashes;

# Two views standing in for a context and a stash.  If a store_* block
# ran with fake_context as its context, the second item of 'values'
# would end up in a member of the object delocalise() hands back.
my $fake = <<'EOT';
[% BLOCK store_secret; FOREACH _secret   IN values; FOREACH [ 1 ]; END; END; END;
   BLOCK store_flag;   FOREACH EVAL_PERL IN values; FOREACH [ 1 ]; END; END; END;
   values = [ 0, 'changed' ];
   USE fake_stash   = View(get=values, set=1, silent=1);
   USE fake_context = View(stash=fake_stash, localise=fake_stash, delocalise=record,
                           visit=1, leave=1, catch=1, silent=1);
-%]
EOT

foreach my $stash (@stashes) {
    local $Template::Config::STASH = $stash;
    my $tt = Template->new({
        BLOCKS => { stored => '[% FOREACH _secret IN values; FOREACH [ 1 ]; END; END %]' },
    }) || die Template->error;
    my ($record, $out);

    # the template calls a BLOCK sub itself
    foreach my $block ('store_secret', 'store_flag') {
        ($record, $out) = (My::Record->new, '');
        ok($tt->process(\ "$fake\[% TRY; CALL template.blocks.$block(fake_context); CATCH; error.info; END %]",
                        { record => $record }, \$out), "$stash: $block processed") || diag $tt->error;
        like($out, qr/^template sub called without context$/, "$stash: $block rejects a view passed as context");
        is_deeply($record, My::Record->new, "$stash: $block does not modify the object");
    }

    # a whole document's sub, reached via Template::Document::process()
    ($record, $out) = (My::Record->new, '');
    ok($tt->process(\ "$fake\[% USE lookup = View; document = lookup.template('stored');
                        TRY; CALL document.process(fake_context); CATCH; error.type; END %]",
                    { record => $record }, \$out), "$stash: document processed") || diag $tt->error;
    is_deeply($record, My::Record->new, "$stash: document given a view as context does not modify the object");

    # the ordinary ways of running a block are unaffected
    $out = '';
    $tt->process(\ <<'EOT', {}, \$out) || diag $tt->error;
[% BLOCK row; FOREACH n IN [ 1, 2 ]; n; END; END -%]
[% VIEW v %][% BLOCK cell %]<[% n %]>[% END %][% END -%]
[% INCLUDE row %] [% PROCESS row %] [% v.cell(n=3) %] [% v.include('cell', n=4) %]
EOT
    is($out, "12 12 <3> <4>\n", "$stash: INCLUDE, PROCESS and view blocks");

    # a class derived from Template::Context is accepted as well
    {
        local $Template::Config::CONTEXT = 'My::Context';
        my $tt2 = Template->new() || die Template->error;
        $out = '';
        $tt2->process(\ "[% BLOCK b; FOREACH n IN [ 1, 2 ]; n; END; END; INCLUDE b %]", {}, \$out)
            || diag $tt2->error;
        is($out, '12', "$stash: context subclass");
    }
}
