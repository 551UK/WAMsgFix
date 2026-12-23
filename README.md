# WAMsgFix

WAMsgFix fixes outgoing messages getting stuck on one grey tick in WhatsApp Messenger 25.1.80 (build 686433971).

This started for me around 9 December 2026. I could still receive messages and send them through WhatsApp Web. Updating WhatsApp fixed it straight away, but as soon as I downgraded to 25.1.80, I was back to one tick. I tested that exact build on rootless too and got the same result. In my tests, changing the WhatsApp version made all the difference. The iOS version didn’t matter.

I traced it back to the reporting token WhatsApp attaches to outgoing messages. Both 25.1.80 and 26.46.74 get the token version from a setting WhatsApp can update remotely, `rt_sender_reporting_token_version` (key `8860`). If WhatsApp doesn’t supply a value, 25.1.80 defaults to version 1.

On 22 December, I sent four texts to the same chat on 25.1.80, changing only that setting. I checked the other phone each time. **Version 1 stayed on one tick. Versions 2 and 3 went through, as did the message with the token disabled.**

In 26.46.74, `shouldValidateReportTokenWithMessageType:version:` checks both the message type and token version. I also found `drop_invalid_reporting_token` and `drop_missing_reporting_token`. WhatsApp may have tightened those checks, but I can’t confirm what changed on their end.

I went with version 2 because it was the lowest version that worked without removing the token. WAMsgFix hooks `integerForKey:defaultValue:` on `WAABProperties` and only changes the result for key `8860` if it’s below 2. In that case it returns 2. It leaves higher values, message content and delivery receipts alone.

Version 1.0.4 extends the same fix to six WhatsApp extensions, including ShareExtension and ServiceExtension, following [MasterShivnath007’s file and media tests](https://github.com/MasterShivnath007/WAMsgFix#tested-config). Each process tries to install the hook as soon as it loads. If the method isn’t available yet, it retries with increasing delays for about 15 seconds.

In WhatsApp itself, if a message is still waiting to send while the app is open, WAMsgFix asks WhatsApp to check its connection and send queues after about 5, 20, 60 and 180 seconds. It doesn’t create or resend messages itself.

**After installing WAMsgFix, fully close and reopen WhatsApp. You’ll need to resend any messages already stuck on one tick.**
