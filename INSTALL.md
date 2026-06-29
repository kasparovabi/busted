# Installing Busted

## 1. Build and bundle

```bash
git clone https://github.com/kasparovabi/busted.git
cd busted
./scripts/bundle-app.sh
cp -R "build/Busted.app" ~/Applications/
open ~/Applications/Busted.app
```

`bundle-app.sh` builds in release, assembles `build/Busted.app`, and signs it.

**Siren sound.** A default siren ships at `Resources/siren.mp3`. Replace it with your own
mp3 at the same path to change the sound, or delete it and the show runs silent.

**Signing.** The default is ad-hoc, which runs locally but makes macOS reset the Camera and
Input Monitoring grants on every rebuild. For a daily install, put a stable Apple Development
identity in `scripts/signing.env` (gitignored) so the grants persist:

```bash
security find-identity -v -p codesigning        # find your "Apple Development" SHA
echo 'BUSTED_SIGN_IDENTITY=YOUR_CERT_SHA' > scripts/signing.env
```

## 2. Permissions

System Settings › Privacy & Security:

- **Camera** for the attention engine and photo evidence.
- **Input Monitoring** for the instant keyboard and mouse trigger.
- **Bluetooth** for iPhone presence (optional).

macOS prompts for these on first use. Grant them, then relaunch.

## 3. Telegram bot (optional)

Remote alerts and control. Skip this and Busted still runs the show, siren, and local
evidence; it just will not message you.

1. Create a bot with [@BotFather](https://t.me/BotFather) and copy the token.
2. Get your chat id from [@userinfobot](https://t.me/userinfobot).
3. Store the token in the macOS Keychain (it is never read from disk):
   ```bash
   security add-generic-password \
     -a "com.busted.app.telegramToken" \
     -s "com.busted.app.telegramToken" \
     -w "YOUR_BOT_TOKEN"
   ```
4. Create `~/Library/Application Support/Busted/config.json`:
   ```json
   { "ownerChatID": 1234567, "evidenceRetentionDays": 14 }
   ```

Bot commands: `/arm` `/disarm` `/stop` `/photo` `/siren` `/status` `/gallery`. Only the chat
id you set as `ownerChatID` is obeyed; messages from anyone else are ignored.

## 4. iPhone presence (optional)

Menu bar › Pair iPhone, bring the phone within 10cm, and the 10-second scan saves the
nearest device to `config.json`. Busted then arms when you walk out of Bluetooth range and
disarms when you return.

## 5. Run at login

```bash
./scripts/install-launchagent.sh   # LaunchAgent com.busted.app
./scripts/uninstall.sh             # remove it
```

## 6. config.json reference

| Key | Meaning |
|---|---|
| `ownerChatID` | Telegram chat id that receives alerts and may command the bot |
| `evidenceRetentionDays` | Days before captured photos auto-purge (default 14) |
| `iphonePeripheralUUID` / `iphonePeripheralName` | Set by pairing; identifies your phone |
| `camNearnessRampStart` / `camNearnessRampFull` | Face-height fraction where "close enough" begins and maxes. Raise both to ignore people farther away. |
| `camMinDwellSeconds` | Seconds of sustained attention before the camera fires |
| `camTriggerThreshold` | Score needed to fire (0..1) |
| `camStrongDwellSeconds` | Faster path for a very close, on-axis face |

The camera defaults suit a typical desk. If passersby trigger it, raise `camNearnessRampStart`
and `camNearnessRampFull`; if it misses you, lower them.

## 7. Verify

- [ ] `open ~/Applications/Busted.app --args --demo` runs a 3-second show with no crash
- [ ] Menu bar › Arm shows the "monitored" banner
- [ ] After the grace period, press a key: show, siren, and a Telegram photo
- [ ] Wave at the camera without touching the keyboard: it triggers
- [ ] Telegram `/stop` ends the show; `/disarm` disarms; a command from another chat is ignored
- [ ] Toggle Input Monitoring off and on: the tap self-heals within a few seconds
- [ ] Turn off Wi-Fi, trigger, turn it back on: the queued event reaches Telegram
