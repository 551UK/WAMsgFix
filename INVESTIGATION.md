# WAMsgFix — how the one-tick issue was found

## Symptom

On WhatsApp Messenger 25.1.80 (build 686433971), from ~9 Dec 2026:

- outgoing ordinary text: one grey tick, never delivered
- incoming messages, typing indicators: worked
- genuine polls: delivered (two ticks, then blue on read)
- WhatsApp Web: unaffected
- re-registering restored sending for ~3 hours; updating the app fixed it;
  downgrading brought the issue back

## Key observation

On the same device, account and chat, a poll delivered where an identical text did
not. So the outgoing pipeline was intact — the difference was in what distinguished
a text from a poll.

## Root cause

Static analysis of `SharedModules` (25.1.80) showed WhatsApp attaches a
**reporting token** to certain outgoing message types. The decision is made in:

- `-[WAReportTokenManager shouldAddReportTokenWithMessageType:]`

which returns NO when AB property `8860`
(`rt_sender_reporting_token_version`, default `1`) is below 1; YES for the message
types on a fixed inclusion list (text = 1, media, etc.); and otherwise the inverse
of AB property `9818` (`rt_report_token_from_inclusion_list`). Polls (type 46) are
not on the list, so they went out without a token.

The token version written into `<reporting_token v=...>` comes from key `8860`.

## On-device test (22 Dec 2026)

A diagnostic build forced key `8860` per message and sent one text at each value:

| `8860` | delivered? |
|---|---|
| 1 (default) | no (one tick) |
| 2 | yes |
| 3 | yes |
| 0 (no token) | yes |

Conclusion: WhatsApp stopped accepting reporting-token **version 1**. The 25.1.80
build defaults to version 1 unless the server updates key `8860`, which likely
explains both the onset date and the temporary recovery after re-registration.

## Fix

Raise key `8860` to `2`. See `src/Tweak.m`.
