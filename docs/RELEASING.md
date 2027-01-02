# Releasing Mangle

Mangle ships in two places: the Mac App Store, and a notarized `Mangle.dmg` on GitHub Releases.
Pushing a `v*` tag builds the dmg and drafts the release (`.github/workflows/release.yml`). The
App Store build is still archived and uploaded from Xcode, from the **Mangle** scheme.

The dmg is built from the **Mangle Direct** target, which adds [Sparkle](https://sparkle-project.org)
to update itself. Installed copies check
<https://github.com/liamo94/mangle/releases/latest/download/appcast.xml> once a day. The release
workflow writes that `appcast.xml` and attaches it to the draft, so publishing the release is what
offers the update. Never archive Mangle Direct for the App Store: Apple rejects apps with their own
updater.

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
| `SPARKLE_ED_PRIVATE_KEY`   | The EdDSA key updates are signed with, as `generate_keys -x` exports it |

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

### The update key

Sparkle only installs an update signed with the private key whose public half is `SUPublicEDKey`
in `Direct/Info.plist`. The key is in your login Keychain (made with Sparkle's `generate_keys
--account mangle`) and in the `SPARKLE_ED_PRIVATE_KEY` secret. GitHub can't give a secret back, so
**keep a copy somewhere safe**, like your password manager: without the key, installed copies can
never be updated again, and everyone would have to download the next version by hand.

Sparkle's tools come with its Swift package. After a build, they're in
`build/packages/artifacts/sparkle/Sparkle/bin`. To export the key for safekeeping:

```sh
build/packages/artifacts/sparkle/Sparkle/bin/generate_keys --account mangle -x mangle-sparkle.key
```

To restore it, into the secret or another Mac's Keychain:

```sh
gh secret set SPARKLE_ED_PRIVATE_KEY < mangle-sparkle.key
build/packages/artifacts/sparkle/Sparkle/bin/generate_keys --account mangle -f mangle-sparkle.key
```

## Each release

1. **Bump the version** on a branch: `MARKETING_VERSION` (the version people see, like 1.8.0) and
   `CURRENT_PROJECT_VERSION` (the build number, one higher than the last) in
   `Mangle.xcodeproj/project.pbxproj`, for both Debug and Release (they're set on the project, so
   both targets get them). In `CHANGELOG.md`, change the
   "not released yet" heading to the version and today's date. Open a pull request and merge it.

2. **Tag it** from main:

   ```sh
   git fetch origin
   git tag v1.8.0 origin/main
   git push origin v1.8.0
   ```

   The Release workflow checks that the tag matches `MARKETING_VERSION`, then runs
   `scripts/release.sh`. That archives Mangle Direct, signs it with your Developer ID, notarizes
   and staples the app and the dmg, and writes a signed `appcast.xml` that offers the dmg as an
   update. The workflow makes a **draft** release with both files and notes generated from the
   pull requests merged since the last release. It takes about 10 minutes.

3. **Try it and publish.** Open the draft under Releases, download the dmg, open it, and run the
   app. If it's right, replace the generated notes with the version's section from
   `CHANGELOG.md` (the generated list of pull requests can stay underneath), and Publish. Use the
   same text for the App Store's What's New. The dmg's name has no version, so
   <https://github.com/liamo94/mangle/releases/latest/download/Mangle.dmg> always links to the
   newest one. Publishing also offers the update to installed copies, within a day. Don't
   replace the dmg on a published release: the appcast holds its signature and size, and an
   update to a different file fails.

If the workflow fails, fix it on main, delete the tag (`git push origin :v1.8.0` and
`git tag -d v1.8.0`), and tag again.

## Building the dmg on your Mac

```sh
NOTARIZE=0 scripts/release.sh
```

That builds and signs `build/release/Mangle.dmg` and `build/release/appcast.xml` with the
Developer ID certificate and the update key in your Keychain, without notarizing them. To notarize too, leave out `NOTARIZE=0` and set `APPLE_API_KEY`
(the .p8's path), `APPLE_API_KEY_ID` and `APPLE_API_ISSUER`.
