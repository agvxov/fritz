#!/usr/bin/perl

use strict;
use warnings;
use feature 'signatures';

use FCGI;
use IO::Socket::INET;
use JSON::PP;

# --- Notes ---
# RCON is the debug protocol used by Minecraft.
# Assuming it is enabled in the server config and you get the password right,
#  you can send commands to it over a port.
# Minecraft does not directly expose chat messages,
#  but it does log everything that shows up in the public chat.
# RCON: IRC -> MC
# LOGS: MC  -> IRC
#
# This module should work as is, from 1.7.2 onwards.
# Tested with 1.21.1.
# The most likely thing to break is the $CHAT_RE.

# --- Configuration ---

my $SERVER_DIR    = $ENV{MC_SERVER_DIR}    // ".";
my $LOG_PATH      = $ENV{MC_LOG_PATH}      // "$SERVER_DIR/logs/latest.log";
my $RCON_HOST     = $ENV{MC_RCON_HOST}     // "127.0.0.1";
my $RCON_PORT     = $ENV{MC_RCON_PORT}     // 25575;
my $RCON_PASSWORD = $ENV{MC_RCON_PASSWORD} // "YOUR-PASSWORD";
my $IRC_CHANNEL   = $ENV{MC_IRC_CHANNEL}   // "#fritz";

my $BRIDGE_NAME = $ENV{MC_BRIDGE_NAME} // "minecraft";
my $BRIDGE_MARK = $ENV{MC_BRIDGE_MARK} // "\xE2\x80\x8B";  # U+200B, UTF-8

my $CHAT_RE = qr{
    ^\[\d{2}:\d{2}:\d{2}\]
    \ \[Server\ thread/INFO\]:
    \ (?:\[Not\ Secure\]\ )?
    <([^>]+)>\ (.*)
    $
}x;

my $SOCKET_PATH = "minecraft-bridge-pl.sock";
my $socket = FCGI::OpenSocket($SOCKET_PATH, 5);

my $request = FCGI::Request(
    \*STDIN,
    \*STDOUT,
    \*STDERR,
    \%ENV,
    $socket,
);

# --- Log tailing ---

my $log_pos;
my $log_ino;

# Remove Minecraft formatting codes and control characters.
sub strip_codes ($text) {
    $text =~ s/\xC2\xA7.//g;
    $text =~ s/[\x00-\x1F\x7F]//g;

    return $text;
}

# Return complete lines appended to the log since the last call.
sub read_new_lines () {
    my @stat = stat($LOG_PATH) or return;

    my ($ino, $size) = @stat[1, 7];

    if (!defined $log_ino) {
        # Skip existing history on first access.
        $log_ino = $ino;
        $log_pos = $size;

        return;
    }

    if ($ino != $log_ino || $size < $log_pos) {
        # The log was rotated or truncated.
        $log_ino = $ino;
        $log_pos = 0;
    }

    return if $size == $log_pos;

    open my $fh, "<:raw", $LOG_PATH or return;

    unless (seek($fh, $log_pos, 0)) {
        close $fh;
        return;
    }

    my $chunk = do {
        local $/;
        <$fh>;
    };

    close $fh;

    return unless defined $chunk;

    my $last_nl = rindex($chunk, "\n");
    return if $last_nl < 0;

    my $complete = substr($chunk, 0, $last_nl + 1);
    $log_pos += length $complete;

    my @lines = split /\n/, $complete;
    s/\r\z// for @lines;

    return @lines;
}

# Format a Minecraft message for the other IRC bridges.
sub format_bridge_message ($nick, $msg) {
    # Minecraft usernames are ASCII, so inserting after the first
    # character is safe even though the log is read as raw bytes.
    $nick =~ s/\A(.)/$1$BRIDGE_MARK/;

    return "$BRIDGE_NAME | $nick > $msg";
}

sub handle_poll () {
    my @out;

    for my $line (read_new_lines()) {
        next unless $line =~ $CHAT_RE;

        my ($nick, $msg) = ($1, $2);
        my $text = strip_codes($msg);

        next unless length $text;

        push @out, format_bridge_message($nick, $text);
    }

    return unless @out;

    print "$IRC_CHANNEL\n";
    print join("\n", @out), "\n";
}

# --- RCON ---

sub rcon_packet ($id, $type, $payload) {
    my $body = pack("l<l<", $id, $type) . $payload . "\0\0";

    return pack("l<", length $body) . $body;
}

# Read exactly the requested number of bytes.
sub read_exact ($sock, $n) {
    my $buf = "";

    while (length($buf) < $n) {
        my $chunk;
        my $got = sysread($sock, $chunk, $n - length($buf));

        return unless $got;

        $buf .= $chunk;
    }

    return $buf;
}

sub rcon_read_packet ($sock) {
    my $len_bytes = read_exact($sock, 4) or return;
    my $len = unpack("l<", $len_bytes);

    my $data = read_exact($sock, $len) or return;
    my ($id, $type) = unpack("l<l<", $data);

    my $payload = substr($data, 8, $len - 10);

    return ($id, $type, $payload);
}

# Open a connection, authenticate, and execute one command.
# Returns true on success.
sub rcon_command ($command) {
    my $sock = IO::Socket::INET->new(
        PeerHost => $RCON_HOST,
        PeerPort => $RCON_PORT,
        Proto    => "tcp",
        Timeout  => 2,
    ) or return 0;

    binmode $sock;

    print {$sock} rcon_packet(1, 3, $RCON_PASSWORD);

    # The server may send an empty response before the auth reply.
    my $authed = 0;

    for (1 .. 2) {
        my ($id, $type) = rcon_read_packet($sock);

        last unless defined $id;

        if ($type == 2) {
            $authed = $id == 1;
            last;
        }
    }

    unless ($authed) {
        close $sock;
        return 0;
    }

    print {$sock} rcon_packet(2, 2, $command);

    rcon_read_packet($sock);  # Ignore command output.

    close $sock;

    return 1;
}

# --- IRC -> Minecraft ---

sub relay_to_minecraft ($nick, $msg) {
    my $text = strip_codes("<$nick> $msg");

    utf8::decode($text);
    $text = substr($text, 0, 256);

    my $json = JSON::PP->new->utf8->encode({
        text => $text,
    });

    return rcon_command("tellraw \@a $json");
}

sub handle_chan_msg ($channel, $nick, $body) {
    return unless defined $channel && $channel eq $IRC_CHANNEL;
    return unless defined $body;

    chomp $body;

    return unless length $body;

    relay_to_minecraft($nick // "", $body);
}

# --- Main loop ---

while ($request->Accept() >= 0) {
    my $body = do {
        local $/;
        <STDIN>;
    };

    $body = "" unless defined $body;

    my $event = $ENV{EVENT} // "";

    if ($event eq "poll") {
        handle_poll();
    }
    elsif ($event eq "chan_msg") {
        handle_chan_msg(
            $ENV{CHANNEL},
            $ENV{USERNAME},
            $body,
        );
    }
}
