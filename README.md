# WAMsgFix

Around 9 December 2026, messages I sent from WhatsApp Messenger 25.1.80 (build 686433971) started getting stuck on one grey tick. I could still receive messages, people could see when I was typing and I could send messages from WhatsApp Web. On the iPhone, WhatsApp’s servers acknowledged the messages without reporting an error, but they never reached the other phone.

I traced the issue to the reporting token WhatsApp attaches to outgoing messages, including texts, photos, videos and voice notes. While looking through WhatsApp’s `SharedModules` code, I found that the app reads a setting called `rt_sender_reporting_token_version` (key `8860`) to decide which version number to put on the token. This build defaults to version 1.

To check whether that was the cause, I made a test build that let me change that setting for each message. On 22 December, I sent four texts to the same chat and checked what arrived on the other phone. The text sent with version 1 stayed on one tick. Versions 2 and 3 both went through, as did the text sent with the token disabled (setting 0).

That narrowed the problem down to version 1. I can’t confirm what changed on WhatsApp’s servers in December, but changing that one setting was enough to get my messages delivered again.

WAMsgFix makes a single change to the value WhatsApp reads for key `8860`. If it’s below 2, the tweak returns 2. If WhatsApp already uses 2 or higher, it leaves the value alone. I chose version 2 because it was the lowest version that worked in my tests while still sending a reporting token.

I’ve tested this on WhatsApp Messenger 25.1.80. [Download the rootful (iOS 12+) or rootless (iOS 15+) package](https://github.com/551UK/WAMsgFix/releases/latest), install it, then fully close and reopen WhatsApp. You’ll need to resend any messages already stuck on one tick.
