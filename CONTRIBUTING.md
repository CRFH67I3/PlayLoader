# Contributing to PlayLoader

Thank you for wanting to help with PlayLoader! Every bug report, idea and pull request helps more people install SideStore without a computer.

## Reporting bugs and requesting features

- Search the [existing issues](https://github.com/PlayLoader/PlayLoader/issues) first
- Use the bug report or feature request form when you open an issue
- For bugs, include your device, iPadOS version and the logs from **Advanced** (or the file in `Logs` in the Files app)
- Check your logs before sharing them and remove anything you don't want to be public
- Security issues go through the [security policy](SECURITY.md), not public issues

You can also ask questions on our [Discord](https://discord.gg/aw22kGBmmC).

## Building

PlayLoader is a Swift Playgrounds app, so everything has to be pure Swift. No C, C++, Objective-C, Rust, C headers or prebuilt binaries, including in dependencies.

- Open `PlayLoader.swiftpm` in Swift Playgrounds on iPad or in Xcode on a Mac
- `swift build` won't work, because `Package.swift` uses `AppleProductTypes`
- To check that it compiles from the command line:

```sh
xcodebuild -scheme PlayLoader -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO build
```

There are no automated tests, so test your change on a device in Swift Playgrounds before opening a pull request.

## Pull requests

- Keep each pull request to one change
- Fill in the pull request template, including how you tested it
- Match the existing code style and use the components in `Sources/App/Theme.swift`
- Keep the UI flat and native, and keep wizard text short and plain
- Point out any new or changed text that users will see
- Add `Log.add` lines for new steps, but never log Apple ID details, passwords, codes, UDIDs, team IDs or device names
- Pin new dependencies with `exact:` or `revision:`

Commit messages use `type: subject` in lowercase, for example `fix: package a swiftpm folder instead of a zip`. The types are `feat`, `fix`, `docs`, `style`, `refactor`, `test` and `chore`.

## Using AI

- You can use AI to write code, but you must fully understand all of it and be able to explain it
- Everything else must be written by you, including pull request descriptions, issues and replies to the maintainers
- If AI wrote or changed code in a commit, add a `Co-Authored-By:` trailer naming the model

## License

PlayLoader is licensed under AGPL-3.0, and your contributions will be too. Only add code from other projects if their license allows it, and never from projects with no license.

By taking part, you agree to follow our [Code of Conduct](CODE_OF_CONDUCT.md).
