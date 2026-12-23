# WAMsgFix

WAMsgFix fixes the issue where outgoing messages on older builds of WhatsApp Messenger stay on one grey tick and never reach the other person. It works on both rootful and rootless jailbreaks.

I traced the problem to the reporting token WhatsApp attaches to outgoing messages. WhatsApp reads the token version from `rt_sender_reporting_token_version` (key `8860`). In my tests, messages using version 1 stayed on one tick, while versions 2 and 3 went through. WAMsgFix sets a minimum of 2 and leaves higher values alone.

The same fix runs in WhatsApp’s share extension when you send photos or files from another app. It leaves message content and delivery receipts untouched.

A grey clock means the message is still waiting to send. While WhatsApp is open, WAMsgFix tracks each pending send separately and asks WhatsApp to check its connection and wake the send queue after roughly 5, 20, 60 and 180 seconds. Checks stop as soon as the task finishes or fails. The tweak never resends the message itself.

After installing WAMsgFix, fully close and reopen WhatsApp. There’s nothing to configure. You’ll need to resend any messages already stuck on one tick.
