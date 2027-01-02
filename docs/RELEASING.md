# Releasing Mangle

Mangle ships in two places: the Mac App Store, and a notarized `Mangle.dmg` on GitHub Releases.
Pushing a `v*` tag builds the dmg and drafts the release (`.github/workflows/release.yml`). The
App Store build is still archived and uploaded from Xcode.

## Once: the secrets

The tag build signs with your Developer ID and notarizes with an App Store Connect API key. It
reads them from the repo's Actions secrets (Settings → Secrets and variables → Actions). They are
the same as pockagent's, so the same certificate and key work:

| Secret                     | What                                                                  |
| -------------------------- | --------------------------------------------------------------------- |
| `MAC_CERTIFICATE_P12`      | The Developer ID Application certificate with its private key, base64 |
| `MAC_CERTIFICATE_PASSWORD` | The password the .p12 was exported with                               |
| `APPLE_API_KEY_P8`         | The API key's .p8 file, as text                                       |
| `APPLE_API_KEY_ID`         | Its Key ID (App Store Connect → Users and Access → Integrations)      |
| `APPLE_API_ISSUER`         | Its Issuer ID, on the same page                                       |

To export the certificate: in Keychain Access, under My Certificates, right-click
"Developer ID Application: …", Export, save as a .p12 with a password. Then:

```sh
base64 -i DeveloperID.p12 | gh secret set MAC_CERTIFICATE_P12
gh secret set MAC_CERTIFICATE_PASSWORD
gh secret set APPLE_API_KEY_P8 < AuthKey_XXXXXXXXXX.p8
gh secret set APPLE_API_KEY_ID
gh secret set APPLE_API_ISSUER
```

Delete the .p12 afterwards. The certificate stays in your Keychain.

## Each release

1. **Bump the version** on a branch: `MARKETING_VERSION` (the version people see, like 1.8.0) and
   `CURRENT_PROJECT_VERSION` (the build number, one higher than the last) in
   `Mangle.xcodeproj/project.pbxproj`, for both Debug and Release. In `CHANGELOG.md`, change the
   "not released yet" heading to the version and today's date. Open a pull request and merge it.

2. **Tag it** from main:

   ```sh
   git fetch origin
   git tag v1.8.0 origin/main
   git push origin v1.8.0
   ```

   The Release workflow checks that the tag matches `MARKETING_VERSION`, then runs
   `scripts/release.sh`. That archives the app, signs it with your Developer ID, notarizes and
   staples the app and the dmg, and the workflow makes a **draft** release with `Mangle.dmg` and
   notes generated from the pull requests merged since the last release. It takes about 10 minutes.

3. **Try it and publish.** Open the draft under Releases, download the dmg, open it, and run the
   app. If it's right, replace the generated notes with the version's section from
   `CHANGELOG.md` (the generated list of pull requests can stay underneath), and Publish. Use the
   same text for the App Store's What's New. The dmg's name has no version, so
   <https://github.com/liamo94/mangle/releases/latest/download/Mangle.dmg> always links to the
   newest one.

If the workflow fails, fix it on main, delete the tag (`git push origin :v1.8.0` and
`git tag -d v1.8.0`), and tag again.

## Building the dmg on your Mac

```sh
NOTARIZE=0 scripts/release.sh
```

That builds and signs `build/release/Mangle.dmg` with the Developer ID certificate in your
Keychain, without notarizing it. To notarize too, leave out `NOTARIZE=0` and set `APPLE_API_KEY`
(the .p8's path), `APPLE_API_KEY_ID` and `APPLE_API_ISSUER`.
