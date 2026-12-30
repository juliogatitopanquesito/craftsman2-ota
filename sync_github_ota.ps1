$ErrorActionPreference = "Stop"
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $serverDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $manifestUrl = "https://api.github.com/repos/juliogatitopanquesito/craftsman2-ota/contents/cloud_manifest.json?t=" + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $headers = @{
        "Accept" = "application/vnd.github.raw+json"
        "User-Agent" = "Craftsman2-WinServer/1.2"
        "Cache-Control" = "no-cache"
    }
    $rawJson = Invoke-WebRequest -Uri $manifestUrl -Headers $headers -UseBasicParsing -TimeoutSec 10
    $manifest = $rawJson.Content | ConvertFrom-Json
    $remoteId = [int64]$manifest.build_id
    $remoteVer = [string]$manifest.version
    $pckUrl = [string]$manifest.pck_url

    $userDataDir = Join-Path $env:APPDATA "Godot\app_userdata\Craftsman 2"
    if (-not (Test-Path $userDataDir)) {
        New-Item -ItemType Directory -Path $userDataDir -Force | Out-Null
    }
    $cfgPath = Join-Path $userDataDir "wifi_ota.cfg"
    $pckPath = Join-Path $userDataDir "ota_patch.pck"
    $tmpPath = Join-Path $userDataDir "ota_patch.pck.tmp"
    $mainServerPck = Join-Path $serverDir "Craftsman2Server.pck"
    $verMarkerPath = Join-Path $serverDir "server_build_id.txt"

    $localId = [int64]0
    if (Test-Path $verMarkerPath) {
        $mTxt = (Get-Content $verMarkerPath -Raw).Trim()
        if ($mTxt -match "^\d+$") {
            $localId = [int64]$mTxt
        }
    }

    if ($remoteId -gt $localId -and $pckUrl -ne "") {
        Write-Host "[Auto-Update] Descargando nueva version del servidor ($remoteVer - #$remoteId) desde GitHub..." -ForegroundColor Cyan
        Invoke-WebRequest -Uri ($pckUrl + "?t=" + $remoteId) -OutFile $tmpPath -UseBasicParsing -TimeoutSec 90
        if ((Get-Item $tmpPath).Length -gt 4096) {
            Get-Process -Name "Craftsman2Server" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 300
            Copy-Item -Path $tmpPath -Destination $mainServerPck -Force
            Move-Item -Path $tmpPath -Destination $pckPath -Force
            [System.IO.File]::WriteAllText($cfgPath, "[ota]`ninstalled_build_id=$remoteId`ninstalled_version=`"$remoteVer`"`n", (New-Object System.Text.UTF8Encoding($false)))
            [System.IO.File]::WriteAllText($verMarkerPath, "$remoteId", (New-Object System.Text.UTF8Encoding($false)))
            Write-Host "[Auto-Update] Servidor actualizado a $remoteVer (#$remoteId) correctamente!" -ForegroundColor Green
        }
    } else {
        Write-Host "[Auto-Update] Servidor al dia con GitHub Cloud ($remoteVer - #$remoteId)." -ForegroundColor DarkGray
    }
} catch {
    Write-Host ("[Auto-Update] Aviso al sincronizar GitHub: " + $_.Exception.Message) -ForegroundColor Yellow
}
