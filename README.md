# WAMsgFix

WAMsgFix fixes the issue where outgoing messages on older builds of WhatsApp Messenger stay on one grey tick and never reach the other person. It works on both rootful and rootless jailbreaks.

I traced the problem to an outdated reporting token that WhatsApp attaches to outgoing messages. WAMsgFix tells WhatsApp to use a newer token when needed. It leaves your messages and delivery receipts alone. The same fix also applies when you share photos or files from another app.

If a message gets stuck on the grey clock while WhatsApp is open, WAMsgFix asks WhatsApp to check its connection and send queue. The first check happens after about five seconds, with up to three more if the message is still waiting. The tweak never resends the message itself.

After installing WAMsgFix, fully close and reopen WhatsApp. There’s nothing to configure. You’ll need to resend any messages already stuck on one tick.
