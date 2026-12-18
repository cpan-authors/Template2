#============================================================= -*-perl-*-
#
# t/ttree_link.t
#
# Test that the ttree 'link' option does not recreate a symbolic link
# from the source tree in the destination tree, where the same relative
# target can refer to a file outside it that a later run writes to, and
# that it does not write through such a link left by an earlier version.
#
# This is free software; you can redistribute it and/or modify it
# under the same terms as Perl itself.
#
#========================================================================

use strict;
use warnings;
use lib qw( ./lib ../lib );

use File::Path qw( mkpath );
use File::Temp qw( tempdir );
use Test::More;

BEGIN {
    plan skip_all => 'AppConfig is required for ttree'
        unless eval { require AppConfig; 1 };
    # symlink() can fail without dying, as it does on Windows without the
    # right to create symbolic links, so the probe must create a real one
    my $probe = tempdir( CLEANUP => 1 );
    plan skip_all => 'symbolic links are not supported'
        unless eval { symlink('target', "$probe/link") };
}

use Template::App::ttree;

# silence ttree's progress messages and warnings while the tests run
{
    package My::ttree;
    use base 'Template::App::ttree';
    sub emit_log  { }
    sub emit_warn { }
}

my $site = tempdir( CLEANUP => 1 );
my ($src, $dest) = ("$site/src", "$site/dest");

mkpath([ "$src/a/b", $dest ]);
write_file("$src/movie.flv",   "movie\n");
write_file("$src/outside.txt", "source tree content\n");

# 'dir' is a/b in the source tree, which makes 'dir/../../outside.txt'
# the file src/outside.txt.  ttree creates 'dir' as a plain directory in
# the destination tree, so the same link text there names
# $site/outside.txt, a file that is not under $dest.
symlink('a/b', "$src/dir")
    || die "symlink: $!";
symlink('dir/../../outside.txt', "$src/intro.flv")
    || die "symlink: $!";

# A destination tree built by an earlier version can already hold a link
# at the place where a file is to be linked.  Set up two of them: one for
# a source file that is still a symbolic link, one for a regular file.
write_file("$src/trailer.flv", "trailer\n");
symlink('outside.txt', "$src/teaser.flv")
    || die "symlink: $!";
symlink('../teaser.txt', "$dest/teaser.flv")
    || die "symlink: $!";
symlink('../trailer.txt', "$dest/trailer.flv")
    || die "symlink: $!";

# link() dies where it is not implemented (e.g. Haiku)
my $can_link = eval { link("$src/movie.flv", "$site/probe") };

plan tests => 13;

local $ENV{ TTREERC } = "$site/no-such-ttreerc";

# the first run used to create the link, the second to copy through it
foreach my $run (1, 2) {
    local @ARGV = ('-r', '-s', $src, '-d', $dest, '--link', '\.flv$');
    My::ttree->new->run();

    ok( ! -l "$dest/intro.flv",
        "run $run: symbolic link is not recreated in destination" );
    SKIP: {
        # Windows resolves the '..' of a link target as text, before it
        # follows 'dir', so 'dir/../../outside.txt' names no file there
        skip "Windows does not follow 'dir' before '..' in a link target", 1
            if $^O eq 'MSWin32';
        is( read_file("$dest/intro.flv"), "source tree content\n",
            "run $run: file it refers to is copied instead" );
    }
    ok( ! -e "$site/outside.txt",
        "run $run: nothing is written outside destination" );
}

ok( ! -l "$dest/teaser.flv", 'teaser: symbolic link in destination is removed' );
is( read_file("$dest/teaser.flv"), "source tree content\n",
    'file that the source link refers to is copied in its place' );
ok( ! -l "$dest/trailer.flv", 'trailer: symbolic link in destination is removed' );
is( read_file("$dest/trailer.flv"), "trailer\n",
    'regular source file is linked in its place' );
ok( ! -e "$site/teaser.txt" && ! -e "$site/trailer.txt",
    'nothing is written through a symbolic link in destination' );

SKIP: {
    skip 'hard links are not supported', 2
        unless $can_link;
    is( (stat "$dest/movie.flv")[1], (stat "$src/movie.flv")[1],
        'regular file is still hard linked' );
    is( (stat "$dest/trailer.flv")[1], (stat "$src/trailer.flv")[1],
        'regular file is hard linked in place of symbolic link' );
}

sub write_file {
    my ($file, $text) = @_;
    open(my $fh, '>', $file) || die "$file: $!\n";
    print $fh $text;
    close($fh);
}

sub read_file {
    my $file = shift;
    open(my $fh, '<', $file) || return "[$file: $!]";
    local $/;
    return <$fh>;
}
