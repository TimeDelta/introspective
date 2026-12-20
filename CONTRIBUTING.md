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
- Keep health data on the device. Don't add networking, analytics or third-party SDKs that send data off the device without discussing it in an issue first.

## Pull requests
- Describe what changes for the user and how you tested it.
- CI runs on every pull request to `master`. A pull request is ready to review once CI passes.

## Releasing to TestFlight
The **Deploy to TestFlight** workflow archives the app, signs it with Xcode's automatic signing and uploads it. It signs through an App Store Connect API key, so no certificates or provisioning profiles are kept in the repository.

To set it up once:
1. In App Store Connect, open **Users and Access**, then **Integrations**, then **App Store Connect API**, and create a team key with the **Admin** role. Xcode needs that role to create the distribution certificate and profiles.
2. Download the `.p8` file. App Store Connect offers it only once.
3. In the repository's **Settings**, under **Secrets and variables**, then **Actions**, add three secrets:
   - `APP_STORE_CONNECT_KEY_ID`: the key's ID.
   - `APP_STORE_CONNECT_ISSUER_ID`: the issuer ID shown above the list of keys.
   - `APP_STORE_CONNECT_PRIVATE_KEY`: the whole contents of the `.p8` file, including its first and last lines.

To release, run the workflow from the **Actions** tab. The build number defaults to the UTC date and time, so each run is higher than the last. Turn off **upload** to check signing without sending a build. To run the same steps on a Mac, set the variables listed at the top of `scripts/deploy-testflight.sh` and run it.
