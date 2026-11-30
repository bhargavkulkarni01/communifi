# Communifi

Civic issue reporting for townships: residents report potholes, broken streetlights, trash and more with a photo and a map pin; AI triages each report; admins get a dashboard and forecasts. 

### App Demo: 
https://www.youtube.com/watch?v=Yc5UjqhazLI

```
React Native app (app/)          native Google sign-in + WebView
        │  injects Google ID token
        ▼
Web UI (web/, React + Vite)      report wizard, map, charts, dashboard
        │  /auth/google → API token
        ▼
FastAPI backend (backend/)       SQLite (township.db) · S3 for photos · Claude for AI
```

Google blocks OAuth inside WebViews, so the mobile app signs in natively and passes the ID token into the WebView. In a desktop browser the web UI signs in with Google's own button.

| Folder | What it is | Dev port |
|---|---|---|
| `backend/` | FastAPI API; also serves the built web UI at `/app/` | 8000 |
| `web/` | React web UI (Vite dev server with hot reload, proxies API calls to :8000) | 5173 |
| `app/` | React Native shell (Android / iOS) | Metro 8081 |

---

## 1. Prerequisites

Install these first.

| Tool | Version | Needed for | Get it |
|---|---|---|---|
| Git | any | cloning | https://git-scm.com |
| Python | 3.11+ | backend | https://www.python.org/downloads/ (Windows: tick **Add python.exe to PATH**) |
| Node.js + npm | 22.11+ (the RN app requires it) | web + app | https://nodejs.org |
| JDK | 17 | Android build | e.g. [Microsoft OpenJDK 17](https://learn.microsoft.com/java/openjdk/download) or Temurin; set `JAVA_HOME` |
| Android Studio | latest | Android SDK + emulator | https://developer.android.com/studio |
| Xcode + CocoaPods | latest | iOS only (macOS) | App Store; `sudo gem install cocoapods` |

Android setup (see the official [React Native environment guide](https://reactnative.dev/docs/set-up-your-environment)):
- In Android Studio → SDK Manager install an Android SDK Platform, **Android SDK Platform-Tools** and **Build-Tools**.
- Set `ANDROID_HOME` (Windows default `%LOCALAPPDATA%\Android\Sdk`, macOS `~/Library/Android/sdk`) and add `platform-tools` to `PATH` so `adb` works.
- Create an emulator in Device Manager using an image **with Google Play** (e.g. Pixel, "Google Play" system image) — Google sign-in needs Play Services.

You only need the web/backend rows if you just want the browser version.

---

## 2. Accounts and keys to create

| Key / value | Where it goes | Required? | Used for |
|---|---|---|---|
| Google OAuth **Web** client ID | `backend/.env` → `GOOGLE_CLIENT_IDS` (first), `app/App.js` → `WEB_CLIENT_ID` | **Yes** | Sign-in (web and app) |
| Google OAuth **Android** client | Google Cloud only (no value to copy) | For Android app | Lets native sign-in succeed |
| Google OAuth **iOS** client | `app/ios/app/Info.plist` URL scheme | For iOS app | Native sign-in on iOS |
| Google Maps API key | `backend/.env` → `GOOGLE_MAPS_KEY` | Strongly recommended | Maps, address search, pin → address |
| AWS S3 bucket + IAM access keys | `backend/.env` → `S3_BUCKET`, `AWS_REGION`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | **Yes** (photos) | Photo uploads |
| `JWT_SECRET` | `backend/.env` | **Yes** | Signs API session tokens |
| Anthropic API key | `backend/.env` → `ANTHROPIC_API_KEY` | Optional | AI report understanding, watch alerts, forecasts |
| Admin emails | `backend/.env` → `ADMIN_EMAILS` | Optional | Who gets the dashboard / status picker |

### 2.1 Google Cloud (sign-in + maps)

1. Go to https://console.cloud.google.com and create a project (e.g. `communifi`).
2. **APIs & Services → Library**: enable **Maps JavaScript API** and **Geocoding API**.
3. **APIs & Services → Credentials → Create credentials → API key**. This is `GOOGLE_MAPS_KEY`. For production, restrict it (Application restrictions → HTTP referrers → your domain; API restrictions → the two APIs above).
4. **OAuth consent screen** (Google Auth Platform → Branding/Audience): User type **External**, fill app name and support email, and under **Test users** add every Google account that will sign in while the app is in testing.
5. **Credentials → Create credentials → OAuth client ID**, three times:
   - **Web application** — this is the main client ID.
     - Authorized JavaScript origins: `http://localhost`, `http://localhost:8000`, `http://localhost:5173` (use `localhost`, not `127.0.0.1`; Google rejects IPs), plus `https://your.domain.com` when deployed.
     - Copy the client ID → `GOOGLE_CLIENT_IDS` in `backend/.env` **and** `WEB_CLIENT_ID` in [app/App.js](app/App.js).
   - **Android** — package name `com.app.veranda` (`applicationId` in [app/android/app/build.gradle](app/android/app/build.gradle)) and the SHA-1 of your signing key. Get the debug SHA-1 with:
     ```bash
     cd app/android
     ./gradlew signingReport        # Windows: gradlew.bat signingReport
     ```
     Use the `Variant: debug` SHA1. Add a second Android client later for your release key.
   - **iOS** (only if building for iOS) — bundle ID from Xcode (`app` target → General → Bundle Identifier). Copy its **reversed client ID** for step 4.4.

### 2.2 AWS S3 (photo storage)

1. Sign in to https://console.aws.amazon.com and pick a region (e.g. `us-east-1`) → this is `AWS_REGION`.
2. **S3 → Create bucket**, e.g. `communifi-photos-<yourname>`; keep **Block all public access** on. Name → `S3_BUCKET`.
3. Bucket → **Permissions → CORS**:
   ```json
   [{"AllowedMethods":["PUT","GET"],"AllowedOrigins":["*"],"AllowedHeaders":["*"]}]
   ```
   Tighten `AllowedOrigins` to your domain in production.
4. **IAM → Users → Create user** (e.g. `communifi-local`), attach an inline policy:
   ```json
   {"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["s3:PutObject","s3:GetObject"],"Resource":"arn:aws:s3:::communifi-photos-<yourname>/*"}]}
   ```
5. User → **Security credentials → Create access key** (use case "Local code") → copy into `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY`.

### 2.3 Anthropic (optional AI features)

1. Create an account at https://console.anthropic.com and add billing/credits.
2. **API Keys → Create Key** → `ANTHROPIC_API_KEY`.
3. `ANTHROPIC_MODEL` defaults to `claude-sonnet-5-5`; change it if you want a different model.

Without this key the app still works: report triage uses a keyword fallback and forecasts use rule-based logic.

### 2.4 JWT secret

Any long random string:
```bash
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

---

## 3. Configure

```bash
git clone <your-repo-url> Communifi
cd Communifi
cp backend/.env.example backend/.env      # Windows: copy backend\.env.example backend\.env
```

Edit `backend/.env`:

```ini
JWT_SECRET=<random string from 2.4>
GOOGLE_CLIENT_IDS=<web-client-id>.apps.googleusercontent.com
S3_BUCKET=communifi-photos-yourname
AWS_REGION=us-east-1
AWS_ACCESS_KEY_ID=AKIA...
AWS_SECRET_ACCESS_KEY=...
GOOGLE_MAPS_KEY=AIza...
ADMIN_EMAILS=you@gmail.com
ANTHROPIC_API_KEY=sk-ant-...
ANTHROPIC_MODEL=claude-sonnet-5-5
```

Edit [app/App.js](app/App.js) (mobile only): set `WEB_CLIENT_ID` to the same Web client ID. `USE_VITE = true` loads the UI from the Vite dev server (hot reload); set it to `false` to load the built UI from the backend.

`JWT_SECRET`, `GOOGLE_CLIENT_IDS` and `S3_BUCKET` are required — the backend will not start without them.

---

## 4. Run everything with one command

The startup script checks prerequisites, creates the Python virtualenv, installs all dependencies on first run, builds `web/dist` (the backend needs it), and starts every service.

**Windows** (PowerShell, from the repo root):
```powershell
.\start.ps1             # backend + web + Metro
.\start.ps1 -Android    # also build and install the app on the running emulator/device
.\start.ps1 -NoMobile   # backend + web only (browser use)
.\start.ps1 -Rebuild    # reinstall dependencies and rebuild web/dist
```
Each service opens in its own window; close the windows to stop. If PowerShell blocks the script, run `start.cmd` instead (same options, e.g. `start.cmd -Android`), or once run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.

**macOS / Linux**:
```bash
chmod +x start.sh       # first time only
./start.sh              # backend + web + Metro
./start.sh --android    # also build/install the Android app
./start.sh --ios        # also run pod install (first time) and the iOS app
./start.sh --no-mobile  # backend + web only
./start.sh --rebuild
```
Logs from all services appear in one terminal, prefixed by name; `Ctrl+C` stops everything.

For Android, **start the emulator first** (Android Studio → Device Manager → ▶). The script then runs `adb reverse` for ports 5173, 8000 and 8081 so the app's `localhost` URLs reach your machine. Re-run it (or the `adb reverse` commands) if you restart the emulator.

Once running:

| URL | What |
|---|---|
| http://localhost:8000/ | Web app (built UI served by the backend) |
| http://localhost:5173/app/ | Web app with hot reload (Vite) |
| http://localhost:8000/docs | API docs (Swagger) |
| http://localhost:8000/app/ → `/admin` | Admin dashboard (accounts in `ADMIN_EMAILS`) |

---

## 5. Running pieces manually

Useful when debugging one service.

```bash
# Backend
cd backend
python -m venv .venv
source .venv/bin/activate              # Windows: .venv\Scripts\activate
pip install -r requirements.txt
uvicorn main:app --host 0.0.0.0 --port 8000 --reload

# Web (new terminal)
cd web
npm install
npm run build      # produces web/dist, served by the backend at /app/ — re-run after changes if not using Vite
npm run dev        # hot-reload dev server on :5173, proxies API calls to :8000

# Mobile app (new terminal)
cd app
npm install
npm start                                   # Metro
adb reverse tcp:5173 tcp:5173 && adb reverse tcp:8000 tcp:8000
npm run android                             # or: cd ios && pod install && cd .. && npm run ios
```

New API route prefixes must be added to the proxy list in [web/vite.config.js](web/vite.config.js) for `npm run dev` to forward them.

### iOS notes
- The app needs camera/location strings and the Google URL scheme in [app/ios/app/Info.plist](app/ios/app/Info.plist):
  ```xml
  <key>NSCameraUsageDescription</key><string>Attach a photo to your report</string>
  <key>NSPhotoLibraryUsageDescription</key><string>Attach a photo to your report</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>Pin the issue location</string>
  <key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key>
  <array><string>com.googleusercontent.apps.YOUR_IOS_CLIENT_ID_REVERSED</string></array></dict></array>
  ```
- Pass the iOS client ID to `GoogleSignin.configure({webClientId, iosClientId})` in `App.js`.
- In the simulator use Features → Location to set a position. The simulator has no camera; the photo picker opens the library.

---

## 6. Troubleshooting

| Symptom | Fix |
|---|---|
| `KeyError: 'JWT_SECRET'` (or `S3_BUCKET`, `GOOGLE_CLIENT_IDS`) | Missing value in `backend/.env`. |
| `Directory '.../web/dist' does not exist` | Run `npm run build` in `web/` (the start script does this). |
| Map shows "Add GOOGLE_MAPS_KEY" | Set `GOOGLE_MAPS_KEY` and restart the backend. |
| Map loads but address lookup fails | Enable **Geocoding API** on the key. |
| Web sign-in: `origin_mismatch` / button missing | Add `http://localhost`, `:8000`, `:5173` to the Web client's Authorized JavaScript origins (takes a few minutes). |
| Android sign-in `DEVELOPER_ERROR` | Android OAuth client missing or SHA-1/package name wrong; `WEB_CLIENT_ID` must be the **Web** client ID. |
| `Access blocked: app not verified` | Add the account as a test user on the OAuth consent screen. |
| App shows a blank/connection error page | Backend/Vite not running, or `adb reverse` not set for the emulator. |
| Photo upload fails | Check bucket CORS, IAM policy, region and access keys. |
| Old schema errors after pulling | Delete `backend/township.db` (local data is lost; migrations otherwise run automatically). |

---

## 7. Deploy to AWS free tier

Check current [AWS Free Tier](https://aws.amazon.com/free/) terms; limits and durations change.

1. **S3**: the bucket from 2.2.
2. **IAM role** for EC2 with `s3:PutObject`/`s3:GetObject` on the bucket (no keys on the server).
3. **EC2**: launch a free-tier-eligible instance (t2/t3.micro, Ubuntu 22.04), attach the role, open ports 22, 80, 443.
4. **Domain + HTTPS** (required for geolocation, camera and Maps in release builds): point a domain (or free DuckDNS name) at the instance's Elastic IP.
5. On the instance:
   ```bash
   sudo apt update && sudo apt install -y python3-venv git caddy
   git clone <your-repo> communifi && cd communifi/web && npm install && npm run build && cd ../backend  # needs Node 18+ (or build locally and upload web/dist)
   python3 -m venv .venv && . .venv/bin/activate && pip install -r requirements.txt
   cp .env.example .env && nano .env      # omit AWS keys; the role supplies them
   ```
6. Run as a service, `/etc/systemd/system/communifi.service`:
   ```ini
   [Service]
   WorkingDirectory=/home/ubuntu/communifi/backend
   ExecStart=/home/ubuntu/communifi/backend/.venv/bin/uvicorn main:app --port 8000
   Restart=always
   User=ubuntu
   [Install]
   WantedBy=multi-user.target
   ```
   `sudo systemctl enable --now communifi`
7. HTTPS reverse proxy, `/etc/caddy/Caddyfile`:
   ```
   your.domain.com { reverse_proxy localhost:8000 }
   ```
   `sudo systemctl reload caddy`
8. Add `https://your.domain.com` to the Web OAuth client's JavaScript origins, restrict the Maps key to that domain, set `BASE` in `App.js` to `https://your.domain.com`, and build:
   - Android: `cd app/android && ./gradlew bundleRelease` → upload the AAB to Play Console (one-time $25) or sideload an APK with `assembleRelease`. Register the release key's SHA-1 as another Android OAuth client.
   - iOS: archive in Xcode → TestFlight (Apple Developer Program, $99/yr).

SQLite lives on the instance disk; back up `township.db` or move to RDS (free-tier Postgres) if you need more.

---

## Features

- **Screens:** Home (stats, recent issues, nearby map, chart), 4-step Report wizard, My Reports with status filters, Map, Issue detail with updates timeline, Notifications, Settings.
- **Statuses:** Open / Assigned / In Progress / Resolved. `ADMIN_EMAILS` accounts get a status picker on issue pages; each change adds a timeline update and notifies the reporter.
- **Smart Report + AI understanding:** photo and description go to Claude, which returns title, category, severity, urgency and risks. The department comes from a category map. Without a key, a keyword fallback is used.
- **Location intelligence:** the pin is geocoded into road + neighbourhood and a ~100 m grid cell.
- **Duplicates:** open issues of the same category within 75 m, ranked by distance and text similarity.
- **Confirmations:** "I see this too" / "It's fixed" (3 fixed votes adds a staff-verification update).
- **Civic memory:** reports within 100 m, shown on every issue.
- **Score, early warning, predictions:** transparent rule-based formulas (not trained ML); they sharpen as data accumulates.
- **Municipal dashboard (`/admin`) and CSV export:** `ADMIN_EMAILS` only; also works in a desktop browser via Google web sign-in. Hidden inside the mobile app.
- **Web platform:** the browser version uses **Upload photo** (or drag and drop) instead of the camera; sessions last 7 days.
- **AI forecasts and watch alerts:** residents save their ZIP in Settings and Home shows a short watch alert; admins get a detailed forecast (likelihood, window, causes, evidence, actions). Forecasts are cached per ZIP (10 min to 6 h). Only aggregated report data is sent to the AI, never names or emails. Forecasts are decision support from limited data, not guarantees.

## Notes
- Photos stay private in S3 and are shown via 1-hour presigned URLs.
- Existing databases are migrated automatically on startup.
