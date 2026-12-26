# WAMsgFix

Fixes older versions of WhatsApp where messages get stuck on one tick or a grey clock, and notifications don't come through when the app is closed. Works with WhatsApp and WhatsApp Business, rootful and rootless.

## One tick

WhatsApp attaches a reporting token to the messages you send. The version of that token is set by `rt_sender_reporting_token_version` (key `8860`), and older builds default to version 1.

I sent the same chat four texts and only changed that value each time. Version 1 stayed on one tick. Versions 2 and 3 went through, and so did a text with no token at all.

The tweak hooks `integerForKey:defaultValue:` on `WAABProperties` and returns 2 for key `8860` if the value is lower than that. If WhatsApp sets something higher it's left alone. It's hooked in the share extension too, so sharing from other apps works.

Newer WhatsApp builds check the token version in `shouldValidateReportTokenWithMessageType:version:`, and there are two flags called `drop_invalid_reporting_token` and `drop_missing_reporting_token`. That's why I kept the token and raised the version instead of removing it.

## Grey clock

A grey clock means the message hasn't left your phone yet. While WhatsApp is open, the tweak gets it to check the connection and wake the send queue 5, 20, 60 and 180 seconds after you hit send. It stops once the message goes, and it never sends anything twice.

WhatsApp 25.1.80 also drops the connection if the server takes longer than 20 seconds to reply, then reconnects and starts again. On a slow connection that can go round in circles, so after a timeout the tweak gives it 40 seconds.

## Notifications

When WhatsApp is closed, a separate process called `ServiceExtension` fetches your messages. Two things were breaking it:

- **Memory.** iOS gives it about 24 MB and it was using 21 MB before it even connected, so iOS killed it. The tweak hooks `memorystatus_control` in `runningboardd` and raises the limit to 40 MB. This comes from my [WAJetsam](https://github.com/551UK/WAJetsam-ServiceExtensionFix) tweak and needs iOS 13 or newer, as `runningboardd` doesn't exist before that.
- **Version.** It logs in separately from the app and was still reporting the old version. The tweak makes it report WhatsApp 2.26.49.75 on iOS 27.3.1. The main app isn't changed.

## Installing

1. Install the deb for your jailbreak.
2. Userspace reboot, or the memory limit won't change.
3. If you use Choicy, allow WAMsgFix in WhatsApp's `ServiceExtension`.

Messages already stuck on one tick need sending again.

You don't need FixWANotifs or WAJetsam with this. WASendFix gets removed when you install it.

## Credits

Mhster_Nice, whose WASendFix gave me the idea of reporting a newer version.
