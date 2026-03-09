$AES_KEY = "ETEg2fjPmimCyfMO79/l1jR9sK7Fut3WBaGlU0Vdifk="
$IP = "10.134.100.22"
$PV_KEY = "DISABLED" # Picovoice disabled for now

Write-Host "🚀 Launching Alerto System..." -ForegroundColor Green

# 1. Start Server
Write-Host "Starting Server..."
Start-Process powershell -ArgumentList "-NoExit", "-Command", "cd server; npm run dev"

# 2. Start Admin
Write-Host "Starting Admin Dashboard..."
Start-Process powershell -ArgumentList "-NoExit", "-Command", "cd admin; npm run dev"

# 3. Mobile App
Write-Host "Starting Mobile App (Release Mode)..."
$DartDefines = "--dart-define=ALERTO_SERVER_URL=http://$($IP):8443/api/sos --dart-define=ALERTO_DNS_HOST=$IP --dart-define=ALERTO_AES256_KEY_B64=$AES_KEY --dart-define=PV_ACCESS_KEY=$PV_KEY"
Start-Process powershell -ArgumentList "-NoExit", "-Command", "cd mobile; Write-Host '⚠️  Ensure Emulator/Device is connected!'; flutter run --release $DartDefines"

Write-Host "✅ All components launched in new windows!" -ForegroundColor Green
Write-Host "⚠️  Don't forget to update your Firebase and Picovoice keys!" -ForegroundColor Yellow
