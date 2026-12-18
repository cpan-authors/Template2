#============================================================= -*-perl-*-
#
# t/compile_error.t
#
# Test that _load_compiled produces a useful error message when a
# compiled template file fails to load (e.g. syntax error, corrupt
# file).  Prior to the fix, the error message interpolated the
# undefined $compiled variable instead of the file path.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib );
use Test::More;
use File::Temp qw( tempdir );
use File::Spec;
use Errno ();
use Template::Provider;

my $dir = tempdir( CLEANUP => 1 );

# Create a broken compiled template file
my $bad_ttc = File::Spec->catfile($dir, 'broken.ttc');
open my $fh, '>', $bad_ttc or die "Cannot write $bad_ttc: $!";
print $fh "this is not valid Perl;\n";
close $fh;

my $provider = Template::Provider->new({
    INCLUDE_PATH => $dir,
    COMPILE_EXT  => '.ttc',
});

# Call _load_compiled directly on the broken file
my $result = $provider->_load_compiled($bad_ttc);

# _load_compiled returns undef on error and sets $provider->error()
is($result, undef, '_load_compiled returns undef for broken compiled template');

my $error = $provider->error();
ok(defined $error, 'error message is set');

# The error message must contain the file path, not the word "undef"
# or an empty interpolation.  Before the fix, $compiled was undef
# and the message was "compiled template : <perl error>".
like($error, qr/\Q$bad_ttc\E/,
     'error message contains the file path, not undef');

# A compiled template whose last expression is false leaves $@ empty:
# it must still be reported as a failure, with a reason.
my $false_ttc = File::Spec->catfile($dir, 'false.ttc');
open $fh, '>', $false_ttc or die "Cannot write $false_ttc: $!";
print $fh "0;\n";
close $fh;

$provider->error('stale error');
is($provider->_load_compiled($false_ttc), undef,
   '_load_compiled returns undef when the compiled file returns false');
like($provider->error(), qr/\Q$false_ttc\E: did not return a true value/,
     'error explains that the compiled file returned false');

# A compiled template that cannot be read also leaves $@ empty: the
# error must give the reason from $!, not an empty or stale message.
SKIP: {
    skip 'file permissions are not enforced for root', 2 if $> == 0;
    skip 'chmod is not reliable on Windows', 2 if $^O eq 'MSWin32';

    my $unreadable_ttc = File::Spec->catfile($dir, 'unreadable.ttc');
    open $fh, '>', $unreadable_ttc or die "Cannot write $unreadable_ttc: $!";
    print $fh "1;\n";
    close $fh;
    chmod 0, $unreadable_ttc or die "Cannot chmod $unreadable_ttc: $!";

    my $eacces = do { local $! = Errno::EACCES(); "$!" };

    $provider->error('stale error');
    is($provider->_load_compiled($unreadable_ttc), undef,
       '_load_compiled returns undef for an unreadable compiled template');
    like($provider->error(), qr/\Q$unreadable_ttc\E: \Q$eacces\E/,
         'error includes the reason the compiled file could not be read');

    chmod 0644, $unreadable_ttc;
}

# Loading compiled templates must not touch %INC (GH #177), and a
# compiled template loaded twice must still give a Template::Document.
{
    my $src_dir  = tempdir( CLEANUP => 1 );
    my $comp_dir = tempdir( CLEANUP => 1 );
    my $src = File::Spec->catfile($src_dir, 'hello.tt');
    open my $out, '>', $src or die "Cannot write $src: $!";
    print $out "Hello [% name %]\n";
    close $out;

    my %inc_before = %INC;

    for my $pass (1, 2) {
        # a fresh provider each time, so the compiled file is
        # loaded from disk rather than taken from the memory cache
        my $p = Template::Provider->new({
            INCLUDE_PATH => $src_dir,
            COMPILE_DIR  => $comp_dir,
            COMPILE_EXT  => '.ttc',
        });
        my ($doc, $err) = $p->fetch('hello.tt');
        ok(!$err, "pass $pass: fetch succeeded")
            or diag($doc);
        isa_ok($doc, 'Template::Document', "pass $pass: fetched template");
    }

    my @new_ttc = grep { /\.ttc\z/ && !exists $inc_before{$_} } keys %INC;
    is_deeply(\@new_ttc, [], 'no compiled template was added to %INC');
}

done_testing();
