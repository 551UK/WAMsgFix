# WAMsgFix

Fixes outgoing messages stuck on **one grey tick** in older WhatsApp Messenger on
jailbroken iOS. Confirmed on **WhatsApp 25.1.80** (build 686433971), iOS 12+ (rootful) / iOS 15+ (rootless).

## The problem

Around 9 December 2026, ordinary outgoing messages on this build started staying
on one tick forever. The server acknowledged them, but they never reached the
recipient. Incoming messages, typing indicators and polls still worked.

## The cause

WhatsApp attaches a **reporting token** to texts, media and voice notes. The token
carries a version number, set by the account property
`rt_sender_reporting_token_version` (AB key `8860`, default `1`).

This build sends **version 1**, which WhatsApp no longer accepts — the message is
acked and then dropped. Testing on-device (22 Dec 2026):

| Token version | Result |
|---|---|
| 1 (this build's default) | one tick, never delivered |
| 2 | delivered |
| 3 | delivered |
| 0 (no token) | delivered |

Polls were unaffected because they are not on the app's list of message types that
carry a token.

## The fix

A single hook on `-[WAABProperties integerForKey:defaultValue:]` raises key `8860`
to `2` when the app would otherwise use a value below `2`. Nothing else changes.
Version `2` is used rather than `0` because the token is still sent (some chats
that contain Meta AI require one), and rather than `3` because `2` is the version
other current WhatsApp clients send.

## Install

Install **one** of:

- `WAMsgFix_1.0.0_rootful.deb` — rootful jailbreaks (Taurine, unc0ver, palera1n rootful)
- `WAMsgFix_1.0.0_rootless.deb` — rootless jailbreaks (Dopamine, palera1n rootless)

Then fully close and reopen WhatsApp. Rootful supports iOS 12+, rootless iOS 15+.

Requires a Substrate-compatible hooking layer (libhooker / Substitute / Substrate).
Remove any earlier poll workaround (WAPollMsg / WATextCompat) first.

## Build from source

Needs `clang`, `ld64.lld` 18+, `dpkg-deb`, and an `iPhoneOS14.5.sdk`
(from [theos/sdks](https://github.com/theos/sdks)):

```sh
SDK=/path/to/iPhoneOS14.5.sdk ./build.sh
```

`finish.py` validates the ARM64 lazy-binding offsets and page hashes and marks the
ad-hoc signature after linking.

## Limitations

- Built for WhatsApp Messenger **25.1.80**. Other builds are untested; the fix is
  version-independent in principle, but the hooked method must exist with the same
  signature.
- Messages already stuck on one tick must be resent.
- Groups containing Meta AI may behave differently.
- If WhatsApp later stops accepting version 2, raise the minimum to 3 in
  `src/Tweak.m`.
- Not tested with WhatsApp Business.

## How it was found

Full investigation notes are in [`INVESTIGATION.md`](INVESTIGATION.md).

## License

MIT. See [`LICENSE`](LICENSE).

## Disclaimer

Unofficial modification, not affiliated with or endorsed by WhatsApp or Meta.
Use at your own risk.
