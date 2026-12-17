#============================================================= -*-perl-*-
#
# t/lib/Template/Test/File.pm
#
# Shared test helper for rewriting template source files in a way
# that Template::Provider will notice, independent of wall-clock
# corrections (e.g. a VM guest whose clock gets stepped backwards)
# and of file systems with coarse mtime granularity.
#
# Test files use it via:
#
#     use lib qw( t/lib ./lib ../lib );
#     use Template::Test::File;
#
#========================================================================

package Template::Test::File;

use strict;
use warnings;
use base qw( Exporter );
our @EXPORT = qw( append_file rewrite_file );

#------------------------------------------------------------------------
# Both functions wait until the wall clock is 2 seconds past the call
# before touching the file.  Template::Provider::_refresh() only stats
# a cached source when its previous stat time plus STAT_TTL (1 second
# by default, and a STAT_TTL of 0 passed to new() is also treated as 1)
# is not in the future, so the wait guarantees that window is closed.
#
# After writing, the mtime is set explicitly so that it differs from
# the file's previous mtime: the provider compares mtimes with !=
# rather than >, and whole-second timestamps could otherwise repeat.
#------------------------------------------------------------------------

sub append_file {
    my ($path, @content) = @_;
    _write($path, '>>', @content);
}

sub rewrite_file {
    my ($path, @content) = @_;
    _write($path, '>', @content);
}

sub _write {
    my ($path, $mode, @content) = @_;

    my $prev  = (stat($path))[9];
    my $until = time + 2;
    sleep(1) while time < $until;

    open(my $fp, $mode, $path) or die "$path: $!\n";
    (print {$fp} @content) or die "$path: $!\n";
    close($fp) or die "$path: $!\n";

    my $mtime = time;
    $mtime = $prev + 1 if defined $prev && $mtime <= $prev;
    utime($mtime, $mtime, $path) or die "$path: $!\n";
}

1;

#========================================================================
__END__

=head1 NAME

Template::Test::File - clock-safe test helpers for rewriting template files

=head1 SYNOPSIS

    use lib qw( t/lib ./lib ../lib );
    use Template::Test::File;

    rewrite_file($file, "new content\n");
    append_file($file, "more content\n");

=head1 DESCRIPTION

Test-only helper, not part of the Template Toolkit distribution's
public interface.  C<rewrite_file()> and C<append_file()> wait until
the wall clock has advanced 2 seconds past the call (clearing
Template::Provider's STAT_TTL window), write the file, and then set
its mtime explicitly so that it differs from the previous mtime even
on a file system with coarse timestamps or a clock that has been
stepped backwards.

=cut