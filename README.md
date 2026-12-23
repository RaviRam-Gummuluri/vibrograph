# VibroGraph

**Making textbook diagrams accessible through touch, vibration and speech.**

VibroGraph is an Android accessibility application developed for **Problem Statement 2** of the [AnitaB.org India GHCI 27 Hackathon](https://mycareernet.co/mycareernet/contests/AnitaB-org-India-GHCI-27-Hackathon-Human-Cen-324). It helps blind and low-vision students learn from visual educational material using an ordinary smartphone.

[Download the latest release](https://github.com/RaviRam-Gummuluri/vibrograph/releases/latest) · [Report an issue](https://github.com/RaviRam-Gummuluri/vibrograph/issues)

## Problem Statement 2

Many school subjects rely on diagrams, including human anatomy, plant cells and scientific processes. A student who cannot see a diagram may be able to hear its labels through a screen reader, but still struggle to understand the shapes, boundaries and spatial relationships between its parts. Tactile graphics and specialist hardware can be difficult to obtain.

VibroGraph uses a phone's touchscreen, vibration motor and speech capabilities to turn a labelled diagram into an interactive learning experience.

## What VibroGraph does

- **Personalised learning packs.** Students select a class and subjects to download relevant diagrams.
- **Voice and text search.** Students can ask for a diagram, such as the human heart, and prioritise its download.
- **Tactile exploration.** Moving a finger across the original diagram produces different vibrations for boundaries and interiors. Pulse strength and cadence vary by region and distance from its edge.
- **Spoken explanations.** Pausing on a part announces its name. Double-tapping reads its description. An accessible region list offers another way to explore.
- **Offline learning.** Downloaded diagrams remain available without internet access, using an installed English text-to-speech voice.

The demonstration catalogue contains the human heart, plant cell and water cycle. Its annotations and class assignments require subject-matter review before use in a formal curriculum. Voice search uses Android's speech recogniser and may require connectivity.

## Install on Android

Download the ARM64 APK from [GitHub Releases](https://github.com/RaviRam-Gummuluri/vibrograph/releases/latest).

For update notifications, use [Obtainium](https://github.com/ImranR98/Obtainium), an open-source Android app updater.

1. Install Obtainium from its [official releases page](https://github.com/ImranR98/Obtainium/releases/latest).
2. Open it and select **Add App**.
3. Enter `https://github.com/RaviRam-Gummuluri/vibrograph`.
4. Select **Add**, then **Install** when the app is available.
5. Enable update checks and notifications. Android may request confirmation before installation.

VibroGraph supports Android 7.0 (API 24) and later on compatible ARM64 devices.

## How it works

```mermaid
flowchart LR
    A[Reviewed diagram package] --> B[Online catalogue]
    B --> C[Download and encrypt]
    C --> D[Local raster region map]
    E[Touchscreen] --> D
    D --> F[Vibration]
    D --> G[Spoken labels and descriptions]
```

Every published diagram includes its original image, labelled parts, descriptions and precise raster selections. The app maps a touch coordinate to an image pixel, determines the corresponding part and calculates vibration feedback. Packages are downloaded once and can be reopened offline.

The application is implemented in Flutter, with Kotlin handling Android-specific functionality.

| Component | Responsibility |
| --- | --- |
| `lib/main.dart` | Application entry point |
| `lib/student/` | Student home, profile, learning-pack selection and catalogue screens |
| `lib/catalog/` | Catalogue data models, search and download repository |
| `lib/exploration/` | Published diagram decoding, touch mapping, haptic feedback and region descriptions |
| `lib/storage/` | Atomic writes, encrypted package storage and student preferences |
| `lib/platform/` | Android speech recognition, offline text-to-speech and haptics bridge |
| `lib/ui/` | Theme and reusable accessible widgets |
| `android/app/src/main/kotlin/` | Android platform channels, vibration controller and Keystore encryption |
| `assets/student/` | Demonstration catalogue and diagram packages |
| `test/`, `android/app/src/test/` | Flutter and native regression tests |

### Content and catalogue API

The student app reads a catalogue served over HTTPS. The index contains diagram IDs, names, aliases, grades, subjects, chapters and versioned package filenames. Each package contains the original image and raster masks represented as sorted `[start, length]` pairs in a flattened row-major pixel grid.

See [assets/student/](assets/student/) for working examples of the data format.

A publishing service should upload an immutable versioned diagram package before updating the catalogue index. The student app caches the last available index, downloads requested diagrams independently and resolves overlapping masks by prioritising smaller selections.

The planned admin platform will enable AI-assisted diagram annotation, manual mask editing, subject-matter review and publishing.

### Offline data protection

Downloaded catalogue and diagram packages use AES-256-GCM authenticated encryption in Android's app-private internal storage. A fresh content key is generated per write and protected by an installation-specific Android Keystore key. Packages are decrypted in memory during exploration, and the diagram directory is excluded from Android backup and device transfer.

These measures protect stored content against ordinary copying and tampering. Rooted or compromised devices may still extract decoded content at runtime. Production entitlement management and expiring offline licences are future work.

## Development setup

### Requirements

- [Flutter](https://docs.flutter.dev/get-started/install) 3.35.7 and Dart 3.9
- JDK 17
- Android SDK API 36
- Android NDK 27.0.12077973
- An Android device or emulator

Clone the repository and install its dependencies.

```sh
git clone https://github.com/RaviRam-Gummuluri/vibrograph.git
cd vibrograph
flutter pub get
flutter run
```

For a physical device, enable USB debugging and run `flutter devices` to confirm detection.

### Build the APK

```sh
flutter build apk --release --target-platform=android-arm64 --split-per-abi
```

The APK is generated at `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`. Local builds use debug signing unless production signing is configured.

To connect the student app to a hosted catalogue, provide its HTTPS base URL with a trailing slash.

```sh
flutter build apk --release --target-platform=android-arm64 --split-per-abi \
  --dart-define=VIBROGRAPH_CATALOG_URL=https://your-host.example/diagrams/
```

Without this setting, the app uses the bundled demonstration catalogue.

### Run automated tests

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --release --target-platform=android-arm64 --split-per-abi
cd android
./gradlew :app:testReleaseUnitTest
```

On Windows, use `gradlew.bat` for native tests.

Device testing should include TalkBack navigation, tracing diagram boundaries, speech and double-tap descriptions, vibration on different motors, and reopening downloaded diagrams in airplane mode. Feedback from blind and low-vision users is essential to evaluating the learning experience.

## Contributing and releases

Open a pull request for proposed changes. Keep the code modular, reuse shared functionality and maintain compatibility with existing diagram packages.

| Workflow | Trigger | Purpose |
| --- | --- | --- |
| [Test](.github/workflows/test.yml) | Pull request opened or updated | Check formatting, analyse code, run tests and build a preview APK |
| [Release](.github/workflows/release.yml) | Manual | Create a version tag from the default branch and advance the development version |
| [Publish](.github/workflows/publish.yml) | Manual, with version input | Test the selected tag, sign its APK and publish a stable GitHub Release |

The mobile application version is defined in `pubspec.yaml` as `MAJOR.MINOR.PATCH+BUILD`. The build number must increase for Android updates. Release creates the source tag and advances the patch and build numbers. Publish makes the selected version available to users, including through Obtainium.

Production releases are signed using the project's permanent Android signing key. Repository maintainers manage signing credentials securely through GitHub Actions. The same application ID and signing certificate are required for seamless updates.

The optional repository Actions variable `VIBROGRAPH_CATALOG_URL` configures a hosted diagram catalogue for APK builds.

## Roadmap

- AI-assisted annotation and precise segmentation of textbook diagram parts.
- Responsive admin editor for annotation correction, expert review and publishing.
- Hosted catalogue and curriculum-based content packs.
- Multilingual descriptions and speech.
- Institution-managed access and secure content licensing.
- Accessibility testing with students, educators and organisations supporting blind and low-vision learners.

## Project vision

VibroGraph aims to make diagram-based learning more accessible in schools by combining accessible software with hardware that students already have. The hackathon prototype demonstrates tactile and spoken exploration as the foundation for a reviewed, curriculum-aligned learning platform.
