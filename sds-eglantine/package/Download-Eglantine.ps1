param([string]$DownloadDirectory = (Join-Path $PSScriptRoot 'Downloads'))
$ErrorActionPreference = 'Stop'
$null = New-Item -ItemType Directory -Force -Path $DownloadDirectory

function Get-VerifiedArchive([string]$Name,[string]$Url,[string]$Expected) {
    $archive = Join-Path $DownloadDirectory $Name
    if (Test-Path -LiteralPath $archive -PathType Leaf) {
        if ((Get-FileHash -LiteralPath $archive).Hash -eq $Expected) {return $archive}
        throw "Existing download failed verification. Move it aside before downloading again: $archive"
    }
    $partial = "$archive.$([guid]::NewGuid().ToString('N')).partial"
    $savedProgress = $ProgressPreference
    try {
        $ProgressPreference = 'SilentlyContinue'
        Write-Host "Downloading $Name"
        Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $partial -TimeoutSec 240
        if ((Get-FileHash -LiteralPath $partial).Hash -ne $Expected) {
            throw "The downloaded $Name does not match the published SHA-256."
        }
        Move-Item -LiteralPath $partial -Destination $archive
        return $archive
    } finally {
        $ProgressPreference = $savedProgress
        Remove-Item -LiteralPath $partial -ErrorAction SilentlyContinue -Force
    }
}
$emulator = 'eglantine_v1.2.1_windows-x86_64.zip'
$archive = Get-VerifiedArchive $emulator `
    "https://github.com/Eglantine-Community/Eglantine/releases/download/v1.2.1/$emulator" `
    '0B25E8D0A4616E818FAB53C6B0B73844C46EBDD8A82D1050DF003553DC9B2666'
$sdl = 'SDL3-3.4.22-win32-x64.zip'
$null = Get-VerifiedArchive $sdl "https://github.com/libsdl-org/SDL/releases/download/release-3.4.22/$sdl" `
    '274A51D063F1E66DC4A529AF80E52E5F9DE382BE3F045B84F0560D76B277F417'
Write-Host 'Eglantine and the controller-probe runtime are verified.'
return $archive
