#!/usr/bin/perl

# NOTE: This bot depends on Figlet being installed on the system!

use strict;
use warnings;
use FCGI;

# --- Config
my $len_max = $ENV{'ASCII_LEN_MAX'} // 15;
# ---

my $socket_path = "ascii-pl.sock";
my $socket = FCGI::OpenSocket($socket_path, 5);  # backlog 5

my $request = FCGI::Request(\*STDIN, \*STDOUT, \*STDERR, \%ENV, $socket);

while ($request->Accept() >= 0) {
    my $body = do { local $/; <STDIN> };

    if ($body =~ /^.ascii\s*(.*)/) {
        my $text = $1;

        chomp $text;
        if ($text eq '') {
            $text = "[ASCII] Usage: .ascii <text>";
            goto end;
        }

        if (length $text > $len_max) {
            $text = "[ASCII] Input too long (max $len_max chars)";
            goto end;
        }

        open my $fh, '-|', 'figlet', '-f', 'Small', '-d', 'arsenal/', $text
            or die "figlet: $!";
        $text = do { local $/; <$fh> };
        close $fh;

      end:
        print $ENV{CHANNEL} . "\n";
        print $text;
    }
}
