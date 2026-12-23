# VibroGraph

**Making textbook diagrams accessible through touch, vibration and speech.**

VibroGraph addresses **Problem Statement 2** of the [AnitaB.org India GHCI 27 Hackathon](https://mycareernet.co/mycareernet/contests/AnitaB-org-India-GHCI-27-Hackathon-Human-Cen-324). It helps blind and low-vision students explore educational diagrams using an Android smartphone.

[Download Android app](https://github.com/RaviRam-Gummuluri/vibrograph/releases/latest) · [Report an issue](https://github.com/RaviRam-Gummuluri/vibrograph/issues)

## Features

- Discover curriculum diagrams by voice or text and download learning packs.
- Explore the original diagram using region-specific vibration and spoken labels. Double-tap a region to hear its description.
- Access downloaded diagrams offline with encrypted, app-private storage.
- Generate AI-assisted region annotations, refine raster selections and publish reviewed diagrams through the admin studio.

## Architecture

| Component | Technology | Directory |
| --- | --- | --- |
| Android student app | Flutter, Dart, Kotlin | [apps/mobile](apps/mobile/) |
| Admin web app | React, TypeScript, Vite, Canvas | [apps/admin](apps/admin/) |
| Catalogue and annotation API | FastAPI, Pillow, SQLAlchemy, PostgreSQL | [services/api](services/api/) |

~~~mermaid
flowchart LR
    A[Original diagram] --> B[Admin studio]
    B <--> C[AI suggestions and review]
    B --> D[Catalogue API]
    D --> E[(PostgreSQL)]
    D --> F[Android app]
    F --> G[Encrypted offline cache]
    G --> H[Touch, vibration and speech]
~~~

Diagram packages contain the original image, named regions, descriptions and run-length encoded raster masks. Administrators review AI-generated annotations before publishing. The Android app reconstructs region maps and calculates haptic feedback from the distance to each boundary. Downloaded packages are protected with AES-256-GCM and Android Keystore.

## Install

Download the ARM64 APK from [GitHub Releases](https://github.com/RaviRam-Gummuluri/vibrograph/releases/latest). Android 7.0 (API 24) or later is required.

For update notifications, add the VibroGraph repository URL to [Obtainium](https://github.com/ImranR98/Obtainium/releases/latest).

## Local development

Requires Flutter 3.35.7, JDK 17, Android SDK 36, NDK 27.0.12077973, Node.js 22 and Python 3.12+.

~~~sh
git clone https://github.com/RaviRam-Gummuluri/vibrograph.git
cd vibrograph
~~~

### API

On Windows PowerShell:

~~~powershell
cd services/api
py -3 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
$env:ADMIN_TOKEN = "replace-with-a-long-random-token"
.\.venv\Scripts\python.exe -m uvicorn app:app --port 8000
~~~

On Linux or macOS, use python3 and the virtual environment executable .venv/bin/python. Set ADMIN_TOKEN using your shell's environment variable syntax.

SQLite is used by default for local development. Set DATABASE_URL for PostgreSQL and GEMINI_API_KEY to enable AI-assisted annotations. API documentation is available at http://localhost:8000/docs.

### Admin web app

From the repository root:

~~~sh
cd apps/admin
npm ci
npm run dev
~~~

Open http://localhost:5173. Select **Connect admin** and enter the API's admin token. Set VITE_API_URL to the API origin for hosted builds.

### Android app

From the repository root:

~~~sh
cd apps/mobile
flutter pub get
flutter run
~~~

To connect to a hosted catalogue:

~~~sh
flutter run --dart-define=VIBROGRAPH_CATALOG_URL=https://vibrograph.onrender.com/diagrams/
~~~

Build an ARM64 APK:

~~~sh
flutter build apk --release --target-platform=android-arm64 --split-per-abi
~~~

## Testing

Run the following in the corresponding component directories.

| Component | Commands |
| --- | --- |
| Mobile | flutter analyze, flutter test |
| Admin | npm test, npm run build |
| API | python -m unittest discover -s tests -v |

The [test workflow](.github/workflows/test.yml) runs on pull requests and includes Android builds, PostgreSQL tests, browser integration, mobile catalogue integration and API documentation validation.

## Deployment

### Neon database

Create a PostgreSQL project on [Neon](https://neon.com/) and copy its TLS-enabled connection string. The API initializes its catalogue tables automatically.

### Render API

Use [render.yaml](render.yaml) as a Blueprint or configure a Python web service manually.

| Setting | Value |
| --- | --- |
| Root directory | services/api |
| Build command | pip install -r requirements.txt |
| Start command | uvicorn app:app --host 0.0.0.0 --port $PORT |
| Health check | /ready |
| Auto-deploy | Off |

### Vercel admin

| Setting | Value |
| --- | --- |
| Framework | Vite |
| Root directory | apps/admin |
| Node.js version | 22.x |
| Build command | npm run build |
| Output directory | dist |
| Include files outside root directory | Enabled |

### GitHub configuration

Add repository-level Actions secrets under **Settings → Secrets and variables → Actions**.

| Secret | Purpose |
| --- | --- |
| VERCEL_TOKEN | Vercel access token |
| VERCEL_ORG_ID | Vercel organization ID |
| VERCEL_PROJECT_ID | Vercel project ID |
| RENDER_API_KEY | Render API key |
| RENDER_SERVICE_ID | Render web service ID |
| DATABASE_URL | Neon connection string |
| ADMIN_TOKEN | Random admin bearer token |
| GEMINI_API_KEY | Optional AI credential |
| VERCEL_PROTECTION_BYPASS | Optional deployment protection bypass |

Configure the following repository-level Actions variables.

| Name | Value |
| --- | --- |
| RENDER_API_URL | [https://vibrograph.onrender.com](https://vibrograph.onrender.com) |
| VERCEL_ADMIN_URL | [https://vibrograph.vercel.app](https://vibrograph.vercel.app) |

GEMINI_MODEL and VIBROGRAPH_CATALOG_URL are optional overrides.

The API also accepts ADMIN_ORIGINS for allowed frontend origins. The publish workflow configures it from VERCEL_ADMIN_URL and passes the public API origin to the frontend as VITE_API_URL.

## Releases

The root [version.json](version.json) defines the shared semantic version and Android build number.

| Workflow | Purpose |
| --- | --- |
| [Test](.github/workflows/test.yml) | Validate pull requests |
| [Release](.github/workflows/release.yml) | Create a version tag and advance the master version |
| [Publish API](.github/workflows/publish-api.yml) | Deploy the selected tag to Render |
| [Publish Admin](.github/workflows/publish-admin.yml) | Deploy the selected tag to Vercel |
| [Publish APK](.github/workflows/publish-apk.yml) | Publish a signed Android release for Obtainium |
| [Publish Docs](.github/workflows/publish-docs.yml) | Generate versioned API documentation on GitHub Pages |

Run Release from main, then manually run each publish workflow with the desired tag. Configure GitHub Pages to use GitHub Actions for documentation publishing. FastAPI also serves live documentation at /docs and /redoc.

## Roadmap

- Expand reviewed curriculum packs.
- Add multilingual speech and descriptions.
- Introduce institution-managed access and licensing.
- Evaluate accessibility with blind and low-vision students.
