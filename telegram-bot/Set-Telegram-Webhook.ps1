# FXGOLDLOGIC BY DHRUVORA. Run locally; never paste bot tokens into chat.
$ErrorActionPreference = "Stop"
$workerUrl = (Read-Host "Enter deployed Telegram Worker HTTPS URL").Trim().TrimEnd('/')
if ($workerUrl -notmatch '^https://[a-zA-Z0-9.-]+(?::443)?(?:/telegram)?$') { throw "Enter the HTTPS worker root or /telegram URL only." }
if (-not $workerUrl.EndsWith('/telegram')) { $workerUrl += '/telegram' }
$tokenSecret = Read-Host "Telegram BotFather token (hidden)" -AsSecureString
$webhookSecret = Read-Host "Same webhook secret configured in Cloudflare (hidden)" -AsSecureString
$tokenPtr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($tokenSecret)
$secretPtr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($webhookSecret)
try {
    $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($tokenPtr)
    $secret = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($secretPtr)
    if ($token -notmatch '^\d{5,}:[a-zA-Z0-9_-]{20,}$' -or $secret -notmatch '^[a-zA-Z0-9_-]{32,256}$') { throw "Invalid token or webhook secret format." }
    $payload = @{url=$workerUrl;secret_token=$secret;allowed_updates=@("message");max_connections=2} | ConvertTo-Json -Compress
    $response = Invoke-RestMethod -Method Post -Uri ("https://api.telegram.org/bot" + $token + "/setWebhook") -Body $payload -ContentType "application/json" -TimeoutSec 25
    if ($response.ok -ne $true -or $response.result -ne $true) { throw "Webhook setup not confirmed." }
    Write-Host "Webhook configured successfully." -ForegroundColor Green
} catch {
    Write-Host "Webhook setup failed. Check the local token, secret and worker URL. Do not share the token." -ForegroundColor Red
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($tokenPtr)
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($secretPtr)
    Remove-Variable token, secret, payload, tokenSecret, webhookSecret -ErrorAction SilentlyContinue
}
