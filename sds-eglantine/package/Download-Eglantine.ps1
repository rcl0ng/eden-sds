param([string]$DownloadDirectory = (Join-Path $PSScriptRoot 'Downloads'))
$ErrorActionPreference = 'Stop'
$asset = 'eglantine_v1.2.1_windows-x86_64.zip'
$expected = '0B25E8D0A4616E818FAB53C6B0B73844C46EBDD8A82D1050DF003553DC9B2666'
$url = "https://github.com/Eglantine-Community/Eglantine/releases/download/v1.2.1/$asset"
$null = New-Item -ItemType Directory -Force -Path $DownloadDirectory
$archive = Join-Path $DownloadDirectory $asset
if (Test-Path -LiteralPath $archive -PathType Leaf) {
    if ((Get-FileHash -LiteralPath $archive).Hash -eq $expected) {
        Write-Host "Eglantine v1.2.1 ZIP verified at $archive"
        return $archive
    }
    throw "Existing download failed verification. Move it aside before downloading again: $archive"
}
$partial = "$archive.$([guid]::NewGuid().ToString('N')).partial"
$savedProgress = $ProgressPreference
try {
    $ProgressPreference = 'SilentlyContinue'
    Write-Host 'Downloading Eglantine Community v1.2.1 Windows x64'
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $partial -TimeoutSec 240
    if ((Get-FileHash -LiteralPath $partial).Hash -ne $expected) {
        throw 'The downloaded archive does not match the SHA-256 published by Eglantine Community.'
    }
    Move-Item -LiteralPath $partial -Destination $archive
    return $archive
} finally {
    $ProgressPreference = $savedProgress
    Remove-Item -LiteralPath $partial -ErrorAction SilentlyContinue -Force
}
