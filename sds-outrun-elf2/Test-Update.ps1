$ErrorActionPreference = 'Stop'
$root = Join-Path $env:TEMP ('OutRun fixture ' + [guid]::NewGuid())
$package = Join-Path $root 'Updater'
$base = Join-Path $root 'SunshineDualScreen'
New-Item -ItemType Directory -Force $package, "$base\Native-Scripts", "$base\config" | Out-Null
try {
    Copy-Item "$PSScriptRoot\*" $package
    Copy-Item "$PSScriptRoot\..\sds-arcade6\distribution\Payload\Native-Scripts\Launch-TeknoParrot-Native.ps1" "$base\Native-Scripts"
    $source = Join-Path $root 'OutRun.game\Jennifer_VGA'
    New-Item -ItemType Directory -Force (Split-Path $source) | Out-Null
    [IO.File]::WriteAllText($source,'fixture')
    ConvertTo-Json -InputObject @(@{id='or2spdlx';sourceGamePath=$source}) | Set-Content "$base\Native-LAN.json"
    $template = "$package\or2spdlxelf2-template.xml"
    . "$package\ProfileTools.ps1"
    $originals = @{}
    $launcher = "$base\Native-Scripts\Launch-TeknoParrot-Native.ps1"
    $originals[$launcher] = (Get-FileHash $launcher).Hash
    foreach ($seat in 1,2) {
        $folder = "$root\emulators\SDS-TEKNOPARROT-P$seat"
        New-Item -ItemType Directory -Force "$folder\UserProfiles","$folder\GameProfiles" | Out-Null
        Copy-Item $template "$folder\GameProfiles\or2spdlxelf2.xml"
        [xml]$old = Get-Content $template -Raw
        $old.GameProfile.EmulationProfile = 'Outrun2SPX'
        foreach ($row in $old.SelectNodes('//FieldInformation[FieldName="Input API" or FieldName="PcbRegion"]')) {
            $row.FieldValue = if ($row.FieldName -eq 'Input API') { 'XInput' } else { 'USA' }
        }
        $wheel = $old.SelectSingleNode('//JoystickButtons[InputMapping="Analog0"][1]')
        $wheel.ButtonName = 'Wheel Axis'
        $oldBinding = $old.CreateElement('XInputButton')
        $oldBinding.InnerXml = '<IsLeftThumbX>true</IsLeftThumbX><XInputIndex>1</XInputIndex>'
        [void]$wheel.AppendChild($oldBinding)
        $oldPath = "$folder\UserProfiles\or2spdlx.xml"
        $regularPath = "$folder\UserProfiles\other.xml"
        $old.Save($oldPath)
        $old.Save($regularPath)
        if ($seat -eq 2) {
            $blank = "$folder\UserProfiles\or2spdlxelf2.xml"
            Copy-Item $template $blank
            $originals[$blank] = (Get-FileHash $blank).Hash
        }
        foreach ($path in $oldPath,$regularPath) { $originals[$path] = (Get-FileHash $path).Hash }
    }
    & "$package\Setup.ps1" -Root $root
    foreach ($seat in 1,2) {
        $folder = "$root\emulators\SDS-TEKNOPARROT-P$seat"
        $doc = Read-Profile "$folder\UserProfiles\or2spdlxelf2.xml"
        if ($doc.GameProfile.ProfileName -ne 'or2spdlxelf2' -or $doc.GameProfile.EmulationProfile -ne 'Outrun2SPXElf2') { throw 'Wrong loader profile' }
        if ($doc.SelectSingleNode('//FieldInformation[FieldName="Ip"]/FieldValue').InnerText -ne "127.0.0.$($seat+1)") { throw 'Bad seat IP' }
        if ($doc.SelectSingleNode('//FieldInformation[FieldName="PcbRegion"]/FieldValue').InnerText -ne 'USA') { throw 'Region lost' }
        if ($doc.SelectSingleNode('//JoystickButtons[ButtonName="Player 1 Wheel Axis"]/XInputButton/XInputIndex').InnerText -ne '0') { throw 'Wheel not carried over' }
        if ($doc.SelectSingleNode('//JoystickButtons[InputMapping="Analog8"]/XInputButton')) { throw 'Unexpected second in-cabinet binding' }
        foreach ($name in 'or2spdlxelf2','other') {
            $profile = Read-Profile "$folder\UserProfiles\$name.xml"
            if ($profile.SelectSingleNode('//JoystickButtons[InputMapping="Test"]/XInputButton/ButtonCode').InnerText -ne '64') { throw 'Test binding missing' }
            if ($profile.SelectSingleNode('//JoystickButtons[InputMapping="Service1"]/XInputButton/ButtonCode').InnerText -ne '128') { throw 'Service binding missing' }
        }
    }
    $updated = [IO.File]::ReadAllText($launcher)
    if (!$updated.Contains('--profile=''+$profileId') -or !$updated.Contains('Games\$id')) { throw 'Launcher no longer keeps game copy ID separate from profile name' }
    & "$package\Rollback.ps1"
    foreach ($path in $originals.Keys) {
        if ((Get-FileHash $path).Hash -ne $originals[$path]) { throw "Rollback mismatch: $path" }
    }
    if (Test-Path "$root\emulators\SDS-TEKNOPARROT-P1\UserProfiles\or2spdlxelf2.xml") { throw 'Rollback left the new P1 profile behind' }
    Write-Host 'PASS: ElfLdr2 migration, two cabinet IPs, wheel and service controls, stable game storage ID, byte-exact rollback.'
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force
}
