$ErrorActionPreference = 'Stop'

$ProjectUrl = 'https://gitlab.com/HttpAnimations/devinorium'
$ReleaseBase = "$ProjectUrl/-/releases/permalink/latest/downloads"
$Arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
if ($Arch -eq 'x64') {
  $Asset = 'devinorium-server-windows-x86_64.exe'
} elseif ($Arch -eq 'arm64') {
  $Asset = 'devinorium-server-windows-arm64.exe'
} else {
  throw "No prebuilt server exists for Windows/$Arch"
}

$Root = Join-Path $env:LOCALAPPDATA 'devinorium-server'
$LegacyDataDir = Join-Path (Join-Path $env:LOCALAPPDATA 'devinorium') 'data'
$BinDir = Join-Path $Root 'bin'
$DataDir = Join-Path $Root 'data'
$Binary = Join-Path $BinDir 'devinorium.exe'
$Temp = Join-Path ([System.IO.Path]::GetTempPath()) ('devinorium-install-' + [guid]::NewGuid().ToString('n'))
New-Item -ItemType Directory -Force -Path $Temp, $BinDir, $DataDir | Out-Null

try {
  Write-Host 'Downloading Devinorium...'
  $Download = Join-Path $Temp 'devinorium.exe'
  $SumsFile = Join-Path $Temp 'SHA256SUMS.txt'
  Invoke-WebRequest -UseBasicParsing -Uri "$ReleaseBase/$Asset" -OutFile $Download
  Invoke-WebRequest -UseBasicParsing -Uri "$ReleaseBase/SHA256SUMS.txt" -OutFile $SumsFile

  $Expected = $null
  foreach ($Line in Get-Content $SumsFile) {
    $Parts = $Line -split '\s+'
    if ($Parts.Length -ge 2 -and $Parts[-1].TrimStart('*') -eq $Asset) {
      $Expected = $Parts[0].ToLowerInvariant()
      break
    }
  }
  if (-not $Expected) { throw "The release checksums do not include $Asset" }
  $Actual = (Get-FileHash -Algorithm SHA256 $Download).Hash.ToLowerInvariant()
  if ($Actual -ne $Expected) { throw 'The downloaded binary did not match its checksum' }

  if ($DataDir -ne $LegacyDataDir -and
      -not (Test-Path (Join-Path $DataDir 'config.toml')) -and
      -not (Test-Path (Join-Path $DataDir 'devinorium.db')) -and
      (Test-Path (Join-Path $LegacyDataDir 'config.toml'))) {
    New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
    $StateFiles = 'devinorium.db', 'devinorium.db-wal', 'devinorium.db-shm', 'config.toml'
    foreach ($StateFile in $StateFiles) {
      $Source = Join-Path $LegacyDataDir $StateFile
      if (Test-Path $Source) {
        Copy-Item $Source ((Join-Path $DataDir $StateFile) + '.migrate-copy') -Force
      }
    }
    foreach ($StateFile in $StateFiles) {
      $Target = Join-Path $DataDir $StateFile
      if (Test-Path "$Target.migrate-copy") {
        Move-Item "$Target.migrate-copy" $Target -Force
      }
    }
  }

  Copy-Item $Download "$Binary.new" -Force
  Move-Item "$Binary.new" $Binary -Force
  Write-Host "Installed $Binary"

  $Port = 7878
  $ConfigFile = Join-Path $DataDir 'config.toml'
  if (Test-Path $ConfigFile) {
    foreach ($Line in Get-Content $ConfigFile) {
      if ($Line -match '^\s*port\s*=\s*(\d+)') {
        $ConfiguredPort = 0
        if ([int]::TryParse($Matches[1], [ref]$ConfiguredPort) -and $ConfiguredPort -ge 1 -and $ConfiguredPort -le 65535) {
          $Port = $ConfiguredPort
        }
        break
      }
    }
  }
  $HealthUrl = "http://127.0.0.1:$Port/healthz"
  $Health = $false
  try {
    Invoke-WebRequest -UseBasicParsing -Uri $HealthUrl -TimeoutSec 2 | Out-Null
    $Health = $true
  } catch {}

  if ($Health) {
    Write-Host 'A Devinorium server is already running.'
    Write-Host "Open http://localhost:$Port and update it from Settings when prompted."
  } else {
    Start-Process -FilePath $Binary -ArgumentList '--data-dir', ('"' + $DataDir + '"'), '--host', '0.0.0.0' -WindowStyle Hidden
    for ($I = 0; $I -lt 30 -and -not $Health; $I++) {
      Start-Sleep -Seconds 1
      try {
        Invoke-WebRequest -UseBasicParsing -Uri $HealthUrl -TimeoutSec 2 | Out-Null
        $Health = $true
      } catch {}
    }
    if ($Health) {
      Write-Host ''
      Write-Host 'Devinorium is running.'
      Write-Host "Open http://localhost:$Port to finish setup."
    } else {
      Write-Host ''
      Write-Host 'Devinorium is installed but did not answer yet.'
      Write-Host "Start it with: $Binary --data-dir `"$DataDir`" --host 0.0.0.0"
    }
  }
} finally {
  Remove-Item $Temp -Recurse -Force -ErrorAction SilentlyContinue
}
