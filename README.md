# Alerto - Silent Sensor-Voice Fusion SOS System

Monorepo containing:

- `mobile/` Flutter app (background service, sensors, secret SOS/cancel voice commands, fusion, AES-GCM, covert HTTPS/UDP transmission)
- `server/` Node.js (Express + UDP fallback) with AES-GCM decryption, Firestore persistence, and optional notification relays
- `admin/` React (Vite) dashboard with live alerts, map location, and victim verification actions

## Documentation

- `SETUP_GUIDE.md` - Complete setup instructions
- `QUICK_START.md` - Quick command reference

## Quick Start

### Server
```bash
cd server
npm install
# Edit .env with Firebase credentials and AES key
npm run dev
```

### Admin Dashboard
```bash
cd admin
npm install
# Edit .env with API/Firebase config
npm run dev
# Open http://localhost:5173
```

### Mobile App
```bash
cd mobile
flutter pub get
# Add .ppn wake-word files to assets/keywords/
# naming:
# - files containing "cancel"/"safe"/"stop"/"false" => cancel command
# - other .ppn files => SOS trigger command
flutter run --release \
  --dart-define=ALERTO_SERVER_URL=http://YOUR_IP:8443/api/sos \
  --dart-define=ALERTO_DNS_HOST=YOUR_IP \
  --dart-define=ALERTO_AES256_KEY_B64=YOUR_AES_KEY \
  --dart-define=PV_ACCESS_KEY=YOUR_PICOVOICE_KEY
```

## Generate Encryption Key

```bash
node -e "console.log(require('crypto').randomBytes(32).toString('base64'))"
```

Use the same key for both server `.env` and mobile `--dart-define`.

## Features

- Background monitoring (motion + voice)
- Secret voice SOS trigger and secret cancel command window
- AES-256-GCM encrypted SOS payload
- HTTPS primary + UDP fallback transport
- Live admin map and alert operations
- Admin call/SMS actions for victim verification
- Optional trusted contact and authority notification relays

## Server Notification Config (Optional)

Set in `server/.env`:

- `ALERTO_CONTACTS_JSON` (JSON array, e.g. `[{"name":"A","phone":"+15551234567"}]`)
- `ALERTO_CONTACTS_WEBHOOK_URL`
- `ALERTO_AUTHORITIES_WEBHOOK_URL`
- `ALERTO_SEND_VERIFY_SMS=true`
- `ALERTO_VERIFY_SMS_TEXT`

Twilio SMS (optional):

- `TWILIO_ACCOUNT_SID`
- `TWILIO_AUTH_TOKEN`
- `TWILIO_FROM_NUMBER`
