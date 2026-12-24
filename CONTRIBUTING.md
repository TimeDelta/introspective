# Contributing to Introspective

Thanks for helping. This file covers the steps that most changes need. The
[README](README.md#getting-started-with-contributing) has the details.

## Before you start
- Open an issue first for anything larger than a small fix, so the approach can be agreed before you write it.
- The app needs iOS 18 or later and the current Xcode release.
- Install [SwiftFormat](https://github.com/nicklockwood/SwiftFormat#how-do-i-install-it). A build phase formats non-test code with it.
- Set up the [pre-commit hook](README.md#setting-up-git-pre-commit-hook-optional-for-build-but-needed-to-contribute).
- Open `Introspective.xcworkspace`, not the project file. Xcode fetches the Swift packages the first time.

## Making a change
- Branch from `master` and keep each pull request to one change.
- Add or update tests for the behavior you change. The README's [Tests](README.md#tests) section explains the unit, functional and UI test types.
- If you add a method to a protocol that tests inject, add it to that protocol's fake in `IntrospectiveTests/Fakes`.
- Write new text that people read in the app target as `String(localized: "...")`, or in SwiftUI as a string literal, so Xcode adds it to `Introspective/Localizable.xcstrings` when you build. Leave accessibility identifiers and other strings that tests match on as plain strings.
- Keep health data on the device. Don't add networking, analytics or third-party SDKs that send data off the device without discussing it in an issue first.

## Pull requests
- Describe what changes for the user and how you tested it.
- CI runs on every pull request to `master`. A pull request is ready to review once CI passes.
