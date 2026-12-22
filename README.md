# WAMsgFix

WAMsgFix fixes outgoing messages getting stuck on one grey tick in WhatsApp Messenger 25.1.80 (build 686433971). I traced the issue to the version of the reporting token WhatsApp attaches to outgoing messages.

Around the 9th of december, my whatsapp messages started getting stuck on one tick. I could still receive messages and send them through whatsapp web without any issues. Updating whatsapp fixed it straight away, but as soon as i downgraded back to 25.1.80, the issue returned.

I also tested this exact version of whatsapp on rootless and had the same issue. it's the whatsapp version that matters here, the ios version makes no difference.

Both 25.1.80 and 26.46.74 read the token version from a setting WhatsApp can update remotely, `rt_sender_reporting_token_version` (key `8860`). If WhatsApp hasn’t supplied a value, 25.1.80 falls back to version 1.

On 22 December, I sent four texts to the same chat from 25.1.80, changing only that setting each time. I checked the receiving phone after each send. **Version 1 stayed on one tick. Versions 2 and 3 both arrived.** The text I sent with the token disabled also arrived.

Comparing the two builds turned up a change in how WhatsApp checks these tokens. In 26.46.74, the validation method takes the token version as well as the message type (`shouldValidateReportTokenWithMessageType:version:`). The newer build also includes separate settings for dropping messages with invalid tokens (`drop_invalid_reporting_token`) and missing tokens (`drop_missing_reporting_token`). Stricter validation would explain why version 1 stopped working, but I can’t confirm which settings WhatsApp enabled or when.

I chose version 2 because it was the lowest version that worked in my tests and still included a token. Disabling the token worked too, but that depends on WhatsApp continuing to accept messages without one.

WAMsgFix hooks `integerForKey:defaultValue:` on `WAABProperties` and only changes the result for key `8860`. If the value is below 2, the tweak returns 2. If WhatsApp already supplies version 2, 3 or higher, it leaves that value alone. The message content and delivery receipts are untouched.

I’ve tested this on WhatsApp Messenger 25.1.80. After installing the tweak, fully close and reopen WhatsApp. You’ll need to resend any messages already stuck on one tick.
