# VibroGraph

An Android tactile learning app for blind and low-vision students. VibroGraph makes labelled textbook diagrams explorable through touch, vibration and speech on ordinary smartphones.

## Development history

The initial Git history was reconstructed on 23 December 2026 from the completed project and the development milestones from 17–23 December. Both author and committer dates are retrospective milestone dates, rather than original commit creation times. Intermediate checkpoints are reconstructed source snapshots; they are not archived copies of the original daily builds.

## Student experience

- Choose a class and one or more subjects to prepare a learning pack.
- Search the full diagram catalogue by voice or text. Requested diagrams are prioritised over background pack downloads.
- Explore the original diagram. Boundaries and interiors have different vibration patterns, with pulse strength and cadence changing by part and distance from an edge.
- Pause on a part to hear its name. Double-tap to hear its description, or open the accessible Regions list.
- Reopen downloaded diagrams offline using an installed English text-to-speech voice.

The bundled preview contains a heart, plant cell and water-cycle diagram. Their class assignments and annotation masks are demonstration content pending subject-matter review. Voice search uses Android's speech recogniser and may require connectivity.

## Run locally

Requirements: Flutter **3.35.7**, Dart 3.9, JDK 17, Android SDK API 36 and NDK 27.0.12077973. Android 7.0 (API 24) or later is supported.

```sh
flutter pub get
flutter run
```

Connect a phone over USB with USB debugging enabled, or use an Android emulator. Run `flutter devices` to check detection.

Build the ARM64 APK for direct installation on most modern Android phones.

```sh
flutter build apk --release --target-platform=android-arm64 --split-per-abi
```

The APK is generated under `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`. The local release configuration defaults to the debug signing key for testing. A production signing configuration is available below.

For a Play Store distribution, use `flutter build appbundle --release` with production signing. Store publication is a separate process.

## Architecture

| Component | Responsibility |
| --- | --- |
| `lib/main.dart` | Default student app entry point |
| `lib/student_main.dart` | Student navigation, speech and learning-pack coordination |
| `lib/student/` | Catalogue models, search, preferences, download cache, published raster-mask decoding and student UI |
| `lib/explore.dart`, `lib/region_haptics.dart` | Original-image tactile exploration, accessibility and feedback |
| `lib/atomic_file.dart`, `lib/offline_voice.dart` | Shared atomic persistence and offline voice selection |
| `android/app/src/main/kotlin/` | Android platform integration, haptics, speech recognition and encrypted storage |
| `assets/student/` | Public demonstration catalogue and versioned diagram packages |
| `test/`, `android/app/src/test/` | Flutter and native cryptographic regression tests |

### Published content

An admin or subject-matter expert reviews AI-generated annotations, makes any necessary corrections and publishes immutable diagram packages. The student app consumes the catalogue over HTTPS. The separate admin publishing application, AI annotation pipeline and entitlement service are planned.

Configure a hosted catalogue with a base HTTPS URL ending in a slash.

```sh
flutter build apk --release --target-platform=android-arm64 --split-per-abi \
  --dart-define=VIBROGRAPH_CATALOG_URL=https://your-host.example/diagrams/
```

Publish each versioned diagram JSON before updating `catalog.json`. The index provides IDs, titles, subjects, grades, aliases and versioned filenames. Each diagram contains its original image, labels, descriptions and raster-mask selections encoded as sorted `[start, length]` pairs in a flattened row-major pixel grid. See the example contracts in [assets/student/](assets/student/).

The client caches the last successful index, downloads each package separately and derives tactile boundaries from raster selections. Smaller overlapping selections take priority. A stale index may omit newly published diagrams.

### Offline asset protection

Downloaded catalogue and diagram packages are stored as authenticated AES-256-GCM ciphertext in Android app-private internal storage. Each write generates a fresh 256-bit content key and GCM nonces. Android Keystore holds the installation-specific wrapping key. The filename is authenticated, decryption happens in memory, and backup and device-transfer rules exclude the diagram directory.

Previous plaintext student downloads are migrated atomically. Encryption failure does not write a new plaintext cache. Hardware-backed key protection depends on device support. Rooted devices can still capture decoded content or invoke the app's decryption routines. The bundled demonstration assets are public and extractable from the APK. A production subscription system will need server-side entitlements, device attestation and expiring offline licenses.

