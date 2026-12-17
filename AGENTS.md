# AGENTS.md

Guidance for AI coding agents working on PlayLoader.

## What this is

PlayLoader is a Swift Playgrounds app that installs SideStore on an iPad without a computer. It checks the WireGuard connection, pairs with the device, signs in to an Apple ID, signs the app and installs it, all on the device.

## Swift Playgrounds rules

The app has to build inside Swift Playgrounds, so:

- Only Swift. No C, C++, Objective-C, Rust, C headers or prebuilt binaries
- Every dependency must also be pure Swift
- Pin dependencies with `exact:` or `revision:`, never version ranges
- Keep the minimum at iOS 17.4 unless the maintainers decide otherwise
- `Package.swift` uses `AppleProductTypes`, so don't turn it into a plain library package
- `swift build` won't work because `AppleProductTypes` only exists in Swift Playgrounds and Xcode. Use `xcodebuild` instead

## Layout

| Folder | What's in it |
| --- | --- |
| `Sources/App` | App entry, root view, theme and shared components |
| `Sources/Connection` | Step 2: PlayProxy and the WireGuard tunnel check |
| `Sources/Pairing` | Step 3: on-device pairing and the pairing file |
| `Sources/Account` | Step 4: Apple ID sign-in, 2FA and anisette servers |
| `Sources/Install` | Step 5: downloading, signing and installing apps |
| `scripts/package_swiftpm.py` | Builds `PlayLoader.swiftpm.zip` for releases |

## Dependencies

- [swift-rsd](https://github.com/IntelRyzenYT/swift-rsd) for remote pairing, the device tunnel, AFC, installation proxy and house arrest
- [PlayProxy](https://github.com/PlayLoader/PlayProxy) for the WireGuard loopback
- [StosSign](https://github.com/stossy11/StosSign) for Apple ID sign-in, anisette, Apple's developer services and code signing
- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) for unpacking IPAs

## Building

There are no tests. To check that it compiles:

```sh
xcodebuild -scheme PlayLoader -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO build
```

Real testing happens on a device in Swift Playgrounds. Don't install builds on devices yourself.

## Code style

- Match the existing SwiftUI style and use the components in `Sources/App/Theme.swift`
- Keep the UI flat and native, with no glow or gradients

## UI text

- Keep wizard text short and plain
- Don't reword existing user-facing text without asking the maintainers
- Point out any new user-facing text in your PR

## Logging

- Log what PlayLoader is doing with `Log.add(message, category)`, so the logs in Advanced are useful for debugging
- Never log the Apple ID, password, verification codes, UDID, team ID or device name

## Using AI

- Code can be written with AI, but you must fully understand all of it and be able to explain it
- Everything else must be written by a human, including PR titles, PR descriptions, issues and conversations with the maintainers
- Maintainers must be able to see when something was written by AI. If an AI agent wrote or changed code in a commit, add a `Co-Authored-By:` trailer naming the model, for example `Co-Authored-By: <model name and version> <email>`

## Commits and pull requests

- Commit messages are `type: subject`, short and lowercase, for example `fix: package a swiftpm folder instead of a zip`
- Types are `feat`, `fix`, `docs`, `style`, `refactor`, `test` and `chore`
- PR titles and bodies use normal capitalization and a short bullet list
- Fill in the PR template

## Releases

- `displayVersion` in `Package.swift` must match the release tag without the `v`, for example `0.2.0` for `v0.2.0`. The update check compares the two
- Release `PlayLoader.swiftpm.zip` from `scripts/package_swiftpm.py`, which contains a `PlayLoader.swiftpm` folder

## License

PlayLoader is AGPL-3.0. Don't copy code from other projects unless their license allows it, and never from unlicensed projects such as AltSign.
