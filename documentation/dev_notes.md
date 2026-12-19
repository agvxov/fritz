# Fritz dev notes

## Python IRC library

Its shit.

As mentioned in the code, it may randomly eat messages too long WITHOUT an exception.
This lenght is also independent of the IRC protocol.

It does not support IRCv3 even tho IRCv3 is the best thing ever.

It should be swapped out and or updated when possible (note left in 2026).

## Architecture

I've gotten complaints previously that registering the events manually is annoying.
Technically speaking yes,
however adding a handshake to the protocol would complicate all plugins downstream
and adding a customization layer on top of that is even more nightmarish.
As such, I stand strong by my descision.
