#============================================================= -*-perl-*-
#
# t/date_locale.t
#
# Tests that the 'Date' plugin leaves the process locale as it found
# it, whether formatting a date in another locale works or dies.
#
# This is free software; you can redistribute it and/or modify it
# under the same terms as Perl itself.
#
#========================================================================

use strict;
use warnings;

use lib qw( ./lib ../lib );

use Test::More;
use Template;
use Template::Plugin::Date;

use POSIX qw{ setlocale LC_ALL };
use Config;

plan skip_all => 'd_setlocale unset' unless $Config::Config{d_setlocale};

# pick an installed locale that setlocale() reports back under its own name
my ($locale) = grep { (setlocale(LC_ALL, $_) // '') eq $_ }
    qw( C.UTF-8 C.utf8 en_US.UTF-8 en_GB.UTF-8 de_DE.UTF-8 fr_FR.UTF-8 );

plan skip_all => 'no locale other than C available' unless $locale;

setlocale(LC_ALL, 'C');
my $c_locale = setlocale(LC_ALL);

my $tt   = Template->new;
my $text = q{[% USE date; date.format(86400, '%Y', locale, 1) %]};
my $vars = { locale => $locale };
my $out;

# nothing goes wrong
$out = '';
ok( $tt->process(\$text, $vars, \$out), 'date in another locale' ) || diag $tt->error;
is( $out, '1970', 'date is formatted' );
is( setlocale(LC_ALL), $c_locale, 'locale restored after success' );

# a name that already has a codeset is tried as it is: a second codeset
# ('C.UTF-8.UTF-8') is an unsupported name, and some perls crash on one
# (Strawberry Perl 5.42 on Windows); the mock never passes one on
{
    no warnings 'redefine';
    my $setlocale = \&POSIX::setlocale;
    my @tried;
    local *POSIX::setlocale = sub {
        push @tried, $_[1] if @_ > 1;
        return undef if @_ > 1 && $_[1] =~ /\.[^.]*\./;
        return $setlocale->(@_);
    };
    $out = '';
    ok( $tt->process(\$text, $vars, \$out), "date in '$locale'" ) || diag $tt->error;
    is( $out, '1970', "date in '$locale' is formatted" );
    is( $tried[0], $locale, "'$locale' is tried first" );
    is_deeply( [ grep { /\.[^.]*\./ } @tried ], [],
        "no second codeset is appended to '$locale'" )
        || diag "tried: @tried";
}
is( setlocale(LC_ALL), $c_locale, 'locale restored after codeset name' );

# a bare name tries the codeset suffixes first (Perl 5.42 on macOS panics
# on a bare 'en_GB'), except on Windows, where the bare name goes first;
# the mock accepts no name, so every candidate is tried, then the restore
{
    no warnings 'redefine';
    my $setlocale = \&POSIX::setlocale;
    my @tried;
    local *POSIX::setlocale = sub {
        return $setlocale->(@_) if @_ < 2;
        push @tried, $_[1];
        return $_[1] eq $c_locale ? $setlocale->(@_) : undef;
    };
    my @suffixed = map { "xx_XX$_" } @Template::Plugin::Date::LOCALE_SUFFIX;
    for my $case ( [ linux   => [ @suffixed, 'xx_XX' ] ],
                   [ MSWin32 => [ 'xx_XX', @suffixed ] ] ) {
        my ($os, $order) = @$case;
        local $^O = $os;
        @tried = ();
        $out   = '';
        $tt->process(\$text, { locale => 'xx_XX' }, \$out);
        is_deeply( \@tried, [ @$order, $c_locale ],
            "bare name tried in the $os order" ) || diag "tried: @tried";
    }
}
is( setlocale(LC_ALL), $c_locale, 'locale restored after bare name' );

# setlocale() switches the locale and then dies
{
    no warnings 'redefine';
    my $setlocale = \&POSIX::setlocale;
    local *POSIX::setlocale = sub {
        my $result = $setlocale->(@_);
        die "setlocale failed\n" if @_ > 1 && $_[1] ne $c_locale;
        return $result;
    };
    $out = '';
    ok( ! $tt->process(\$text, $vars, \$out), 'setlocale() dies' );
    like( $tt->error->info, qr/setlocale failed/, 'setlocale() error passed on' );
    is( setlocale(LC_ALL), $c_locale, 'locale restored after setlocale() error' );
}

# strftime() dies after the locale has been switched
{
    no warnings 'redefine';
    local *Template::Plugin::Date::_strftime = sub { die "strftime failed\n" };
    $out = '';
    ok( ! $tt->process(\$text, $vars, \$out), 'strftime() dies' );
    like( $tt->error->info, qr/strftime failed/, 'strftime() error passed on' );
    is( setlocale(LC_ALL), $c_locale, 'locale restored after strftime() error' );
}

# lists of per-category settings are refused before setlocale(): some perls
# apply the leading entries of a malformed list and then panic, with part
# of the locale already changed, and some crash outright (Windows, and
# the '/' lists of macOS and the BSDs)
for my $list ("LC_TIME=$locale;;", "LC_NUMERIC=$locale;LC_TIME=$locale",
              "$locale;", ";", join('/', ($locale) x 7), "$locale/", "/") {
    for my $template (
        q{[% USE date; date.format(86400, '%Y', locale, 1) %]},
        q{[% USE date(locale = locale); date.format(86400, '%Y', gmt = 1) %]},
    ) {
        $out = '';
        ok( ! $tt->process(\$template, { locale => $list }, \$out),
            "'$list' is refused" );
        like( $tt->error->info, qr/invalid locale/, "'$list' error says why" );
        is( setlocale(LC_ALL), $c_locale, "locale restored after '$list'" );
    }
}

done_testing();
