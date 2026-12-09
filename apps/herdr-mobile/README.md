# herdr mobile

Your coding agents, on the machines that hold your code, on the phone in your
hand. A nanoui rewrite of [herdr mobile](https://github.com/ogulcancelik/herdr-mobile)
in Zig 0.17: the same Ink (dark) design, the same board, drawn by nanoui's own
renderer on macOS, iOS, Linux, Windows and Android — and a real connection to a
machine, over SSH, in the app.

```sh
cd apps/herdr-mobile
zig build run                      # the app (a window; use snapshots headless)
zig build test                     # state, every screen, and a real connection
zig build run -- --nanoui-snapshot=/tmp/board.png --nanoui-wait=0.4
```

Nothing is shown on the developer's screen by a snapshot run: nanoui draws the
frame offscreen and writes a PNG. `--nanoui-wait` is in seconds: `0.4`, not
`400`.

## One app, phone and desktop

The view is the same at both widths; the frame differs. Narrow (a phone
window), the board *is* the app, and Machines, Settings and a session are
pages pushed over it. Wide (a window wide enough for a sidebar, 900 points),
`src/shell.zig` draws herdr's own desktop arrangement: a quiet sidebar with
the pages as navigation, **This Mac** — the machine the app is running on,
answering in the app's own process — and the remote link under it, with the
page centred beside the sidebar at a readable 760 points.

```sh
zig build run                                  # 1080×760: the desktop frame
HERDR_WINDOW=390x844 zig build run             # the phone's frame, same binary
HERDR_WINDOW=1440x900 zig-out/bin/herdr-mobile --nanoui-snapshot=/tmp/wide.png
```

**This Mac** is a real host, not a mock-up: `src/net/host_ops.zig` answers the
same `hello`, `fs.list`, `fs.stat` and `keeper.probe` JSON the reference host
sends over a socket, called in process through Zig 0.17's `std.Io`. It is what
the app opens with, and it is how you can see the protocol work before any SSH
is set up:

```sh
zig build probe -- local "$HOME"     # the hello, the keeper's answer, the home's names
```

Every platform builds from this machine:

```sh
zig build -Dtarget=aarch64-linux-gnu --prefix zig-out/linux      # zig-out/linux/bin/herdr-mobile
zig build -Dtarget=x86_64-windows-gnu --prefix zig-out/win       # zig-out/win/bin/herdr-mobile.exe
zig build $(sh ../../tools/ios/zig-lib.sh) -Dtarget=aarch64-ios-simulator --prefix zig-out/ios
zig build -Dtarget=aarch64-linux-android --prefix zig-out/android  # zig-out/android/android/herdr.apk
```

The iOS and Android builds are real bundles (the same `tools/ios/bundle.zig`
and `tools/android/apk.zig` the rest of nanoui uses): `zig build run` on an iOS
target installs `herdr.app` in the booted Simulator, on an Android target the
APK on the device `adb` sees. Headless, `xcrun simctl launch <udid>
dev.nanoui.herdrmobile --nanoui-snapshot=/tmp/ios.png --nanoui-wait=0.8` writes
the frame with no window at all.

## The connection is real

`src/net/` is an SSH client written in Zig, with no libssh2 and no C:

- `ssh_wire.zig` — versions, packets, `mpint`s, and the one cipher OpenSSH and
  this client agree on first: `aes256-gcm@openssh.com` (its nonce is the
  derived IV with a counter in the last eight bytes, and the length field is
  the associated data).
- `ssh_key.zig` — `openssh-key-v1` private keys (`none` cipher, `ed25519`),
  read from a file the app is pointed at.
- `ssh.zig` — `curve25519-sha256` key exchange, the host key verified against
  the one remembered for that name (a changed key is an error, never a
  prompt), `ssh-ed25519` user authentication, one session channel.
- `ssh_channel.zig` — the channel's data, stderr, exit status and window.
- `host_wire.zig` — herdr host's frames: the 14-byte banner, `OPEN`/`MSG`/
  `DATA`/`CREDIT`/`END`, streams, JSON arguments.
- `host_client.zig` — `~/.herdr-mobile/bin/herdr-host-<version> serve` over
  that channel, the hello both ways, and `call(service, method, args)`.

`src/live.zig` runs a connection on a worker thread: what it found is published
to the frame through an atomic phase (the UI never blocks), and the Machines
page draws it — the host's own hello, its routes, and the first names in the
machine's home.

`src/host_ref.zig` (`zig-out/bin/herdr-host-ref`) is a host you can talk to
before upstream's binary is on the machine: it speaks the same frames and
answers `fs.list`, `fs.stat` and `keeper.probe`. The app's own test uses it
against a loopback sshd, so the whole way — SSH, frames, JSON, card — is
covered by `zig build test` when a test bed is there, and the failure card when
it is not.

A throwaway sshd for the app's own test is one command — one key, one user, no
passwords, no PAM, nothing in the system's configuration:

```sh
sh tools/sshd-testbed.sh            # 127.0.0.1:2222, key /tmp/herdr-sshd/clientkey
sh tools/sshd-testbed.sh stop
```

To try it by hand, anywhere with an SSH login:

```sh
# on the machine that holds the code
~/.herdr-mobile/bin/herdr-host-0.9.5 serve   # or any command that speaks the frames

# in the app: Machines → Connect to a machine
#   Address            127.0.0.1:2222
#   Login              you
#   Key on this phone  ~/.ssh/id_ed25519
#   Command on the machine   herdr-host serve
```

The fields can be seeded from the environment — `HERDR_MACHINE_ADDRESS`,
`HERDR_MACHINE_KEY`, `HERDR_MACHINE_COMMAND` — and `HERDR_LINK_LOG=1` prints
what a connection found to stderr, for the case where the screen that says why
is not in front of you.

What the transport does not do yet, in the open: no password authentication, no
AES-CTR + HMAC fallback (OpenSSH's first proposal is GCM, which is what this
uses), no rekeying in a long session, and no connect timeout (Zig 0.17's
`netConnectIpPosix` panics on one, so the OS decides).

## Where it stands

- **The connection is real**: an SSH client in Zig (curve25519, ed25519,
  `aes256-gcm@openssh.com`) completes a handshake with a stock OpenSSH, and
  `herdr-host-ref serve` answered over it — `hello`, then the home's 418 names,
  on the Machines card. `sh tools/sshd-testbed.sh` builds that testbed in one
  command (127.0.0.1:2222).
- **This Mac is a host too**: the same `hello`/`fs.list`/`fs.stat`/`keeper.probe`
  JSON, answered in the app's own process (`src/net/host_ops.zig`), so the app
  opens with a machine that actually answers. `zig build probe -- local "$HOME"`
  is that call from a shell.
- **The desktop is a first-class frame**: `src/shell.zig` lays herdr's own
  arrangement above 900 points — sidebar, This Mac, the remote link, the page
  centred at 760 — and the phone's page stack below it.
- **The interface is complete enough to use**: the board, a session, machines,
  settings, and the sheets that answer questions. The eleven agents on the board
  are still a demonstration until a real keeper answers; everything a machine
  says is real.

Verified on this machine: `zig build test` 49/49, four platform builds
(macOS, Linux, Windows, iOS Simulator, Android APK), offscreen snapshots at
390×844, 1080×760 and 1440×900. Every file stays under 600 lines.

Not here yet:

- **ACP sessions**: an agent is a process speaking ACP on the machine; the
  keeper keeps it alive across a dropped link. The wire is in place
  (`keeper.probe`, `keeper.list` are called for real), the sessions are not.
- **The rest of the host's services**: events, files (`fs.read/watch`), ports,
  transfers.
- **Reconnect and several machines at once**: one link at a time today.

The state layer is already shaped for that: `state.zig` holds what the screens
read, and nothing in `board.zig`, `session.zig`, `machines.zig` or
`settings.zig` knows where an agent came from.

## Design

The rules the screens follow, from upstream's `DESIGN.md`:

- **Content is the interface.** Flat rows with hairlines, not cards; a
  container (a terminal, a panel) is the exception.
- **Hierarchy is size and weight**, not colour.
- **One accent** (`#5E6AD2`) for the thing that is chosen; every other colour
  means a state.
- **Shape before colour** in status: a status glyph says it first
  (`StatusGlyph`), and a row never repeats the word for what its glyph already
  shows.
- **Hairlines, not shadows.** The only shadow is for a floating bar.
- **Press is answered at once** (pointer-down), never after a gesture ends.
- **Motion is quiet** and nothing moves when nothing changes.
- **44 points** is the smallest target.

## Code

```
src/main.zig        the window, the one view, the clock
src/theme.zig       Ink: the palette, the type roles, gaps, radii, motion
src/model.zig       machines, agents, questions, options, turns
src/state.zig       what the screens read; the answers, the sheets, the link
src/kit.zig         the primitives every screen is made of
src/board.zig       Needs you · Working · To review · Idle
src/session.zig     one agent's transcript, question and composer
src/machines.zig    the machines, and what a connection found
src/settings.zig    approvals, appearance, board, about
src/shell.zig       the desktop frame: sidebar, This Mac, the remote link, a centred page
src/sheets.zig      answers, a new session, a machine, a session, connecting
src/live.zig        a connection on a worker thread, published to the frame
src/net/            SSH, the channel, herdr host's frames, the host client,
                    and host_ops.zig: this machine answering the same JSON
src/host_ref.zig    a host that answers, for testing without upstream's binary
src/probe.zig       `zig build probe -- host|exec|local …`, the transport from a shell
tools/sshd-testbed.sh  a loopback sshd (127.0.0.1:2222) for the real handshake
src/tests.zig       the state, every screen offscreen, and a real connection
```

Every file stays under 600 lines (the repository's rule; `src/net/ssh.zig`, the
largest, is 566).

## Tests

`zig build test` — 49 tests — renders each screen offscreen through
`ui.Tester` (Metal on the Mac, `-Dportable=true` for nanoui's own text and CPU
renderer) and walks the interactions: the board's bands and order, the 450 ms guard that keeps a
question from being answered by the tap that arrived with it, answering moving
an agent to Working, a slide over to Working and back, a standing grant that
needs a 0.7 s hold and takes one, a session's transcript, all five sheets, a
free-text answer, a deleted session, and the link: the connect sheet, a link no
machine answers, and — when a loopback sshd and `herdr-host-ref` are there — a
real machine whose hello and file names land on the card. Two more cover the
frames: above 900 points a sidebar exists, the page keeps room on both sides of
it and its navigation works; at 390 there is no sidebar and the board is the
app.

`zig build probe` is the same transport from a shell, without the UI:

```sh
zig build probe -- exec <host> <port> <user> <keyfile> "echo hi"
zig build probe -- host <host> <port> <user> <keyfile> "/path/to/herdr-host-ref serve"
zig build probe -- local "$HOME"      # this machine, in process, no SSH
```

## Next

1. ACP on the wire: `session/new`, `session/prompt`, permission requests, so a
   session on the board is an agent's own words.
2. The keeper's routes: `keeper.start/kill/attach`, so an agent survives a
   dropped link. (`hello` says `herdr.ok: false, why: "no herdr socket here"`
   until upstream's `herdr-host` is the binary on the machine.)
3. Files and ports: `fs.list/read/watch`, `ports.list`.
4. Several machines, reconnecting on its own, and the backlog on the board.
5. Fonts: bundle Inter and JetBrains Mono with the app and set them in
   `theme.zig`, so the type is the design's own on every platform.
