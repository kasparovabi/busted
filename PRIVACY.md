# Privacy and lawful use

Busted is a security tool that photographs people and can send those photos off your
device. This document explains what it collects, where that data goes, and what is your
responsibility. It is not legal advice. If you deploy Busted anywhere people other than
you can be captured, check the law that applies to you.

## What Busted collects

- **Photos.** When a trigger fires, Busted captures a still image from the webcam as
  evidence. Images are written to `~/Library/Application Support/Busted/shame/` on your Mac.
- **Event log.** A small local log of trigger times and reasons, next to the photos.
- **Camera diagnostics (optional).** When tuning detection, Busted can write a log of
  face distance and attention scores. It records numbers, not images.

Busted does not collect analytics, telemetry, or usage data. It has no account, no server,
and phones home to nobody.

## Where the data goes

- **On your Mac, by default.** Photos and logs stay in your Application Support folder.
- **To your Telegram, if you enable it.** If you configure a Telegram bot, each trigger
  sends a message and the photo to the one chat ID you set as the owner. From that point
  the image is handled by Telegram under Telegram's own privacy policy. Nothing is sent to
  any other party. If you do not configure Telegram, nothing leaves your Mac.

## Retention

Evidence is purged automatically after 14 days by default. You can change the window with
`evidenceRetentionDays` in `config.json`, or delete everything at any time by removing the
`~/Library/Application Support/Busted/` folder.

## What Busted deliberately does not do

- It never shows the captured photo on screen during the show. The image goes to the
  evidence folder and to you, not to the person in front of the Mac.
- It does not record video or audio.
- It does not destroy, move, or read your files. The "self-destruct" countdown in the
  show is a joke; nothing is harmed.

## Your responsibilities

You control where Busted runs and who it can capture. That makes the lawful-use call yours,
not the software's. Depending on where you are, the following may apply:

- **Notice and consent.** Many places require that people be told they may be recorded.
  Busted shows a visible "this Mac is monitored" banner while armed; use it, and add your
  own sign if your situation calls for one.
- **Workplace rules.** Recording colleagues can be restricted by employment law, works
  councils, or company policy even where general recording is allowed.
- **Regional law.** The EU's GDPR treats a photo of an identifiable person as personal
  data. Some US states require all-party consent for recording, and a few regulate
  biometric data specifically. Other countries have their own rules.

Get consent where it is required, post notice, and do not point Busted at people who have
not been told. Using it to harass, stalk, or secretly surveil someone is on you, and it is
likely illegal.

## No warranty

Busted is free software under the GPL-3.0 and comes with no warranty. See [LICENSE](LICENSE).

## Deleting your data

Quit Busted, then delete `~/Library/Application Support/Busted/`. To remove the stored
Telegram bot token from the macOS Keychain:

```bash
security delete-generic-password -s "com.busted.app.telegramToken"
```
