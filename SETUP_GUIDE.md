# 🚀 Alerto SOS System - Complete Setup Guide

This guide walks you through setting up the complete Alerto SOS System from scratch.

---

## 📋 Prerequisites

Before you begin, ensure you have:

- ✅ **Node.js** (v18 or higher) - for server and admin
- ✅ **Flutter** (v3.9.2 or higher) - for mobile app
- ✅ **Firebase Account** - [console.firebase.google.com](https://console.firebase.google.com)
- ✅ **Picovoice Account** - [console.picovoice.ai](https://console.picovoice.ai) (for wake word detection)
- ✅ **Android Studio** or **Xcode** - for mobile app development

---

## 🏗️ Architecture Overview

```
┌─────────────────┐
│  Mobile App     │  Flutter (Background Service)
│  (Flutter)      │  - Motion Detection (Accelerometer/Gyroscope)
└────────┬────────┘  - Voice Detection (Porcupine Wake Words)
         │           - Sensor Fusion Algorithm
         │ HTTPS     - AES-256-GCM Encryption
         │ or UDP    - Dual-Channel Transmission
         ▼
┌─────────────────┐
│  Server         │  Node.js + Express
│  (Node.js)      │  - Receives encrypted alerts
└────────┬────────┘  - Decrypts with AES-256-GCM
         │           - UDP port 53 fallback listener
         │ Firestore
         ▼
┌─────────────────┐
│  Firestore DB   │  Cloud Database
└────────┬────────┘  - Stores alert documents
         │           - Real-time sync
         │ Live Sync
         ▼
┌─────────────────┐
│  Admin Panel    │  React + Vite
│  (React)        │  - Live alert dashboard
└─────────────────┘  - Map visualization (MapLibre)
                     - Acknowledge/Resolve alerts
```

---

## 🔧 Step 1: Firebase Setup

### 1.1 Create Firebase Project

1. Go to [Firebase Console](https://console.firebase.google.com)
2. Click **"Add project"**
3. Enter project name: `alerto-sos` (or your choice)
4. Disable Google Analytics (optional)
5. Click **"Create project"**

### 1.2 Enable Firestore Database

1. In Firebase Console, click **"Firestore Database"** in left menu
2. Click **"Create database"**
3. Choose **"Start in production mode"** (we'll add rules later)
4. Select a location (choose closest to your users)
5. Click **"Enable"**

### 1.3 Set Firestore Security Rules

1. In Firestore, go to **"Rules"** tab
2. Replace with:

```javascript
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /alerts/{document=**} {
      // Allow server to write, admin to read/write
      allow read, write: if true; // TODO: Add authentication
    }
  }
}
```

3. Click **"Publish"**

> ⚠️ **Security Warning**: The above rules allow public access. In production, implement Firebase Authentication!

### 1.4 Get Server Credentials (Service Account)

1. Go to **Project Settings** (gear icon) > **Service Accounts**
2. Click **"Generate new private key"**
3. Download the JSON file (keep it safe!)
4. You'll need these values:
   - `project_id`
   - `client_email`
   - `private_key`

### 1.5 Get Admin Credentials (Web App)

1. Go to **Project Settings** > **General**
2. Scroll to **"Your apps"** section
3. Click **"Add app"** > Select **Web** (</> icon)
4. Register app with nickname: `Alerto Admin`
5. Copy the `firebaseConfig` object values

---

## 🔐 Step 2: Generate Encryption Key

The mobile app and server must share the same AES-256 encryption key.

### Generate the key:

```bash
node -e "console.log(require('crypto').randomBytes(32).toString('base64'))"
```

**Example output:**
```
Xk7mP9vR2nQ8wL5tY3jH6gF4dS1aZ0bN8cV7xM2kU9o=
```

> ⚠️ **IMPORTANT**: Save this key securely! You'll need it for both server and mobile app.

---

## 🖥️ Step 3: Server Setup

### 3.1 Install Dependencies

```bash
cd server
npm install
```

### 3.2 Configure Environment

Edit `server/.env` (already created with template):

```bash
PORT=8443

# Use the key generated in Step 2
ALERTO_AES256_KEY_B64=Xk7mP9vR2nQ8wL5tY3jH6gF4dS1aZ0bN8cV7xM2kU9o=

# From Firebase Service Account JSON (Step 1.4)
FIREBASE_PROJECT_ID=alerto-sos
FIREBASE_CLIENT_EMAIL=firebase-adminsdk-xxxxx@alerto-sos.iam.gserviceaccount.com
FIREBASE_PRIVATE_KEY="-----BEGIN PRIVATE KEY-----\nMIIEvQIBADANBg...\n-----END PRIVATE KEY-----\n"
```

> 💡 **Tip**: Keep the quotes and `\n` in the private key exactly as shown in the JSON file.

### 3.3 Start the Server

```bash
npm run dev
```

**Expected output:**
```
HTTP listening on 8443
UDP listening on :53
```

> ⚠️ **Note**: UDP port 53 requires admin/root privileges. On Windows, run PowerShell as Administrator.

### 3.4 Test the Server

```bash
curl http://localhost:8443/health
```

**Expected response:**
```json
{"ok":true}
```

---

## 🎨 Step 4: Admin Dashboard Setup

### 4.1 Install Dependencies

```bash
cd admin
npm install
```

### 4.2 Configure Environment

Edit `admin/.env` (already created with template):

```bash
# From Firebase Web App Config (Step 1.5)
VITE_FIREBASE_API_KEY=AIzaSyXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX
VITE_FIREBASE_AUTH_DOMAIN=alerto-sos.firebaseapp.com
VITE_FIREBASE_PROJECT_ID=alerto-sos
VITE_FIREBASE_APP_ID=1:123456789012:web:abcdef123456
VITE_FIREBASE_MESSAGING_SENDER_ID=123456789012
VITE_FIREBASE_STORAGE_BUCKET=alerto-sos.appspot.com
```

### 4.3 Start the Dashboard

```bash
npm run dev
```

**Expected output:**
```
  VITE v5.2.0  ready in 500 ms

  ➜  Local:   http://localhost:5173/
  ➜  Network: use --host to expose
```

### 4.4 Access the Dashboard

Open [http://localhost:5173](http://localhost:5173) in your browser.

You should see:
- **Left panel**: "Live Alerts" (empty for now)
- **Right panel**: World map

---

## 📱 Step 5: Mobile App Setup

### 5.1 Install Flutter Dependencies

```bash
cd mobile
flutter pub get
```

### 5.2 Get Picovoice Access Key

1. Go to [Picovoice Console](https://console.picovoice.ai)
2. Sign up for free account
3. Copy your **Access Key** from the dashboard

### 5.3 Create Wake Word Files (Optional)

1. In Picovoice Console, go to **Porcupine** > **Wake Words**
2. Create custom wake words (e.g., "help me", "emergency")
3. Download `.ppn` files for **Android** or **iOS**
4. Place files in `mobile/assets/keywords/`

**Example:**
```
mobile/assets/keywords/
├── help-me_android.ppn
├── emergency_android.ppn
└── .gitkeep
```

> 💡 **Tip**: Free tier allows 3 wake words. Use generic phrases like "help", "emergency", "danger".

### 5.4 Configure Build Variables

Create a build script or use command line with `--dart-define`:

**Example build command:**
```bash
flutter build apk \
  --dart-define=ALERTO_SERVER_URL=https://your-server.com/api/sos \
  --dart-define=ALERTO_DNS_HOST=your-server-ip \
  --dart-define=ALERTO_AES256_KEY_B64=Xk7mP9vR2nQ8wL5tY3jH6gF4dS1aZ0bN8cV7xM2kU9o= \
  --dart-define=PV_ACCESS_KEY=your-picovoice-access-key
```

**For local testing:**
```bash
flutter run \
  --dart-define=ALERTO_SERVER_URL=http://192.168.1.100:8443/api/sos \
  --dart-define=ALERTO_DNS_HOST=192.168.1.100 \
  --dart-define=ALERTO_AES256_KEY_B64=Xk7mP9vR2nQ8wL5tY3jH6gF4dS1aZ0bN8cV7xM2kU9o= \
  --dart-define=PV_ACCESS_KEY=your-picovoice-access-key
```

> 💡 **Replace** `192.168.1.100` with your computer's local IP address.

### 5.5 Android Permissions

The app already requests necessary permissions in `AndroidManifest.xml`:
- ✅ Microphone
- ✅ Location (when in use + always)
- ✅ Activity recognition
- ✅ Foreground service
- ✅ Internet

### 5.6 Build and Install

**Debug build:**
```bash
flutter run --release
```

**Production APK:**
```bash
flutter build apk --release \
  --dart-define=ALERTO_SERVER_URL=https://your-production-server.com/api/sos \
  --dart-define=ALERTO_DNS_HOST=your-production-ip \
  --dart-define=ALERTO_AES256_KEY_B64=<your-key> \
  --dart-define=PV_ACCESS_KEY=<your-key>
```

APK location: `build/app/outputs/flutter-apk/app-release.apk`

---

## 🧪 Step 6: Testing the Complete System

### 6.1 Start All Components

1. **Server**: `cd server && npm run dev`
2. **Admin**: `cd admin && npm run dev` (open http://localhost:5173)
3. **Mobile**: Install APK on Android device

### 6.2 Trigger a Test Alert

On the mobile device:
1. Open the Alerto app
2. Grant all permissions
3. Shake the device vigorously (motion detection)
4. OR say the wake word (e.g., "help me")

### 6.3 Verify Alert Flow

1. **Mobile app**: Background service should send encrypted alert
2. **Server console**: Should log incoming request
3. **Firestore**: Check database for new document in `alerts` collection
4. **Admin dashboard**: Alert should appear in left panel and marker on map

### 6.4 Expected Alert Document

```json
{
  "userId": "abc123...",
  "deviceId": "xyz789...",
  "ts": "2026-02-02T16:30:00.000Z",
  "receivedAt": "2026-02-02T16:30:01.234Z",
  "transport": "https",
  "location": {
    "lat": 37.7749,
    "lon": -122.4194,
    "acc": 15.5
  },
  "scores": {
    "motion": 0.85,
    "voice": 1.0,
    "fusion": 0.91
  },
  "rand": "a3f9c2",
  "ver": 1
}
```

---

## 🚀 Step 7: Production Deployment

### 7.1 Deploy Server

**Option A: Cloud Run (Google Cloud)**
```bash
gcloud run deploy alerto-server \
  --source . \
  --platform managed \
  --region us-central1 \
  --allow-unauthenticated
```

**Option B: VPS (DigitalOcean, AWS EC2, etc.)**
```bash
# Install Node.js on server
# Clone repo
# Set up .env
# Use PM2 for process management
pm2 start src/index.js --name alerto-server
pm2 save
pm2 startup
```

### 7.2 Deploy Admin Dashboard

**Option A: Firebase Hosting**
```bash
npm run build
firebase init hosting
firebase deploy --only hosting
```

**Option B: Vercel**
```bash
npm run build
vercel --prod
```

### 7.3 Secure the System

1. **Add Firebase Authentication** to admin dashboard
2. **Update Firestore rules** to require authentication
3. **Use HTTPS** for server (Let's Encrypt, Cloudflare)
4. **Rotate encryption keys** periodically
5. **Enable Firebase App Check** for mobile app

---

## 📊 Configuration Summary

| Component | Config File | Required Values |
|-----------|-------------|-----------------|
| Server | `server/.env` | AES key, Firebase credentials |
| Admin | `admin/.env` | Firebase web config |
| Mobile | Build flags | Server URL, AES key, Picovoice key |

---

## 🐛 Troubleshooting

### Server won't start
- ✅ Check `.env` file exists and has all values
- ✅ Verify Firebase credentials are correct
- ✅ Ensure port 8443 is not in use

### Admin dashboard shows no alerts
- ✅ Check Firebase project ID matches server
- ✅ Verify Firestore rules allow read access
- ✅ Open browser console for errors

### Mobile app crashes
- ✅ Ensure all `--dart-define` values are provided
- ✅ Check permissions are granted
- ✅ Verify Picovoice access key is valid

### Alerts not reaching server
- ✅ Check mobile app has internet connection
- ✅ Verify server URL is correct and accessible
- ✅ Ensure AES keys match between mobile and server

---

## 📚 Additional Resources

- [Flutter Documentation](https://docs.flutter.dev/)
- [Firebase Documentation](https://firebase.google.com/docs)
- [Picovoice Porcupine](https://picovoice.ai/docs/porcupine/)
- [MapLibre GL JS](https://maplibre.org/)

---

## 🎉 You're All Set!

Your Alerto SOS System is now fully configured and ready to use. The system will:

1. ✅ Monitor motion sensors (accelerometer/gyroscope)
2. ✅ Listen for wake words (Porcupine)
3. ✅ Combine scores with fusion algorithm
4. ✅ Encrypt alerts with AES-256-GCM
5. ✅ Send via HTTPS (or UDP fallback)
6. ✅ Store in Firestore
7. ✅ Display on admin dashboard with map

**Need help?** Review the troubleshooting section or check the code comments for more details.
