$AES_KEY = "ETEg2fjPmimCyfMO79/l1jR9sK7Fut3WBaGlU0Vdifk="
$IP = "192.168.2.164"
$PV_KEY = "YOUR_PICOVOICE_KEY" # REPLACE THIS!

Write-Host "Launching Alerto on Connected Device..." -ForegroundColor Cyan
Write-Host "Target: Connected Phone (USB Debugging must be ON)" -ForegroundColor Gray

# Check for devices (optional, just to show info)
flutter devices

Write-Host "Building and Installation may take a few minutes..."
Set-Location mobile
flutter run --release `
  --dart-define=ALERTO_SERVER_URL=http://$($IP):8443/api/sos `
  --dart-define=ALERTO_DNS_HOST=$IP `
  --dart-define=ALERTO_AES256_KEY_B64=$AES_KEY `
  --dart-define=PV_ACCESS_KEY=$PV_KEY
