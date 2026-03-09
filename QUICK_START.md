# 🚀 Alerto Quick Start Commands

Quick reference for running and building the Alerto SOS System.

---

## 📋 Prerequisites Check

```bash
# Check Node.js version (need v18+)
node --version

# Check Flutter version (need v3.9.2+)
flutter --version

# Check if Firebase CLI is installed (optional)
firebase --version
```

---

## 🖥️ Server Commands

```bash
# Navigate to server directory
cd server

# Install dependencies (first time only)
npm install

# Start development server
npm run dev

# Start production server
npm start

# Test server health
curl http://localhost:8443/health
```

**Expected output when running:**
```
HTTP listening on 8443
UDP listening on :53
```

---

## 🎨 Admin Dashboard Commands

```bash
# Navigate to admin directory
cd admin

# Install dependencies (first time only)
npm install

# Start development server
npm run dev

# Build for production
npm run build

# Preview production build
npm run preview
```

**Access dashboard:**
- Development: http://localhost:5173
- Preview: http://localhost:5173

---

## 📱 Mobile App Commands

### Development

```bash
# Navigate to mobile directory
cd mobile

# Install dependencies (first time only)
flutter pub get

# Run on connected device (debug mode)
flutter run \
  --dart-define=ALERTO_SERVER_URL=http://YOUR_LOCAL_IP:8443/api/sos \
  --dart-define=ALERTO_DNS_HOST=YOUR_LOCAL_IP \
  --dart-define=ALERTO_AES256_KEY_B64=YOUR_AES_KEY \
  --dart-define=PV_ACCESS_KEY=YOUR_PICOVOICE_KEY

# Run in release mode (better performance)
flutter run --release \
  --dart-define=ALERTO_SERVER_URL=http://YOUR_LOCAL_IP:8443/api/sos \
  --dart-define=ALERTO_DNS_HOST=YOUR_LOCAL_IP \
  --dart-define=ALERTO_AES256_KEY_B64=YOUR_AES_KEY \
  --dart-define=PV_ACCESS_KEY=YOUR_PICOVOICE_KEY
```

### Production Build

```bash
# Build Android APK
flutter build apk --release \
  --dart-define=ALERTO_SERVER_URL=https://your-server.com/api/sos \
  --dart-define=ALERTO_DNS_HOST=your-server-ip \
  --dart-define=ALERTO_AES256_KEY_B64=YOUR_AES_KEY \
  --dart-define=PV_ACCESS_KEY=YOUR_PICOVOICE_KEY

# Build Android App Bundle (for Play Store)
flutter build appbundle --release \
  --dart-define=ALERTO_SERVER_URL=https://your-server.com/api/sos \
  --dart-define=ALERTO_DNS_HOST=your-server-ip \
  --dart-define=ALERTO_AES256_KEY_B64=YOUR_AES_KEY \
  --dart-define=PV_ACCESS_KEY=YOUR_PICOVOICE_KEY

# Build iOS (requires macOS)
flutter build ios --release \
  --dart-define=ALERTO_SERVER_URL=https://your-server.com/api/sos \
  --dart-define=ALERTO_DNS_HOST=your-server-ip \
  --dart-define=ALERTO_AES256_KEY_B64=YOUR_AES_KEY \
  --dart-define=PV_ACCESS_KEY=YOUR_PICOVOICE_KEY
```

**Output locations:**
- APK: `build/app/outputs/flutter-apk/app-release.apk`
- App Bundle: `build/app/outputs/bundle/release/app-release.aab`

---

## 🔐 Generate Encryption Key

```bash
# Generate AES-256 key (32 bytes, base64 encoded)
node -e "console.log(require('crypto').randomBytes(32).toString('base64'))"
```

**Example output:**
```
Xk7mP9vR2nQ8wL5tY3jH6gF4dS1aZ0bN8cV7xM2kU9o=
```

> ⚠️ Use the SAME key for both server `.env` and mobile `--dart-define`!

---

## 🧪 Testing Commands

### Test Server Locally

```bash
# Health check
curl http://localhost:8443/health

# Test encrypted alert (requires valid payload)
curl -X POST http://localhost:8443/api/sos \
  -H "Content-Type: application/json" \
  -d '{"n":"base64_nonce","c":"base64_ciphertext","t":"base64_tag"}'
```

### Flutter Analysis

```bash
cd mobile

# Analyze code for issues
flutter analyze

# Run tests
flutter test

# Check for outdated packages
flutter pub outdated
```

---

## 🌐 Find Your Local IP Address

### Windows
```powershell
ipconfig | findstr IPv4
```

