#============================================================= -*-perl-*-
#
# t/compile7.t
#
# Test that a compiled template is saved to, and loaded from, a file
# below COMPILE_DIR and nowhere else, whatever '..' elements the template
# name or the INCLUDE_PATH may contain.  In particular the compiled file
# must never turn out to be the template source: the source would then
# be run as Perl by require(), or be replaced by the compiled template.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib ./blib/lib ../blib/lib ./blib/arch ../blib/arch );
use Cwd qw( getcwd );
use File::Find;
use File::Spec;
use File::Temp qw( tempdir );
use Template;
use Test::More;

# we chdir below, and Template loads some of its modules only when they
# are first needed: make sure they can still be found by then
@INC = map { File::Spec->rel2abs($_) } @INC;

our $EXECUTED = 0;

my $cwd  = getcwd();
my $root = tempdir( CLEANUP => 1 );
mkdir "$root/$_" or die "$root/$_: $!"
    for qw( www uploads templates );

my $perl   = '$main::EXECUTED++; 1;';       # a template that is also Perl
my $plain  = "Hello [% 'World' %]\n";       # a template that is not
my %source = (
    "$root/uploads/perl.txt"    => $perl,
    "$root/uploads/plain.txt"   => $plain,
    "$root/templates/perl.txt"  => $perl,
    "$root/templates/plain.txt" => $plain,
);
write_file($_, $source{$_}) for keys %source;

chdir "$root/www" or die "chdir: $!";

my @tests = (
    # INCLUDE_PATH      template name            expected output
    [ '.',              '../uploads/perl.txt',   $perl           ],
    [ '.',              '../uploads/plain.txt',  "Hello World\n" ],
    [ '../templates',   'perl.txt',              $perl           ],
    [ '../templates',   'plain.txt',             "Hello World\n" ],
);

# '..' inside an absolute name: enough of them to get from COMPILE_DIR
# up to the root directory, from where the name leads to the source
push @tests, [ "$root/templates", $root . '/..' x 30 . "$root/uploads/perl.txt", $perl ]
    unless $^O eq 'MSWin32';

foreach my $test (@tests) {
    my ($incpath, $name, $expect) = @$test;

    # a new object for each pass, so that the second one has nothing in
    # memory and must read back what the first one compiled and saved
    foreach my $pass (1, 2) {
        my $tt = Template->new({
            INCLUDE_PATH => [ $incpath ],
            COMPILE_DIR  => "$root/cache",
            RELATIVE     => 1,
            ABSOLUTE     => 1,
        });
        my $output = '';
        $tt->process($name, {}, \$output) || diag $tt->error;
        is( $output, $expect, "$name in $incpath processed (pass $pass)" );
    }
}

is( $EXECUTED, 0, 'no template source was run as Perl' );

foreach my $file (sort keys %source) {
    is( read_file($file), $source{$file}, "$file still has its own content" );
}

# the compiled templates are the only new files, and COMPILE_DIR is the
# only place where there are any.  File::Find gives paths with '/' on
# Windows, where tempdir() gives them with '\': compare them with '/'
my %is_source = map { slashes($_) => 1 } keys %source;
my $cache     = slashes("$root/cache/");
my @created;
find( { no_chdir => 1, wanted => sub {
    my $file = slashes($_);
    push @created, $file
        if -f $_ && !$is_source{$file} && index($file, $cache) != 0;
} }, $root );
is( "@created", '', 'no file created outside COMPILE_DIR' );

my @compiled;
find( { no_chdir => 1, wanted => sub { push @compiled, $_ if -f $_ } }, "$root/cache" );
is( scalar @compiled, scalar @tests, 'one compiled file in COMPILE_DIR for each template' );

# a directory may really be called what '..' is escaped to: the two must
# not end up with the same compiled file
my $provider = Template::Provider->new({ COMPILE_DIR => "$root/cache" });

isnt( $provider->_compiled_filename('../foo'),
      $provider->_compiled_filename('%2E%2E/foo'),
      '.. and a literal %2E%2E have different compiled files' );

like( $provider->_compiled_filename('a..b/..c/d../...'),
      qr{[\\/]a\.\.b[\\/]\.\.c[\\/]d\.\.[\\/]\.\.\.$},
      'dots that do not make up a .. element are kept as they are' );

# with COMPILE_EXT alone the compiled file belongs beside the source
$provider = Template::Provider->new({ COMPILE_EXT => '.ttc' });

is( $provider->_compiled_filename('../100%/foo'), '../100%/foo.ttc',
    'path is left as it is without a COMPILE_DIR' );

chdir $cwd;
done_testing();

sub write_file {
    my ($path, $text) = @_;
    open my $fh, '>:raw', $path or die "$path: $!";
    print $fh $text;
    close $fh;
}

sub slashes {
    (my $path = shift) =~ tr{\\}{/};
    return $path;
}

sub read_file {
    my $path = shift;
    local $/;
    open my $fh, '<:raw', $path or die "$path: $!";
    return <$fh>;
}
