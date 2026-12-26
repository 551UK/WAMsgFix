# WAMsgFix

WAMsgFix fixes the issue where outgoing messages on older builds of WhatsApp Messenger stay on one grey tick and never reach the other person. It works on both rootful and rootless jailbreaks.

I traced the problem to the reporting token WhatsApp attaches to outgoing messages. WhatsApp can set the token version remotely through `rt_sender_reporting_token_version` (key `8860`). The older build I tested defaults to version 1 when it doesn’t receive a value.

I sent four texts to the same chat, changing only that setting and checking the receiving phone each time. **Version 1 stayed on one tick. Versions 2 and 3 both arrived, as did the text sent without a token.**

In a newer WhatsApp build, I found that `shouldValidateReportTokenWithMessageType:version:` takes the token version into account alongside the message type. I also found two flags, `drop_invalid_reporting_token` and `drop_missing_reporting_token`. I couldn’t confirm whether WhatsApp had enabled either one, but the tests showed I could restore delivery and keep the token in place.

WAMsgFix hooks `integerForKey:defaultValue:` on `WAABProperties`. It only changes the result for key `8860` when the value is below 2. I chose 2 because it was the lowest token version that worked in my tests. If WhatsApp supplies a higher value, the tweak leaves it alone.

The same fix runs in WhatsApp’s share extension when you send photos or files from another app. It leaves message content and delivery receipts untouched.

A grey clock means the message is still waiting to send. While WhatsApp is open, WAMsgFix tracks each pending send separately and asks WhatsApp to check its connection and wake the send queue after roughly 5, 20, 60 and 180 seconds. Checks stop as soon as the task finishes or fails. The tweak never resends the message itself.

WAMsgFix also loads in WhatsApp Business (`net.whatsapp.WhatsAppSMB`) and its extensions. The delivery tests above were done in Messenger. If a Business build doesn’t have the same methods, the tweak leaves it alone.

## Notifications

When WhatsApp is closed, messages are fetched by a separate process, `ServiceExtension`. On WhatsApp 25.1.80 it was failing for two reasons:

- **Memory.** iOS allows it about 24 MB, and it used 21 MB before it had even connected, so iOS closed it. WAMsgFix raises the limit to 40 MB. This is the memory part of my [WAJetsam](https://github.com/551UK/WAJetsam-ServiceExtensionFix) tweak. It needs iOS 13 or newer.
- **Version.** It logs in to WhatsApp separately from the app, and still reported the old version. WAMsgFix makes it report WhatsApp 2.26.49.75 and iOS 27.3.1. The main app is left alone.

I tested this on a rootless iPhone running iOS 16.3.1. The rootful version of the memory fix hasn’t been tested on a phone yet.

You don’t need FixWANotifs or WAJetsam as well, because the memory fix is built in. WASendFix is removed when you install WAMsgFix. The idea of reporting a newer version came from WASendFix by Mhster_Nice.

## Installing

Do a userspace reboot after installing, or the memory limit won’t change. If you use Choicy, allow WAMsgFix in WhatsApp’s `ServiceExtension`.

After installing WAMsgFix, fully close and reopen WhatsApp or WhatsApp Business. You’ll need to resend any messages already stuck on one tick.