## Tests

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --release --target-platform=android-arm64 --split-per-abi
cd android
./gradlew :app:testReleaseUnitTest
```

Use `gradlew.bat` on Windows. The build prepares Flutter's Android configuration for Gradle.

For hardware acceptance testing, verify TalkBack navigation, diagram tracing, spoken names and double-tap descriptions, variable vibrations, and reopening a downloaded diagram in airplane mode. Test with blind or low-vision users and devices with different vibration motors.

## GitHub CI/CD

| Workflow | Trigger | Outcome |
| --- | --- | --- |
| [test.yml](.github/workflows/test.yml) | PR opened, updated, reopened or marked ready | Formatting, static analysis, Flutter tests, native tests and preview APK |
| [release.yml](.github/workflows/release.yml) | Developer manually runs Release on the default branch | Create a version tag and automatically bump the development version |
| [publish.yml](.github/workflows/publish.yml) | Developer manually supplies an existing version | Test and build the tagged code, then publish a signed stable GitHub Release for Obtainium |

Set the optional repository Actions variable `VIBROGRAPH_CATALOG_URL` to a hosted catalogue URL when published content is available. An empty value uses the bundled demo catalogue.

The Test workflow's `checks` job can be required by branch protection. Preview builds use a runner-generated debug signing key and are downloadable from the workflow's **VibroGraph-Preview** artifact. Installing a preview signed by a different key can require uninstalling an existing copy, which clears local data.

### Push a new repository

Create an empty repository on GitHub first, then run from this project directory.

```sh
git init -b main
git add .
git commit -m "Initial VibroGraph student app"
git remote add origin https://github.com/YOUR-ACCOUNT/YOUR-REPOSITORY.git
git push -u origin main
```

The ignore rules keep local APKs, build caches, SDK paths, credentials and signing keys out of the repository. The Gradle wrapper, Flutter lockfile, source, demo assets and tests are tracked.

### Configure production signing

Use a stable private Android signing key so users can install updates over previous production releases. Create one locally and keep a secure backup.

```sh
keytool -genkeypair -v -keystore vibrograph-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias vibrograph
```

In the GitHub repository, open **Settings → Secrets and variables → Actions → New repository secret** and add the following.

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Base64-encoded contents of the private JKS file |
| `ANDROID_STORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | Signing key alias, such as `vibrograph` |
| `ANDROID_KEY_PASSWORD` | Signing key password |

On PowerShell, locally obtain the encoded keystore with `[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path 'vibrograph-release.jks')))` and enter that value directly as the repository secret. Do not commit it or the keystore. For signing locally, Gradle reads the environment variables `VIBROGRAPH_KEYSTORE_PATH`, `VIBROGRAPH_STORE_PASSWORD`, `VIBROGRAPH_KEY_ALIAS` and `VIBROGRAPH_KEY_PASSWORD`.

### Version management

`pubspec.yaml` is the single source of truth for the app version. Flutter converts `version: 1.5.0+10` into Android versionName `1.5.0` and a build-derived versionCode.

Open **Actions > Release > Run workflow** on the default branch. The workflow reads the version from the current commit and creates its corresponding GitHub tag. For example, `1.5.0+10` creates `v1.5.0`. It then increments the patch and build numbers to `1.5.1+11` and commits the bump. A tag is a snapshot of the versioned source. Students receive updates only when that tag has been published as a stable GitHub Release.

If direct commits to the default branch are blocked, the workflow creates a version-bump PR instead. Enable **Settings > Actions > General > Allow GitHub Actions to create and approve pull requests** for this fallback, and approve its CI run if GitHub requests approval. Merge the bump PR before creating the next tag. A repeat run can recover a tag whose version bump did not finish. To plan a major or minor version, edit `pubspec.yaml` intentionally in a PR while keeping the build number increasing.

### Publish an approved version

Once a version is ready for distribution, open **Actions > Publish > Run workflow** on the default branch. Enter an existing version such as `1.5.0` or `v1.5.0`.

The workflow checks out the exact tagged commit, verifies its version and runs Flutter and native encryption tests. It builds a production-signed ARM64 APK, verifies the signature and Android package identity, checks that the signing certificate matches and the version code increases relative to the previous stable release, then publishes the GitHub Release with `VibroGraph-arm64.apk` and `SHA256SUMS.txt`.

Signing secrets are needed only for Publish. The workflow retries incomplete draft publications and leaves completed releases intact. A published release becomes available to users through Obtainium; intervening tags never appear as installable app releases.

### Install and receive updates through Obtainium

[Obtainium](https://github.com/ImranR98/Obtainium) is an open-source Android app updater that installs apps directly from GitHub Releases and checks for new versions.

1. Install Obtainium from its [official releases page](https://github.com/ImranR98/Obtainium/releases/latest).
2. Open Obtainium and select **Add App**.
3. Enter the VibroGraph repository URL, `https://github.com/RaviRam-Gummuluri/vibrograph`.
4. Leave prereleases disabled, add the app and select Install.
5. Enable notifications and update checking in Obtainium to receive notices when a new approved release is available. Android may ask for installation permission or confirmation.

The repository must be accessible to students, and the first stable signed release must exist before adding VibroGraph. The APK targets ARM64 Android phones. Keep the application ID and production signing key consistent across releases. Existing hackathon installations use the debug signing key, so installing the first production-signed build requires a one-time reinstall. Subsequent production updates preserve local app data.

## Experimental authoring prototype

The older scan/upload/PDF and local OCR prototype is retained under `lib/authoring_main.dart` for research and regression coverage. It is separate from the student app's default entry point.

```sh
flutter run --target lib/authoring_main.dart
```

The optional LiteRT vision prototype uses a separate application ID and requires Android 8.0 or later. It downloads its vision model on demand. To build it on PowerShell:

```powershell
$env:VIBROGRAPH_VISION = 'true'
flutter build apk --release --target lib/authoring_main.dart --target-platform=android-arm64 --dart-define=VIBROGRAPH_VISION=true
Remove-Item Env:VIBROGRAPH_VISION
```

The production student application uses reviewed published annotations and does not require the experimental local vision runtime.
