# Busted — isolated native alert preview

The UI is already English. The separate `--portfolio-demo` path displays the actual alert view in a normal closable window. It returns before constructing AppWiring, so no camera, keyboard monitor, Bluetooth, background polling, Telegram, brightness, volume or alert audio runs. The screen is explicitly staged and does not claim monitoring is active.

Build with `swift build`, then run the isolated app with `--portfolio-demo`. Core tests use existing fakes; they do not establish hardware or Telegram delivery.
