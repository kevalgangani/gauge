# Releasing Gauge

Releases are built by `.github/workflows/release.yml` when a `v*` tag is pushed. Each
release has two assets:

- `Gauge-X.Y.Z.dmg`: the app and the `.dmg`, signed with the Developer ID of WEED POS LLC
  (team `U74WVVWG6K`), notarized by Apple, with the notarization ticket stapled.
- `appcast.xml`: the Sparkle feed. The feed and the `.dmg` are both signed with the
  project's EdDSA (Ed25519) key.

The workflow has two jobs. `build` checks out without saving credentials, builds, signs
and uploads the files with a read-only token; only it sees the signing secrets, each
only in the steps that use it. `publish`
holds the only write token and just runs `gh release create`. Actions are pinned to
commit SHAs.

## 1. One-time setup

Do these once, before the first release. The workflow refuses to run until they are done.

1. **Make a signing key.** Download `Sparkle-2.10.1.tar.xz` from
   [Sparkle's releases](https://github.com/sparkle-project/Sparkle/releases/tag/2.10.1)
   and run `bin/generate_keys`. It stores the private key in your login Keychain and
   prints the public key.
2. **Give the private key to GitHub Actions**, without leaving a copy on disk:

   ```sh
   bin/generate_keys -x private.key
   gh secret set SPARKLE_ED_PRIVATE_KEY < private.key
   rm -P private.key
   ```

3. **Put the public key in the app.** Paste it into `SUPublicEDKey` in
   `App/Gauge/Info.plist`, replacing `REPLACE_WITH_SPARKLE_PUBLIC_ED_KEY`.
4. **Replace `OWNER`** with the GitHub account that hosts the repository in:
   - `UpdateConfiguration.feedURLString` (`App/Gauge/Updates/UpdateConfiguration.swift`),
   - `PRODUCT_BUNDLE_IDENTIFIER` (both configurations of the `Gauge` and `GaugeTests`
     targets in `App/Gauge.xcodeproj`),
   - `AboutPane.sourceURL` (`App/Gauge/AboutPane.swift`).

5. **Give the Developer ID certificate and notarization key to GitHub Actions.** See
   [section 6](#6-developer-id-and-notarization).

Until steps 3 and 4 are done, a build never starts Sparkle: it makes no update requests,
and Settings → About says "Updates aren't set up in this build."

## Before the first public release

Work through this list once, after the one-time setup above and before pushing the first
`v*` tag.

- [ ] **Signing key.** Steps 1–3 above are done: the EdDSA key pair exists, the private key
      is in the login Keychain and backed up (section 3), `SPARKLE_ED_PRIVATE_KEY` is set,
      `private.key` was removed with `rm -P`, and `SUPublicEDKey` holds the public key.
- [ ] **OWNER replaced** everywhere listed in step 4, and
      `grep -rn OWNER App .github docs README.md` shows nothing left that should change.
- [ ] **Protect `v*` tags.** Add a tag ruleset (Settings → Rules → Rulesets) for `v*` that
      allows only maintainers to create, update or delete matching tags, since pushing one
      publishes a release.
- [ ] **Add a `release` environment with a required reviewer.** Create it under
      Settings → Environments, add at least one required reviewer, move the
      `SPARKLE_ED_PRIVATE_KEY` secret from the repository into that environment, and add
      `environment: release` to the `build` job in `release.yml` (the only job that uses the
      secret). A release then waits for a maintainer's approval before the key is exposed.
- [ ] **Actions pinned.** Every `uses:` in `.github/workflows/` points at a commit SHA with
      its version in a comment (`ci.yml` and `release.yml` both pin `actions/checkout` to
      `3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1`).
- [ ] **macOS 14 and 15 pass.** Install a Release build in a macOS 14 (Sonoma) VM and a
      macOS 15 (Sequoia) VM. Open every dropdown and every Settings page, try each menu bar
      style, and check the °C/°F switch. Hardware-only items (sensors, battery) will be
      unavailable in a VM; check that they stay hidden and nothing crashes.
- [ ] **VoiceOver on screen.** With VoiceOver on, move through every menu bar item (title
      and live value), every dropdown (title bar, sections, charts, rows that open) and every Settings
      page, and check that each control is announced with a sensible label.
- [ ] **Disabled dimming.** Check that disabled controls look dimmed and can't be changed:
      the two Updates controls on the About page in an unconfigured build, an
      item's warning threshold slider while its warning is off, and graphs in a dropdown
      while their data is unavailable.
- [ ] **Location prompt.** On a Mac that has never granted Gauge Location access, turn on
      Network → "Show Wi-Fi network name". macOS must show the Location prompt with the
      `NSLocationUsageDescription` text, the network name must appear once allowed, and
      nothing must prompt while the setting is off.

## 2. Making a release

1. **Translate what is missing.** Lint only warns about a text without a translation, or
   one made from English that has changed since; the release workflow fails on both. This
   lists them, and [CONTRIBUTING.md](../CONTRIBUTING.md#texts-and-translations) says how to
   fill them in:

   ```sh
   python3 scripts/check-translations.py --complete
   ```

2. **Look at the pictures** in the README and on the website. If the app looks different
   now, draw them again: `python3 scripts/draw-docs-pictures.py --scratch DIR`.
3. Move the `[Unreleased]` entries in `CHANGELOG.md` under the new version, with its date,
   and commit. Have this commit in the same push to `main` as the changes themselves: every
   push that touches the README, the changelog or `site/` publishes the website at once, and
   the website offers the newest version the changelog names.
4. Tag and push, right after it:

   ```sh
   git tag vX.Y.Z && git push --tags
   ```

Push one tag at a time and let its release finish first. Releases run one at a time, and
GitHub keeps only the newest waiting run, so tags pushed together can be skipped or get
build numbers out of order.

A tag with a suffix (`v1.2.0-beta.1`) is published like any other release: a normal
GitHub release marked "latest", so everyone on the update feed is offered it. Don't mark a
release as a prerelease on GitHub: "latest" skips prereleases, so the feed would keep
serving the release before it (and return 404 if there is none). Gauge has one update
channel; a separate beta channel would need its own feed.

The workflow sets `CFBundleShortVersionString` from the tag and `CFBundleVersion` from
`github.run_number`. Sparkle compares `CFBundleVersion`.

**Never rename or recreate `release.yml`.** `github.run_number` restarts at 1 for a new
workflow file, and Sparkle would then treat every later release as older than the
installed one.

### The installer window

The `.dmg` opens in a Finder window that says "Drag Gauge to Applications", with the Gauge
icon, an arrow and the Applications folder. Its files are in `scripts/dmg/`:

- `background.png` and `background@2x.png`: the picture behind the icons. They are drawn
  by `make-background.swift`; after changing the design run
  `swift scripts/dmg/make-background.swift` from the repository root and commit both.
- `settings.py`: window size, icon size and positions, for
  [dmgbuild](https://github.com/dmgbuild/dmgbuild), which writes the window's `.DS_Store`
  without scripting Finder. The icon positions must match the arrow in the picture.
- `requirements.txt`: dmgbuild and its dependencies, pinned by hash.

To try it locally (Python 3.11 or later):

```sh
python3 -m venv /tmp/dmgbuild
/tmp/dmgbuild/bin/pip install --only-binary=:all: --require-hashes -r scripts/dmg/requirements.txt
/tmp/dmgbuild/bin/dmgbuild -s scripts/dmg/settings.py -D app=path/to/Gauge.app Gauge /tmp/Gauge.dmg
```

Finder colours the two icon names from the Mac's Light or Dark setting, not from the picture,
so in Dark mode they are white on the light background. Everything else is in the picture.

## 3. The signing key

- The private key never enters the repository. It lives in your Keychain and in the
  `SPARKLE_ED_PRIVATE_KEY` secret only.
- **Back up the Keychain item** (`generate_keys -x` to an encrypted backup). If the key is
  lost, existing installs can never be updated again: they accept only updates signed by
  the key whose public half they ship with.
- If the key leaks, generate a new one and publish a release signed with the old key that
  carries the new public key, then rotate the secret.

## 4. The update feed

The app reads `https://github.com/kevalgangani/gauge/releases/latest/download/appcast.xml`. GitHub
redirects `releases/latest/download/` to the newest non-prerelease, so each release only
uploads its own `appcast.xml`, which lists that release alone.

Info.plist sets `SURequireSignedFeed`, so Sparkle rejects an appcast without a valid
signature, and `SUVerifyUpdateBeforeExtraction`, so it checks the archive's signature
before unpacking it. It does not set `SUFeedURL` (the feed is
`UpdateConfiguration.feedURLString`, in one place), `SUEnableAutomaticChecks` (Sparkle asks
for consent on the second launch) or `SUEnableSystemProfiling` (a check sends nothing beyond
the appcast request).

## 5. Library validation

Release builds keep library validation on: `scripts/release/sign-app.sh` signs the app with
`scripts/release/Gauge.entitlements`, which leaves out
`com.apple.security.cs.disable-library-validation`. The app and the embedded
`Sparkle.framework` are signed by the same team, so the framework loads.

`App/Gauge/Gauge.entitlements` still sets that entitlement, for local builds only: Xcode
signs those ad-hoc ("Sign to Run Locally"), so neither the app nor Sparkle has a Team ID,
and library validation would refuse to load the framework ("mapping process and mapped
file (non-platform) have different Team IDs"). Keep the other keys of the two files in
step.

The workflow's smoke launch (step "Check the bundle") runs the Developer ID signed app, so
it fails the release if Sparkle stops loading.

## 6. Developer ID and notarization

Releases are signed with the Developer ID Application certificate of **WEED POS LLC**
(team `U74WVVWG6K`), and the `.dmg` is notarized with an App Store Connect API key of that
team. macOS shows "WEED POS LLC" to users as Gauge's developer. The identity and team are
set in `release.yml` (`SIGNING_IDENTITY`, `TEAM_ID`); change both to sign with another
account.

The `build` job, after building:

1. **Signing keychain.** Imports the certificate into a temporary keychain with a random
   password. The keychain is deleted when the job ends, even when it fails.
2. **Sign.** `scripts/release/sign-app.sh` signs Sparkle's helpers, the framework, the
   embedded libraries and then the app, with the hardened runtime and a secure timestamp,
   and fails if any Mach-O file in the bundle isn't signed by the team.
3. **Notarize**, after the `.dmg` is built. `scripts/release/notarize-dmg.sh` signs the
   `.dmg`, submits it to Apple, waits (up to 30 minutes), staples the ticket and checks
   the `.dmg` with Gatekeeper. If Apple rejects it, Apple's log is printed in the job.
4. **Appcast.** Sparkle signs the stapled `.dmg`.

### Secrets

Set these repository secrets (Settings → Secrets and variables → Actions, or `gh secret
set`). The workflow refuses to run until the first four are set.

| Secret | What |
|---|---|
| `DEVELOPER_ID_P12` | The Developer ID Application certificate and its private key, exported from Keychain Access as a `.p12`, base64-encoded |
| `DEVELOPER_ID_P12_PASSWORD` | The `.p12`'s password. It must not be empty: if the export has none, re-wrap it with one (see below) |
| `NOTARY_API_KEY` | The App Store Connect API key: the contents of its `AuthKey_<KEY_ID>.p8` file |
| `NOTARY_API_KEY_ID` | That key's ID (`YZ0P06HLWKCE`, an individual key) |
| `NOTARY_API_ISSUER_ID` | Only for a team key: the issuer ID shown above Team Keys in App Store Connect (Users and Access → Integrations). Leave it unset for an individual key; with one, Apple answers "401 Unauthenticated" |

To export the certificate: in Keychain Access, under **login → My Certificates**, select
"Developer ID Application: WEED POS LLC (U74WVVWG6K)", choose **File → Export Items…**,
save as `.p12` with a strong password, then:

```sh
base64 -i DeveloperID.p12 | gh secret set DEVELOPER_ID_P12
gh secret set DEVELOPER_ID_P12_PASSWORD
rm -P DeveloperID.p12
```

If the `.p12` was exported without a password, re-wrap it with a random one instead (the
password goes only to GitHub):

```sh
export P12_PASSWORD="$(openssl rand -base64 32)"
PEM="$(mktemp)"   # openssl reads its input twice, so not a pipe
(umask 077 && openssl pkcs12 -in DeveloperID.p12 -passin pass: -nodes -out "$PEM")
openssl pkcs12 -export -in "$PEM" -passout env:P12_PASSWORD -out wrapped.p12
rm -P "$PEM"
base64 -i wrapped.p12 | gh secret set DEVELOPER_ID_P12
printf %s "$P12_PASSWORD" | gh secret set DEVELOPER_ID_P12_PASSWORD
rm -P wrapped.p12
```

### Trying it locally

With the certificate in your login keychain and a notarytool profile saved once with
`xcrun notarytool store-credentials`:

```sh
scripts/release/sign-app.sh path/to/Gauge.app \
  "Developer ID Application: WEED POS LLC (U74WVVWG6K)" U74WVVWG6K
NOTARY_KEYCHAIN_PROFILE=<profile> scripts/release/notarize-dmg.sh path/to/Gauge.dmg \
  "Developer ID Application: WEED POS LLC (U74WVVWG6K)"
```

### Updating from an unsigned release

Sparkle accepts the change of code signature because every update is also checked with
the EdDSA key, which stays the same. macOS treats the signed app as a new identity, so
someone updating from 1.0.0-beta.2 or earlier may be asked for Location access again, and
macOS may say that WEED POS LLC added a login item if Launch at Login is on.