### macOS/Linux
```bash
ifconfig | grep "inet "
# or
ip addr show | grep "inet "
```

**Example output:**
```
192.168.1.100
```

Use this IP in `ALERTO_SERVER_URL` for local testing.

---

## 📦 Complete Setup Workflow

### First Time Setup

```bash
# 1. Generate encryption key
node -e "console.log(require('crypto').randomBytes(32).toString('base64'))"
# Save the output!

# 2. Setup server
cd server
npm install
# Edit .env file with your values
npm run dev

# 3. Setup admin (in new terminal)
cd admin
npm install
# Edit .env file with your values
npm run dev

# 4. Setup mobile (in new terminal)
cd mobile
flutter pub get
# Add .ppn files to assets/keywords/
flutter run --release \
  --dart-define=ALERTO_SERVER_URL=http://YOUR_IP:8443/api/sos \
  --dart-define=ALERTO_DNS_HOST=YOUR_IP \
  --dart-define=ALERTO_AES256_KEY_B64=YOUR_KEY \
  --dart-define=PV_ACCESS_KEY=YOUR_KEY
```

### Daily Development

```bash
# Terminal 1: Server
cd server && npm run dev

# Terminal 2: Admin
cd admin && npm run dev

# Terminal 3: Mobile
cd mobile && flutter run --release \
  --dart-define=ALERTO_SERVER_URL=http://YOUR_IP:8443/api/sos \
  --dart-define=ALERTO_DNS_HOST=YOUR_IP \
  --dart-define=ALERTO_AES256_KEY_B64=YOUR_KEY \
  --dart-define=PV_ACCESS_KEY=YOUR_KEY
```

---

## 🚀 Production Deployment

### Server (Cloud Run)
```bash
cd server
gcloud run deploy alerto-server \
  --source . \
  --platform managed \
  --region us-central1 \
  --allow-unauthenticated
```

### Admin (Firebase Hosting)
```bash
cd admin
npm run build
firebase deploy --only hosting
```

### Mobile (Release Build)
```bash
cd mobile
flutter build apk --release \
  --dart-define=ALERTO_SERVER_URL=https://your-server.com/api/sos \
  --dart-define=ALERTO_DNS_HOST=your-server-ip \
  --dart-define=ALERTO_AES256_KEY_B64=YOUR_KEY \
  --dart-define=PV_ACCESS_KEY=YOUR_KEY
```

---

## 🐛 Common Issues

### "Port 8443 already in use"
```bash
# Windows: Find and kill process
netstat -ano | findstr :8443
taskkill /PID <PID> /F

# macOS/Linux
lsof -ti:8443 | xargs kill -9
```

### "UDP port 53 permission denied"
```bash
# Windows: Run PowerShell as Administrator
# Linux: Use sudo or change port to >1024
```

### "Flutter command not found"
```bash
# Add Flutter to PATH
# Windows: Add C:\flutter\bin to System PATH
# macOS/Linux: Add export PATH="$PATH:/path/to/flutter/bin" to ~/.bashrc
```

---

## 📝 Environment Variables Quick Reference

### Server (.env)
```bash
PORT=8443
ALERTO_AES256_KEY_B64=<your-key>
FIREBASE_PROJECT_ID=<your-project>
FIREBASE_CLIENT_EMAIL=<service-account-email>
FIREBASE_PRIVATE_KEY="<private-key-with-newlines>"
```

### Admin (.env)
```bash
VITE_FIREBASE_API_KEY=<api-key>
VITE_FIREBASE_AUTH_DOMAIN=<project>.firebaseapp.com
VITE_FIREBASE_PROJECT_ID=<project>
VITE_FIREBASE_APP_ID=<app-id>
VITE_FIREBASE_MESSAGING_SENDER_ID=<sender-id>
VITE_FIREBASE_STORAGE_BUCKET=<project>.appspot.com
```

### Mobile (--dart-define)
```bash
ALERTO_SERVER_URL=https://your-server.com/api/sos
ALERTO_DNS_HOST=your-server-ip
ALERTO_AES256_KEY_B64=<your-key>
PV_ACCESS_KEY=<picovoice-key>
```

---

## 🎯 Quick Test

After setup, test the complete flow:

1. **Start server**: `cd server && npm run dev`
2. **Start admin**: `cd admin && npm run dev` → Open http://localhost:5173
3. **Run mobile app** on device
4. **Shake device** vigorously or **say wake word**
5. **Check admin dashboard** for new alert with location marker

✅ If alert appears, everything is working!

---

For detailed setup instructions, see [SETUP_GUIDE.md](./SETUP_GUIDE.md)
