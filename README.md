# WAMsgFix

Around 9 December 2026, messages I sent from WhatsApp Messenger 25.1.80 (build 686433971) started getting stuck on one grey tick. I could still receive messages, people could see when I was typing and I could send messages from WhatsApp Web. On the iPhone, WhatsApp’s servers acknowledged the messages without reporting an error, but they never reached the other phone.

Updating WhatsApp got messages working again, and downgrading to 25.1.80 brought the problem straight back. Re-registering the account also worked for about three hours in one test, then messages started getting stuck again. That made me wonder whether a setting could change while the same version of WhatsApp was still installed.

I traced the issue to the reporting token WhatsApp attaches to outgoing messages, including texts, photos, videos and voice notes. In WhatsApp’s `SharedModules` code, I found the method that decides whether a message gets a token, `WAReportTokenManager`’s `shouldAddReportTokenWithMessageType:`. I followed that code to see how WhatsApp chooses the token version and found a setting called `rt_sender_reporting_token_version` (key `8860`). This build defaults to version 1.

To check whether that was the cause, I made a test build that let me change that setting for each message. On 22 December, I sent four texts to the same chat and checked what arrived on the other phone. The text sent with version 1 stayed on one tick. Versions 2 and 3 both went through, as did the text sent with the token disabled (setting 0).

That narrowed the problem down to version 1. I can’t confirm what changed on WhatsApp’s servers in December, but changing that one setting was enough to get my messages delivered again.

WAMsgFix hooks `integerForKey:defaultValue:` on `WAABProperties`, the method WhatsApp uses to read this setting. It lets WhatsApp look up the value first and only changes the result for key `8860`. If it’s below 2, the tweak returns 2. If WhatsApp already uses 2 or higher, it leaves the value alone. I chose version 2 because it was the lowest version that worked in my tests while still sending a reporting token.

The tweak leaves the message itself and WhatsApp’s delivery receipts alone. It only affects new sends, so it won’t automatically retry anything that was already stuck.

I’ve tested this on WhatsApp Messenger 25.1.80. [Download the rootful (iOS 12+) or rootless (iOS 15+) package](https://github.com/551UK/WAMsgFix/releases/latest), install it, then fully close and reopen WhatsApp. You’ll need to resend any messages already stuck on one tick.
