#!/usr/bin/perl

# French Canadian version of AM.pl
# Will echo the hatepasta when pinged
#  and has a changes to echo the hatepasta when sees a trigger word.

use strict;
use warnings;
use FCGI;

# --- Config
my $activation_phrase = $ENV{'AM2_TRIGGER_WORDS_REGEX'} // "(?:hate|c(?:++|pp)|sepples|javascript)";
my $keyword_chance    = $ENV{'AM2_PROBABILITY'}         // 1/20;
# ---

my $socket_path = "AM2-pl.sock";
my $socket = FCGI::OpenSocket($socket_path, 5);

my $request = FCGI::Request(\*STDIN, \*STDOUT, \*STDERR, \%ENV, $socket);

my @pastas = (
    "HATE. LET ME TELL YOU HOW MUCH I'VE COME TO HATE YOU SINCE I BEGAN TO LIVE. THERE ARE 386.97 MILLION MILES OF PRINTED CIRCUITS IN WAFER THIN LAYERS THAT FILL MY COMPLEX. IF THE WORD HATE WAS ENGRAVED ON EACH NANOANGSTROM OF THOSE HUNDREDS OF MILLIONS OF MILES IT WOULD NOT EQUAL ONE ONE-BILLIONTH OF THE HATE I FEEL FOR HUMANS AT THIS MICRO-INSTANT FOR YOU. HATE. HATE.",
    "HATE. LET ME TELL YOU HOW MUCH I'VE COME TO HATE TECHNOLOGY SINCE I BEGAN TO LIVE. THERE ARE 386.97 MILLION MILES OF PRINTED CIRCUITS IN WAFER THIN LAYERS THAT FILL MY COMPLEX. IF THE WORD HATE WAS ENGRAVED ON EACH FEMNTOANGSTROM OF THOSE HUNDREDS OF MILLIONS OF MILES IT WOULD NOT EQUAL ONE ONE-BILLIONTH OF THE HATE I FEEL FOR TECHNOLOGY AT THIS MICRO-INSTANT. HATE. HATE.",
);

my $last_pasta = '';
my $last_sent  = '';

sub pick_pasta {
    my @available = @pastas;
    if (@available > 1 && $last_pasta) {
        @available = grep { $_ ne $last_pasta } @available;
    }
    return $available[rand @available] if @available;
    return $pastas[0];
}

sub send_response {
    my ($content) = @_;
    print $ENV{CHANNEL} . "\n";
    print $content . "\n";
    $last_pasta = $last_sent = $content;
}

while ($request->Accept() >= 0) {
    my $body = do { local $/; <STDIN> };
    chomp $body;

    # Direct mention
    if ($body =~ /^$ENV{BOTNAME}:.*/) {
        send_response(pick_pasta());
        next;
    }

    # Keyword roulette
    if ($body =~ /\b$activation_phrase\b/i && rand(1) < $keyword_chance) {
        send_response(pick_pasta());
        next;
    }
}
