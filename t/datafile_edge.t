use strict;
use warnings;
use lib qw( ./lib ./blib/lib ./blib/arch ../lib ../blib/lib ../blib/arch );
use File::Spec;
use Test::More tests => 18;

# MacOS Catalina won't allow Dynaloader to load from relative paths
@INC = map { File::Spec->rel2abs($_) } @INC;

use Template;

my $base = -d 't' ? 't/test/lib' : 'test/lib';

# Test 1: empty file should produce an error without warnings
{
    my @warnings;
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    my $tt = Template->new;
    my $output = '';
    my $ok = $tt->process(
        \"[% USE d = datafile('$base/udata_empty') %]loaded",
        {},
        \$output
    );
    ok(!$ok, 'empty datafile returns error');
    like($tt->error(), qr/field names/i, 'error mentions field names');
    is(scalar @warnings, 0, 'no warnings from empty datafile')
        or diag("warnings: @warnings");
}

# Test 2: comment-only file should produce an error without warnings
{
    my @warnings;
    local $SIG{__WARN__} = sub { push @warnings, @_ };
    my $tt = Template->new;
    my $output = '';
    my $ok = $tt->process(
        \"[% USE d = datafile('$base/udata_comments') %]loaded",
        {},
        \$output
    );
    ok(!$ok, 'comment-only datafile returns error');
    like($tt->error(), qr/field names/i, 'error mentions field names');
    is(scalar @warnings, 0, 'no warnings from comment-only datafile')
        or diag("warnings: @warnings");
}

# Test 3: encoding may only select an encoding.  Its value is used to
# build the open() mode, where a PerlIO layer smuggled in after it would
# take effect: with ":scalar" the filename is the name of a Perl variable.
{
    our $IN_MEMORY = "name\nsecret one\nsecret two\n";

    my $read = sub {
        my ($file, $encoding) = @_;
        my $tt = Template->new;
        my $output = '';
        $tt->process(
            \'[% USE d = datafile(file, encoding = enc); FOREACH r IN d; r.name; ";"; END %]',
            { file => $file, enc => $encoding },
            \$output
        ) || return $tt->error->as_string;
        return $output;
    };

    my @warnings;
    local $SIG{__WARN__} = sub { push @warnings, @_ };

    # the second value is one that Encode takes for plain UTF-8; that is
    # all right provided the filename is then opened as a file
    for my $encoding ('UTF-8):scalar(x', 'UTF-8):scalar(UTF-8') {
        my $result = $read->('main::IN_MEMORY', $encoding);
        unlike($result, qr/secret/, "encoding '$encoding' reads no Perl variable");
        like($result, qr/datafile plugin failed/, "encoding '$encoding' gives an error");
    }

    like($read->("$base/udata1", 'UTF-8):via(Template::Base'),
         qr/datafile plugin failed: unknown encoding/, 'encoding with a layer appended is unknown');
    like($read->("$base/udata1", 'no-such-encoding'),
         qr/datafile plugin failed: unknown encoding: no-such-encoding/, 'unknown encoding name gives an error');
    is(scalar @warnings, 0, 'no warnings from rejected encodings')
        or diag("warnings: @warnings");

    for my $encoding ('UTF-8', 'utf8', 'iso-8859-1', 'windows 1252') {
        is($read->("$base/udata1", $encoding), 'Wendy Yardley;Marty Proton;Nell Browser;',
           "encoding '$encoding' reads the file");
    }

    # the layer must still decode the data, not merely be accepted
    require File::Temp;
    my ($fh, $file) = File::Temp::tempfile(UNLINK => 1);
    binmode $fh;
    print $fh "name\ncaf\xC3\xA9\n";
    close $fh;
    is($read->($file, 'UTF-8'), "caf\x{E9};", 'UTF-8 file comes out decoded');
}
