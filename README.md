# VibroGraph

**Making textbook diagrams accessible through touch, vibration and speech.**

VibroGraph addresses **Problem Statement 2** of the [AnitaB.org India GHCI 27 Hackathon](https://mycareernet.co/mycareernet/contests/AnitaB-org-India-GHCI-27-Hackathon-Human-Cen-324). It enables blind and low-vision students to understand visual educational material using an ordinary Android smartphone.

[Download Android release](https://github.com/RaviRam-Gummuluri/vibrograph/releases/latest) · [Report an issue](https://github.com/RaviRam-Gummuluri/vibrograph/issues)

## What it solves

Textbook diagrams convey shapes, boundaries and spatial relationships that spoken labels alone cannot communicate. VibroGraph combines tactile exploration, region-specific vibration, spoken explanations and a reviewed curriculum catalogue.

- Students select their class and subjects, discover diagrams by voice or text and download relevant learning packs.
- Moving a finger over the original diagram produces haptic feedback derived from each raster region and its distance from the boundary.
- Pausing announces the region name. Double-tapping speaks its description. Downloaded diagrams are available offline.
- Administrators import diagrams, generate AI-assisted region suggestions and refine selections with brush, eraser, lasso and marquee tools.
- A second AI review checks the raster masks against the original image. Administrators verify the results and publish approved diagrams to the catalogue.

## Repository

| Component | Technology | Directory |
| --- | --- | --- |
| Student mobile app | Flutter, Dart, Android Kotlin | [apps/mobile](apps/mobile/) |
| Admin annotation studio | React, TypeScript, Vite, Canvas | [apps/admin](apps/admin/) |
| Segmentation and catalogue API | FastAPI, Pillow, SQLAlchemy | [services/api](services/api/) |
| Automation | GitHub Actions | [.github/workflows](.github/workflows/) |

## Architecture

~~~mermaid
flowchart LR
    A[Original diagram] --> B[Admin studio]
    B --> C[AI region suggestions]
    C --> B
    B --> D[Edit raster masks and review]
    D --> E[Catalogue API]
    E --> F[(PostgreSQL)]
    E --> G[Student Android app]
    G --> H[Encrypted offline cache]
    H --> I[Touch, vibration and speech]
~~~

### Diagram packages

Each package contains a source image, image dimensions, region labels, descriptions and raster masks. A selection is a sorted sequence of start and length pairs in a flattened row-major pixel grid. This preserves arbitrary shapes without requiring polygon hit testing on the phone.

For example, the selection [3, 4, 12, 2] marks four consecutive pixels beginning at index 3 and two beginning at index 12. The Android decoder constructs the region and boundary maps from these runs and resolves overlaps by prioritising smaller masks. The app renders the original image, and computes haptic feedback locally.

AI proposals use the original diagram and generate normalized contours that are rasterized by the API. The admin refines the actual pixel selections. The optional second AI review compares the rendered selections and original image. Human review is required before publishing. AI quality depends on the selected vision model and input image.

See [sample catalogue and packages](apps/mobile/assets/student/) for examples.

### Catalogue API

| Method and path | Purpose |
| --- | --- |
| GET /health | API and catalogue schema version |
| GET /ready | Database readiness and deployed Git commit |
| GET /diagrams/catalog.json | Published catalogue index |
| GET /diagrams/{filename} | Immutable diagram package |
| GET /admin/drafts | List draft metadata |
| GET /admin/drafts/{id} | Open a draft |
| PUT /admin/drafts | Save a draft |
| POST /admin/suggest | Generate AI region suggestions |
| POST /admin/review | Review source image and raster masks |
| POST /admin/publish | Publish a reviewed diagram |

Admin routes require a bearer token. The public catalogue and packages are accessible over HTTPS. Publishing stores the package and updates its catalogue entry in a single database transaction. Filenames include a content hash, so a changed diagram receives a new download identifier and older packages remain available. Re-publishing unchanged content reuses the package.

The API uses SQLite for local development and PostgreSQL for hosted deployments. The current storage design keeps diagram packages in the database, which is appropriate for the initial compact catalogue. Object storage can be introduced as content volume grows.

### Offline protection

Downloaded Android assets are encrypted with AES-256-GCM in app-private storage. A fresh content key is protected by Android Keystore. The diagram directory is excluded from Android backup and device transfer. Data is decoded in memory for exploration.

Public catalogue access and offline encryption are implemented. Institution-specific authentication, licensing and entitlement-controlled downloads are future work. Compromised devices may extract decoded assets at runtime.

## Install the Android app

Download the ARM64 APK from [GitHub Releases](https://github.com/RaviRam-Gummuluri/vibrograph/releases/latest). VibroGraph supports Android 7.0 (API 24) and later on compatible ARM64 devices.

For update notifications, install [Obtainium](https://github.com/ImranR98/Obtainium/releases/latest), choose **Add App**, enter the repository URL and enable update checks. Android may ask for permission before installation.

## Local development

### Requirements

- Flutter 3.35.7, Dart 3.9, JDK 17, Android SDK API 36 and NDK 27.0.12077973
- Node.js 22 and npm
- Python 3.12 or later
- Optional Gemini API key for AI-assisted annotation

Clone the repository and run the three components independently.

### API

~~~powershell
cd services/api
py -3 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
$env:ADMIN_TOKEN = "replace-with-a-long-random-local-token"
$env:GEMINI_API_KEY = "your-key"
.\.venv\Scripts\python.exe -m uvicorn app:app --host 127.0.0.1 --port 8000
~~~

Use python3 and .venv/bin/python on macOS or Linux. Export environment variables using your shell syntax. Omit GEMINI_API_KEY when using manual annotations.

The interactive API documentation is available at http://127.0.0.1:8000/docs. SQLite is created automatically in the API directory.

| API environment variable | Purpose |
| --- | --- |
| ADMIN_TOKEN | Strong secret required for all authoring endpoints |
| ADMIN_ORIGINS | Comma-separated approved frontend origins; local Vite origins are the default |
| DATABASE_URL | PostgreSQL connection string in production; defaults to local SQLite |
| GEMINI_API_KEY | Server-side Gemini credential |
| GEMINI_MODEL | Configurable vision model; defaults to gemini-3.8-flash |

### Admin

~~~sh
cd apps/admin
npm ci
npm run dev
~~~

Open http://localhost:5173. The studio starts with a demonstration heart diagram. Select **Connect admin** and enter the API's admin token. Import an image or open a saved draft, generate AI regions if configured, review the masks and publish.

Set VITE_API_URL to the API origin for a hosted build. Keep server credentials out of VITE_ variables.

### Student mobile app

~~~sh
cd apps/mobile
flutter pub get
flutter devices
flutter run
~~~

The bundled demo catalogue is available by default. To use a hosted catalogue:

~~~sh
flutter run --dart-define=VIBROGRAPH_CATALOG_URL=https://your-api.example/diagrams/
~~~

The catalogue URL must be HTTPS and end with a slash. For release builds:

~~~sh
flutter build apk --release --target-platform=android-arm64 --split-per-abi
~~~

The APK is generated at apps/mobile/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk. Local builds use debug signing unless production signing is configured.

## Verification

Run these commands in their respective component directories.

~~~sh
# apps/admin
npm test
npm run build
npx playwright install chromium

# services/api
python -m unittest discover -s tests -v

# apps/mobile
dart format --output=none --set-exit-if-changed lib test integration
flutter analyze
flutter test
flutter build apk --release --target-platform=android-arm64 --split-per-abi
cd android
./gradlew :app:testReleaseUnitTest
~~~

Use gradlew.bat on Windows. Test the installed APK with TalkBack, different vibration motors, voice search and airplane-mode exploration. Demonstration annotations need subject-matter review before formal classroom use.

### Cross-component integration tests

The browser integration suite starts an isolated FastAPI server with a temporary SQLite database and a production-built admin preview. A deterministic AI provider fixture supplies region suggestions, allowing the actual rasterization, editor, authenticated API, review gate and immutable publication flow to run without a Gemini key or cloud resources.

From the repository root on Windows, after installing the API and admin dependencies:

~~~powershell
$env:VIBROGRAPH_TEST_PYTHON = (Resolve-Path services/api/.venv/Scripts/python.exe).Path
$env:VIBROGRAPH_CONTRACT_DIR = Join-Path (Get-Location) ".local-artifacts/catalog-contract"
cd apps/admin
npx playwright install chromium
npm run test:integration
cd ../mobile
flutter test integration/catalog_contract_test.dart --dart-define="VIBROGRAPH_CONTRACT_DIR=$env:VIBROGRAPH_CONTRACT_DIR"
~~~

Use the equivalent Python executable from your virtual environment on Linux or macOS. The browser test writes the exact catalogue indexes and diagram packages returned by the API. The Flutter test serves those bytes over loopback HTTP, checks raster hit detection, downloads both published revisions, repairs a corrupted cache and reopens downloaded assets offline. The host-side test doubles the Android Keystore platform channel; native encryption is verified separately by Kotlin tests.

The same API suite supports a dedicated PostgreSQL test database through VIBROGRAPH_TEST_POSTGRES_URL. Each test creates its own temporary schema and removes that schema afterwards. CI supplies an ephemeral PostgreSQL 17 service.

## Master version and releases

The root [version.json](version.json) is the single source of truth for all software components. It contains the shared semantic version and the monotonically increasing Android build number. Flutter's pubspec, npm's package manifest and lockfile, and the API's deployment-local VERSION file are synchronized mirrors.

| Component | Version at tag v1.6.1 |
| --- | --- |
| Android | 1.6.1+13 |
| Admin web app | 1.6.1 |
| Catalogue API | 1.6.1 |

The catalogue index and diagram package schemas have their own format version (currently 1). They change only when the data format changes.

Run the following from the repository root to check or synchronize the mirrors.

~~~sh
python scripts/version.py check
python scripts/version.py sync
~~~

To advance the development version manually, choose a semantic increment:

~~~sh
python scripts/version.py bump minor
~~~

Normally the **Release** workflow performs this step. It verifies all versions, creates a single immutable Git tag from the default branch, and advances the root version and every generated mirror. For example, creating tag v1.6.1 with a minor increment advances development to 1.7.0+14. If branch protection prevents a direct version bump, the workflow opens a version bump pull request.

The tag represents the entire repository. Publishing is a separate, independently controlled operation. Select the same tag for the APK, API and admin when you want an aligned release. Each deployment remains on its last published version until it is independently updated.

### GitHub Actions

| Workflow | Trigger | Purpose |
| --- | --- | --- |
| [Test](.github/workflows/test.yml) | Every pull request opened or updated | Master version and workflow validation, Flutter and Kotlin tests, APK preview, API tests on SQLite and PostgreSQL, admin browser integration, mobile catalogue contract test and documentation preview |
| [Release](.github/workflows/release.yml) | Manual, with next increment | Tag the complete repository and advance the master version |
| [Publish Android APK](.github/workflows/publish-apk.yml) | Manual, with tag | Build and sign the selected APK and publish a stable GitHub Release for Obtainium |
| [Publish API](.github/workflows/publish-api.yml) | Manual, with tag | Test and deploy the selected API source to production |
| [Publish Admin Web App](.github/workflows/publish-admin.yml) | Manual, with tag | Test and deploy the selected admin source to production |
| [Publish API Documentation](.github/workflows/publish-docs.yml) | Production API publication or manual | Generate versioned reference documentation and deploy to GitHub Pages |

The hosted publish workflows share release-tag selection and validation. The admin builds and deploys to Vercel, while the API deploys the exact tagged commit to Render. Each workflow verifies its running service. The APK continues to use GitHub Releases as its distribution channel.

### API documentation

FastAPI generates the OpenAPI specification directly from the API's routes, request models, response models and bearer authentication scheme.

- **/docs** provides interactive Swagger UI on a running API.
- **/redoc** provides a readable reference on a running API.
- **/openapi.json** provides the machine-readable specification.

Each pull request generates a downloadable documentation preview. After a production API publication, the Pages workflow generates static ReDoc references from the tagged source versions. Historical references are preserved by rebuilding the tagged versions, with the selected release highlighted on the index.

To enable Pages, open the repository settings, select **Pages**, and choose **GitHub Actions** as the build and deployment source. The site will be available at the repository's Pages URL, with versioned paths such as /v1.6.1/ and /v1.6.1/openapi.json.

Generate a local documentation preview from the working tree using the API's activated virtual environment:

~~~sh
python scripts/export_openapi.py export --source . --output .local-artifacts/api-docs/v1.6.1 --tag v1.6.1
python scripts/export_openapi.py index --output .local-artifacts/api-docs --tag v1.6.1
~~~

Run these commands from the repository root. Replace v1.6.1 with the current master tag. The generated files are local build artifacts.

### Production deployment

The manual publishing workflows validate the master tag and deploy that exact Git commit to a single production target. Configure repository-level GitHub Actions secrets and variables.

#### Database

VibroGraph already supports PostgreSQL, and its integration suite exercises PostgreSQL 17. Create a [Neon PostgreSQL](https://neon.com/docs/introduction/plans) project. Select Singapore when available to keep the database near the Render service. Copy the project's direct PostgreSQL connection string with TLS enabled into the repository's DATABASE_URL secret.

The API creates its catalogue tables on first connection and uses a small SQLAlchemy connection pool. Render requires PostgreSQL in hosted deployments, while local development and browser integration tests can use SQLite. Render's free managed PostgreSQL expires after 30 days; Neon is the recommended free database for this prototype. A paid Render PostgreSQL instance or another compatible managed PostgreSQL provider also works with DATABASE_URL.

#### GitHub configuration

Open the repository Settings, select Secrets and variables, then Actions. Add the following repository secrets.

| Secret | Where to obtain it |
| --- | --- |
| VERCEL_TOKEN | Vercel account settings → Tokens (scope to the appropriate project) |
| VERCEL_ORG_ID | Vercel team/account org ID from the linked project's .vercel/project.json |
| VERCEL_PROJECT_ID | Vercel Project ID from project settings or .vercel/project.json |
| RENDER_API_KEY | Render account settings → API Keys; needs service read, direct environment variable write, and deploy create/read permissions for the selected service |
| RENDER_SERVICE_ID | Render web service ID beginning with srv- from its dashboard URL |
| DATABASE_URL | Neon PostgreSQL connection string for the production database, including SSL options |
| ADMIN_TOKEN | Strong randomly generated authoring bearer token, for the API |
| GEMINI_API_KEY | Google AI Studio API key for AI suggestions and reviews (optional for manual-only authoring) |
| VERCEL_PROTECTION_BYPASS | Vercel automation bypass secret, only if deployment protection is enabled |

Generate an admin access token locally using Python:

~~~sh
python -c "import secrets; print(secrets.token_urlsafe(32))"
~~~

Add these non-secret values to the repository Variables tab.

| Variable | Value |
| --- | --- |
| VERCEL_ADMIN_URL | Stable admin HTTPS origin, for example https://vibrograph-admin.vercel.app |
| RENDER_API_URL | Selected Render web service's stable onrender.com HTTPS origin, without a path |
| GEMINI_MODEL | Optional model override; the API has a default |
| VIBROGRAPH_CATALOG_URL | Optional Android catalogue URL override in production |

The public API URL is embedded in the frontend's Vite build. The Render workflow synchronizes DATABASE_URL, ADMIN_TOKEN, ADMIN_ORIGINS (derived from VERCEL_ADMIN_URL), and any supplied Gemini settings through Render's individual environment-variable update endpoint. Other existing service settings are preserved, including an existing Gemini setting when its optional GitHub secret is omitted. Secrets are not included in the browser bundle or published documentation.

#### Render setup

Use [render.yaml](render.yaml) as a Blueprint, or create a Python web service manually linked to this repository and the main branch. The Blueprint uses Singapore and a free web service plan for the prototype; select a different plan if required. Disable Blueprint auto-sync if you want infrastructure changes to be applied only when you approve them.

| Render setting | Value |
| --- | --- |
| Runtime | Python |
| Root directory | services/api |
| Build command | pip install -r requirements.txt |
| Start command | uvicorn app:app --host 0.0.0.0 --port $PORT |
| Health check path | /ready |
| Automatic deploys | Off |

Copy the service's ID and default HTTPS URL into the repository configuration. The initial setup may report unhealthy until the first Publish API run supplies the database and admin configuration. The readiness endpoint checks an actual database connection. Publishing uses Render's commit-specific deploy API, waits for the selected deployment to become live, and verifies the running version and Git commit.

#### Vercel setup

Create a Vercel project from the monorepo and set its Root Directory to apps/admin using the Vite framework and Node.js 22.x. Keep **Include source files outside the Root Directory in the Build Step** enabled because the admin imports the root master version and the shared demonstration diagram.

Copy the project ID, organization ID, token and stable admin domain into the repository configuration. The project's vercel.json disables automatic Git deployments. GitHub Actions downloads the selected project's settings using Vercel CLI, builds the tagged React source with the matching Render origin and uploads the prebuilt artifacts. The workflow verifies both the master version and the API origin before and after deployment.

#### Release and publication

1. Run Release from main to create the master version tag.
2. Run Publish API with the tag. This also triggers GitHub Pages documentation publication.
3. Run Publish Admin Web App with the same tag.
4. Run Publish Android APK with the same tag. The APK uses the production RENDER_API_URL followed by /diagrams/ unless VIBROGRAPH_CATALOG_URL is explicitly configured.

The API exposes its version at /health and database readiness plus the deployed commit at /ready. The admin exposes its version and API origin at /version.json. Each publish workflow checks its selected tag against its deployed service.

A Render Free web service may spin down when idle, and free compute and Neon storage/transfer have usage limits. Review the hosting plans before production use.

References: [Vercel GitHub integration](https://vercel.com/docs/git/vercel-for-github), [Vercel external CI/CD](https://vercel.com/docs/git/external-pipelines), [Render deployment](https://render.com/docs/deploys), [Render FastAPI deployment](https://render.com/docs/deploy-fastapi), [Render API keys](https://render.com/docs/api-keys), [Render free plans](https://render.com/docs/free), [Neon connection security](https://neon.com/docs/security/security-overview), and [GitHub Pages publishing](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site).

Keep the permanent Android signing key and all server credentials in secure storage. Production APK releases require the same application ID and signing certificate to support updates.

## Roadmap

- Expand reviewed curriculum packs and test AI region accuracy across diagram styles.
- Add multilingual text-to-speech and descriptions.
- Add institution-managed access, content licensing and audit history.
- Evaluate accessibility with blind and low-vision students and educators.
