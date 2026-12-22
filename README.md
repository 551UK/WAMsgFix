# WAMsgFix

I tracked down the one-tick issue on WhatsApp 25.1.80 to the reporting token WhatsApp attaches to outgoing messages. In my tests, messages sent with version 1 of the token stayed on one grey tick. Switching to version 2 got them delivered again.

WAMsgFix makes WhatsApp use version 2 if it would otherwise use an older version. The other person gets a normal text instead of a poll.

If you have WAPollMsg or WATextCompat installed, remove it first. [Download the rootful (iOS 12+) or rootless (iOS 15+) package](https://github.com/551UK/WAMsgFix/releases/latest), then install it and restart WhatsApp. You'll need to resend any messages already stuck on one tick.
