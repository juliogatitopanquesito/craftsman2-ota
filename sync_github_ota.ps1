$ErrorActionPreference = "Stop"
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $serverDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $manifestUrl = "https://api.github.com/repos/juliogatitopanquesito/craftsman2-ota/contents/cloud_manifest.json?t=" + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()

    $curlCmd = Get-Command "curl.exe" -ErrorAction SilentlyContinue
    if ($curlCmd) {
        $jsonText = (& curl.exe -fsSL --connect-timeout 15 -H "Accept: application/vnd.github.raw+json" -H "Cache-Control: no-cache" -A "Craftsman2-WinServer/1.2" $manifestUrl) -join "`n"
    } else {
        $headers = @{
            "Accept" = "application/vnd.github.raw+json"
            "User-Agent" = "Craftsman2-WinServer/1.2"
            "Cache-Control" = "no-cache"
        }
        $rawResp = Invoke-WebRequest -Uri $manifestUrl -Headers $headers -UseBasicParsing -TimeoutSec 15
        if ($rawResp.Content -is [byte[]]) {
            $jsonText = [System.Text.Encoding]::UTF8.GetString($rawResp.Content)
        } else {
            $jsonText = [string]$rawResp.Content
        }
    }

    if ([string]::IsNullOrWhiteSpace($jsonText)) {
        Write-Host "[Auto-Update] Respuesta vacia de GitHub; iniciando version local..." -ForegroundColor Yellow
        exit 0
    }

    $manifest = $jsonText | ConvertFrom-Json
    $remoteId = [int64]$manifest.build_id
    $remoteVer = [string]$manifest.version
    $pckUrl = [string]$manifest.pck_url

    if ($remoteId -le 0 -or [string]::IsNullOrWhiteSpace($pckUrl)) {
        Write-Host "[Auto-Update] Manifiesto invalido de GitHub; iniciando version local..." -ForegroundColor Yellow
        exit 0
    }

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

    if ($remoteId -gt $localId) {
        Write-Host "[Auto-Update] Descargando nueva version del servidor ($remoteVer - #$remoteId) desde GitHub..." -ForegroundColor Cyan
        if (Test-Path $tmpPath) { Remove-Item $tmpPath -Force -ErrorAction SilentlyContinue }

        $dlUrl = $pckUrl + "?t=" + $remoteId
        if ($curlCmd) {
            & curl.exe -fsSL --retry 2 --connect-timeout 15 -A "Craftsman2-WinServer/1.2" $dlUrl -o $tmpPath
        } else {
            Invoke-WebRequest -Uri $dlUrl -OutFile $tmpPath -UseBasicParsing -TimeoutSec 90 -UserAgent "Craftsman2-WinServer/1.2"
        }

        if ((Test-Path $tmpPath) -and ((Get-Item $tmpPath).Length -gt 4096)) {
            Get-Process -Name "Craftsman2Server" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 400
            Copy-Item -Path $tmpPath -Destination $mainServerPck -Force
            Move-Item -Path $tmpPath -Destination $pckPath -Force
            [System.IO.File]::WriteAllText($cfgPath, "[ota]`ninstalled_build_id=$remoteId`ninstalled_version=`"$remoteVer`"`n", (New-Object System.Text.UTF8Encoding($false)))
            [System.IO.File]::WriteAllText($verMarkerPath, "$remoteId", (New-Object System.Text.UTF8Encoding($false)))
            Write-Host "[Auto-Update] Servidor actualizado a $remoteVer (#$remoteId) correctamente!" -ForegroundColor Green
        } else {
            Write-Host "[Auto-Update] Descarga incompleta o vacia; se conserva la version actual." -ForegroundColor Yellow
        }
    } else {
        Write-Host "[Auto-Update] Servidor al dia con GitHub Cloud ($remoteVer - #$remoteId)." -ForegroundColor DarkGray
    }
} catch {
    Write-Host ("[Auto-Update] Aviso al sincronizar GitHub: " + $_.Exception.Message) -ForegroundColor Yellow
}
