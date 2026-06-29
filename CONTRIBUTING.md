# Contributing to Busted

Thanks for taking a look. Bug reports, ideas, and pull requests are all welcome.

## Build and test

```bash
swift build -c release
swift test
```

You need macOS 14 or later and a Swift 6 toolchain (Xcode 16+).

## Where code goes

Busted keeps all decision logic in `BustedCore`, which imports only Foundation. The
detection engines (`AttentionEngine`, `RssiProximityEngine`, `SentinelCore`) are
value-type-driven state machines with injected clocks, so they are tested without a
camera, a phone, or real time. `BustedApp` is the adapter layer: it talks to AppKit,
Vision, AVFoundation, and CoreBluetooth, and forwards plain values into Core.

When you add behavior, put the logic in Core with a test, and keep the App side thin.
A change to how a trigger is decided should show up as a Core test, not a thing you can
only check by sitting in front of the webcam.

## Style

- Match the surrounding code. The project uses Swift 6 strict concurrency; new types that
  cross threads should be explicit about it (`Sendable`, `@MainActor`, or a documented
  `@unchecked Sendable` with the reason).
- Keep public Core APIs free of UI and hardware types.
- Tests are the contract. If you change a threshold or a state transition, update or add
  the test that pins it.

## Pull requests

1. Fork and branch from `master`.
2. Keep the change focused, with tests.
3. Make sure `swift build -c release` and `swift test` pass.
4. Describe what changed and why.

## Do not commit

- Secrets. The Telegram token lives in the macOS Keychain, never in the repo.
- `scripts/signing.env`, `config.json`, anything under `shame/`, or `*.log`. These are
  gitignored for a reason.

## Security

Found something exploitable? Please report it privately first rather than opening a public
issue, so it can be fixed before it is widely known.
