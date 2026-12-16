#============================================================= -*-perl-*-
#
# t/name_read_once.t
#
# A file or plugin name given as an object with overloaded stringification
# is read once: the name that is checked (redirect, INSERT, USE) is the
# name that is used, even when the object's text changes afterwards.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ./blib/lib ../blib/lib ./blib/arch ../blib/arch );
use File::Spec;
use File::Temp qw( tempdir );
use Template;
use Template::Provider;
use Template::Filters;
use Template::Plugins;
use Template::Constants qw( :status );
use Test::More;

# String refuses the eval filter in its options; reread runs the text the same way
my $FILTERS = { reread => [ \&Template::Filters::eval_filter_factory, 1 ] };

# reads as $first for the first $limit reads, then as $later
package ShiftyName;
use overload
    '""'     => sub { $_[0]->{ reads }++ < $_[0]->{ limit } ? $_[0]->{ first } : $_[0]->{ later } },
    fallback => 1;
sub new {
    my ($class, $limit, $first, $later) = @_;
    bless { reads => 0, limit => $limit, first => $first, later => $later }, $class;
}

package main;

sub write_file {
    my ($path, $text) = @_;
    open my $fh, '>', $path or die "$path: $!";
    print $fh $text;
    close $fh;
}

#------------------------------------------------------------------------
# FILTER redirect
#------------------------------------------------------------------------

subtest 'redirect: name object changed after the check' => sub {
    my $dir = tempdir(CLEANUP => 1);
    my $out = "$dir/out";
    mkdir $out or die "$out: $!";
    my $tt = Template->new({ OUTPUT_PATH => $out }) || die Template->error;

    my %tests = (
        String => "[% USE name = String('inside');"
                . " FILTER redirect(name);"
                . " CALL name.append('/../../escaped'); 'text'; END %]",
        List   => "[% USE name = List(['inside'], joint='');"
                . " FILTER file(name);"
                . " CALL name.push('/../../escaped'); 'text'; END %]",
        alias  => "[% USE name = String('inside');"
                . " FILTER out = redirect(name); 'text'; END;"
                . " CALL name.append('/../../escaped');"
                . " FILTER out; 'text'; END %]",
    );
    foreach my $test (sort keys %tests) {
        my $output = '';
        ok($tt->process(\$tests{$test}, {}, \$output), "$test: processed")
            || diag $tt->error;
        ok(! -e "$dir/escaped", "$test: nothing written outside OUTPUT_PATH");
        ok(-f "$out/inside", "$test: written to the name that was checked");
        unlink "$dir/escaped", "$out/inside";
    }
};

subtest 'redirect: CATCH error variable changed after the check' => sub {
    my $dir = tempdir(CLEANUP => 1);
    mkdir "$dir/out" or die "$dir/out: $!";
    my $template = "[% TRY; THROW page 'x'; CATCH %]"
                 . "[% FILTER redirect(error) %]"
                 . "[% CALL error.splice(1, 1, '/../../conf') %]"
                 . "bad[% END; END %]";

    foreach my $stash (qw( Template::Stash::XS Template::Stash )) {
        SKIP: {
            skip "$stash not available", 2 unless eval "require $stash; 1";
            write_file("$dir/conf", "good\n");
            my $tt = Template->new({
                OUTPUT_PATH  => "$dir/out",
                LOAD_PLUGINS => [],
                STASH        => $stash->new(),
            }) || die Template->error;
            my $output = '';
            ok($tt->process(\$template, {}, \$output), "$stash: processed")
                || diag $tt->error;
            open my $fh, '<', "$dir/conf" or die "$dir/conf: $!";
            is(scalar <$fh>, "good\n", "$stash: nothing written outside OUTPUT_PATH");
        }
    }
};

subtest 'redirect: traversal with either separator is refused' => sub {
    my $dir = tempdir(CLEANUP => 1);
    my $tt = Template->new({ OUTPUT_PATH => $dir }) || die Template->error;
    foreach my $name ('../x', '..\\x', 'a/../x', 'a\\..\\x', '..', 'a/..') {
        my $output = '';
        ok(! $tt->process(\ "[% FILTER redirect('$name') %]text[% END %]", {}, \$output),
           "'$name' refused");
        like($tt->error, qr/relative filenames are not supported/, "'$name' error message");
    }
    foreach my $name ('..x', 'x..', 'a/..b/c') {
        my $output = '';
        ok($tt->process(\ "[% FILTER redirect('$name') %]text[% END %]", {}, \$output),
           "'$name' accepted") || diag $tt->error;
    }
};

#------------------------------------------------------------------------
# INSERT: Template::Provider::load()
#------------------------------------------------------------------------

subtest 'Provider load: name object read once' => sub {
    my $tmpdir = tempdir(CLEANUP => 1);
    my $incdir = File::Spec->catdir($tmpdir, 'include');
    mkdir $incdir or die "$incdir: $!";
    write_file(File::Spec->catfile($incdir, 'inside'), 'INSIDE');
    write_file(File::Spec->catfile($tmpdir, 'outside'), 'OUTSIDE');

    my $p = Template::Provider->new({ INCLUDE_PATH => [$incdir] });
    foreach my $limit (0 .. 6) {
        my ($data, $error) = $p->load(ShiftyName->new($limit, 'inside', '../outside'));
        if ($limit) {
            is($data, 'INSIDE', "limit $limit: file inside INCLUDE_PATH loaded");
        }
        else {
            like($data, qr/relative paths are not allowed/, "limit $limit: relative name refused");
        }
    }

    my $tt = Template->new({ INCLUDE_PATH => [$incdir], FILTERS => $FILTERS }) || die Template->error;
    my $template = <<'EOT';
[% open = '[' _ '%'; close = '%' _ ']'; reads = 0;
   USE name = String("$open reads = reads + 1; reads > limit ? '../outside' : 'inside' $close",
                     filter => 'reread');
   TRY; INSERT $name; CATCH; error.info; END %]
EOT
    foreach my $limit (0 .. 6) {
        my $output = '';
        ok($tt->process(\$template, { limit => $limit }, \$output), "INSERT limit $limit: processed")
            || diag $tt->error;
        unlike($output, qr/OUTSIDE/, "INSERT limit $limit: file outside INCLUDE_PATH not read");
    }
};

#------------------------------------------------------------------------
# USE: Template::Plugins::fetch()
#------------------------------------------------------------------------

subtest 'Plugins fetch: name object read once' => sub {
    my $context = Template->new->context;
    foreach my $limit (1 .. 5) {
        my $p = Template::Plugins->new({ PLUGINS => { table => 'No::Such::Masked' } });
        my ($result, $status) = $p->fetch(ShiftyName->new($limit, 'nosuchplugin', 'Table'),
                                          [ [1, 2, 3], { rows => 1 } ], $context);
        is($status, STATUS_DECLINED, "limit $limit: looked up as 'nosuchplugin' only");
        ok(! $p->{ FACTORY }{ nosuchplugin }, "limit $limit: no factory cached under the wrong name");
    }

    my $p = Template::Plugins->new({});
    my $plugin = $p->fetch(ShiftyName->new(0, '', 'Table'), [ [1, 2, 3], { rows => 1 } ], $context);
    isa_ok($plugin, 'Template::Plugin::Table', 'object with constant text');
};

done_testing();
