#!/usr/bin/perl
use v5.36;
use FCGI;

# Events: chan_msg, priv_msg
#   add_arm("tell.pl", ['chan_msg', 'priv_msg'])
#
# .tell nick message...   -- queue a message for `nick`
#
# Queued messages are delivered,
#  and removed from the store,
#  only when the target nick sends a message.
# You would think that joins are meaningful,
#  but introduce bouncers into the mix and it becomes chaos.
# IRCv3 could significantly improve the reliability of this arm,
#  but Python's IRC library is a bit grap as of 2026.
#
# Messages are delivered on whichever channel the user speaks in,
#  which may differ from the channel they were sent from.
#
# Store format, one record per line:
#   to \t from \t epoch \t message

my $STORE = $ENV{TELL_FILE} // 'tell.store';

my $socket  = FCGI::OpenSocket('tell-pl.sock', 5) or die "cannot open socket\n";
my $request = FCGI::Request(\*STDIN, \*STDOUT, \*STDERR, \%ENV, $socket);

# Read the store, let $update decide what to keep, and write back atomically.
# $update receives the current lines and returns (\@keep_or_undef, $result).
# undef for the first element means "leave the file alone".
# Returns $result, or undef on I/O failure.
sub update_store ($update) {
    my @lines;
    if (-e $STORE) {
        open my $in, '<', $STORE or return;
        chomp(@lines = <$in>);
        close $in;
    }

    my ($keep, $result) = $update->(@lines);
    if (defined $keep) {
        my $tmp = "$STORE.$$.tmp";
        open my $out, '>', $tmp or return;
        print {$out} map { "$_\n" } @$keep;
        close $out or return;
        rename $tmp, $STORE or return;
    }
    return $result // 1;
}

sub store_tell ($to, $from, $msg) {
    my $line = join "\t", $to, $from, time, $msg;
    return update_store(sub (@lines) { ([@lines, $line], 1) });
}

# Remove and return every queued record addressed to $nick.
sub take_tells ($nick) {
    my $mine = update_store(sub (@lines) {
        my (@mine, @rest);
        for my $l (@lines) {
            my ($to) = split /\t/, $l, 2;
            if (defined $to && lc($to) eq lc($nick)) { push @mine, $l }
            else                                     { push @rest, $l }
        }
        return (@mine ? \@rest : undef, \@mine);
    }) or return;
    return @$mine;
}

sub fmt_ts ($epoch) {
    my @t = gmtime($epoch);
    return sprintf('%04d-%02d-%02d %02d:%02dZ', $t[5]+1900, $t[4]+1, $t[3], $t[2], $t[1]);
}

sub format_tell ($nick, $line) {
    my (undef, $from, $ts, $msg) = split /\t/, $line, 4;
    return "$nick: \x{03}06<$from\@" . fmt_ts($ts) . ">\x{03}00 $msg";
}

sub reply ($chan, @lines) {
    print "$chan\n";
    print "$_\n" for @lines;
}

while ($request->Accept() >= 0) {
	my $body  = do { local $/; <STDIN> } // '';
	chomp $body;
	my $event = $ENV{EVENT}    // '';
	my $user  = $ENV{USERNAME} // '';
	my $chan  = $ENV{CHANNEL}  // '';

	next unless $event eq 'chan_msg' || $event eq 'priv_msg';

	# The user just spoke, so they are present. Deliver and remove.
	my @out = map { format_tell($user, $_) } take_tells($user);

	if ($body =~ /^\.tell\s+(\S+)\s+(.+)$/s) {
		my ($to, $msg) = ($1, $2);
        # This is a condition we used to have,
        #  but turned out to be more annoying than useful.
        # A legitimate usecase is setting a reminder for yourself
        #  when heading to sleep for the day.
		#if (lc($to) eq lc($user)) {
		#	push @out, "-- talking to yourself?";
		#}
		if (store_tell($to, $user, $msg)) {
			push @out, "\x{03}03-- will tell $to when they're back.";
		} else {
			push @out, "\x{03}04-- storage error.";
		}
	}

	reply($chan, @out) if @out;
}
