# WAMsgFix

WAMsgFix fixes the issue where outgoing messages on older builds of WhatsApp Messenger stay on one grey tick and never reach the other person. It works on both rootful and rootless jailbreaks.

I traced the problem to the reporting token WhatsApp attaches to outgoing messages. WhatsApp can set the token version remotely through `rt_sender_reporting_token_version` (key `8860`). The older build I tested defaults to version 1 when it doesn’t receive a value.

I sent four texts to the same chat, changing only that setting and checking the receiving phone each time. **Version 1 stayed on one tick. Versions 2 and 3 both arrived, as did the text sent without a token.**

In a newer WhatsApp build, I found that `shouldValidateReportTokenWithMessageType:version:` takes the token version into account alongside the message type. I also found two flags, `drop_invalid_reporting_token` and `drop_missing_reporting_token`. I couldn’t confirm whether WhatsApp had enabled either one, but the tests showed I could restore delivery and keep the token in place.

WAMsgFix hooks `integerForKey:defaultValue:` on `WAABProperties`. It only changes the result for key `8860` when the value is below 2. I chose 2 because it was the lowest token version that worked in my tests. If WhatsApp supplies a higher value, the tweak leaves it alone.

The same fix runs in WhatsApp’s share extension when you send photos or files from another app. It leaves message content and delivery receipts untouched.

A grey clock means the message is still waiting to send. While WhatsApp is open, WAMsgFix tracks each pending send separately and asks WhatsApp to check its connection and wake the send queue after roughly 5, 20, 60 and 180 seconds. Checks stop as soon as the task finishes or fails. The tweak never resends the message itself.

WAMsgFix also aims to bring back notifications while WhatsApp is closed. Pushes are handled by a separate process, `ServiceExtension`, which makes its own connection to WhatsApp. In both the app and that extension, WAMsgFix reports a newer WhatsApp version and iOS version to WhatsApp’s servers, and moves the cutoff date for unsupported iOS versions.

## Settings

Open **Settings → WAMsgFix** to turn either one off or change the target:

| Setting | Default |
| --- | --- |
| WhatsApp version | 2.26.49.75 |
| iOS version and build | 27.3.1 (24C101) |
| Show Status | Off |

- Use real release numbers. The iOS version and build must belong together.
- WhatsApp still runs using your real iOS version. Only what it sends to its servers changes, and your device model is never changed.
- A version is never lowered, and is left alone if Axolotl, WAOSVersion or another tweak has already changed it.
- **Show Status** shows an alert when WhatsApp opens, with what’s being reported and when the notification extension last started.
- Fully close and reopen WhatsApp after changing anything.
- If you use Choicy, allow WAMsgFix in WhatsApp’s `ServiceExtension`. If it’s blocked there, notifications won’t be fixed.

The iOS reporting and a related camera fix come from [WAOSVersion](https://github.com/551UK/WAOSVersion).

This replaces WASendFix. If you have it installed, it’s removed when you install WAMsgFix. The idea comes from WASendFix by Mhster_Nice. WAMsgFix has its own implementation and doesn’t report version 99.99.99.99, which left messages on a grey clock for one user.

WAMsgFix also loads in WhatsApp Business (`net.whatsapp.WhatsAppSMB`) and its extensions. The delivery tests above were done in Messenger. If a Business build doesn’t have the same methods, the tweak leaves it alone.

After installing WAMsgFix, fully close and reopen WhatsApp or WhatsApp Business. You’ll need to resend any messages already stuck on one tick.
