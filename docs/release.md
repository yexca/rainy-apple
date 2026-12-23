# Releases

A release is a tag on `main`, such as `v1.2.3`, and a page on GitHub with the
app for iPhone and iPad.

## What Is in It

| File | Holds |
| --- | --- |
| `Rainy-<version>-iOS-unsigned.ipa` | The app without a signature. A sideloading tool signs it with the listener's own Apple account. |
| `SHA256SUMS.txt` | The checksum of the app |

There is no Mac app. Signing in stores the session in the Keychain that works as
on iOS, and only an app signed by a team can use that one
([What the App Brings](architecture.md#what-the-app-brings)). Without a team's
certificate, a Mac app has to be built [from the source](app.md#project-settings).

## Publishing

1. Set `MARKETING_VERSION` in `Config/Base.xcconfig`. It is the only place that
   names the version.
2. Write the release note, `docs/history/<tag>.md`. It becomes the text of the
   release and starts without a heading, because the release has a title.
3. Commit and push both to `main`, and wait until
   [CI](testing.md#continuous-integration) has passed for that commit.
4. Push the tag.

The workflow `Release` does the rest:

1. **Verify the tag** stops unless the tag is the version, has a note, is on
   `main`, and CI has passed for its commit.
2. **Build the files** runs `Tools/package-release.sh`, which also checks the
   version, the bundle identifier, and that nothing signed the app.
3. **Publish** attaches the files to a draft and then publishes it, so nobody
   sees a release without them.

When CI was not done yet, run the failed jobs again once it is. Another run for
the same tag replaces the files and the text of the release.

## Trying It

Started by hand from the Actions page, the workflow only builds the files and
keeps them for a week. It needs no tag and publishes nothing. On a Mac,
`bash Tools/package-release.sh` builds them into `build/release`.
