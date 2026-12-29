param([string]$Root = 'D:\RetroBatLink')
. "$PSScriptRoot\Update-Common.ps1"
. "$PSScriptRoot\ProfileTools.ps1"

$Root = [IO.Path]::GetFullPath($Root)
Assert-Closed $Root
$base = Join-Path $Root 'SunshineDualScreen'
$manifest = Get-Content -LiteralPath "$base\Native-LAN.json" -Raw | ConvertFrom-Json
$entry = @($manifest | Where-Object { $_.id -eq 'or2spdlx' })
if ($entry.Count -ne 1 -or !$entry[0].sourceGamePath -or !(Test-Path -LiteralPath $entry[0].sourceGamePath -PathType Leaf)) {
    throw 'OutRun source executable was not found in the existing SDS Native-LAN manifest. No files changed.'
}
$changes = New-Object 'Collections.Generic.List[object]'
$report = New-Object 'Collections.Generic.List[string]'
[void]$report.Add('SDS arcade service bindings. L3 = Test, R3 = primary Service. Only missing actions, skipped profiles and overlaps appear below.')
$aliasMarker = '# SDS-OUTRUN-ELF2-PROFILE'
$launcherRelative = 'SunshineDualScreen\Native-Scripts\Launch-TeknoParrot-Native.ps1'
$launcher = [IO.File]::ReadAllText((Join-Path $Root $launcherRelative))
if (!$launcher.Contains($aliasMarker)) {
    $assign = '   [string]$id=$selected.SelectSingleNode(''/GameProfile/ProfileName'').InnerText'
    $plans = ' $plans=@()'
    $userProfile = '   $profile=Join-Path $folder "UserProfiles\$id.xml"'
    $profileArgument = '''--profile=''+$id+''.xml --startMinimized'''
    foreach ($anchor in @($assign, $plans, $userProfile, $profileArgument)) {
        if ([regex]::Matches($launcher,[regex]::Escape($anchor)).Count -ne 1) {
            throw "The SDS launcher does not match the expected layout. No files changed. Anchor: $anchor"
        }
    }
    $launcher = $launcher.Replace($assign, $assign + "`r`n" + '   if($id -eq ''or2spdlxelf2''){$id=''or2spdlx''}')
    $launcher = $launcher.Replace($plans, @'
 # SDS-OUTRUN-ELF2-PROFILE
 $profileId=$id
 if($Kind -eq 'arcade' -and $mode -eq 'native' -and $id -eq 'or2spdlx'){$profileId='or2spdlxelf2'}
 $plans=@()
'@)
    $launcher = $launcher.Replace($userProfile, '   $profile=Join-Path $folder "UserProfiles\$profileId.xml"')
    $launcher = $launcher.Replace($profileArgument, '''--profile=''+$profileId+''.xml --startMinimized''')
    $tokens = $null
    $errors = $null
    [void][Management.Automation.Language.Parser]::ParseInput($launcher,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw ($errors | Out-String) }
    Add-Change $changes $launcherRelative (Text-Bytes $launcher)
}
$shippedTemplate = Read-Profile "$PSScriptRoot\or2spdlxelf2-template.xml"
foreach ($seat in 1,2) {
    $seatRelative = "emulators\SDS-TEKNOPARROT-P$seat"
    $folder = Join-Path $Root $seatRelative
    $userProfiles = Join-Path $folder 'UserProfiles'
    $oldProfile = Join-Path $userProfiles 'or2spdlx.xml'
    $installedTemplate = Join-Path $folder 'GameProfiles\or2spdlxelf2.xml'
    if (!(Test-Path -LiteralPath $installedTemplate -PathType Leaf)) {
        throw "P$seat TeknoParrot does not have the or2spdlxelf2 game definition installed. Check that copy before applying this update. No files changed."
    }
    $template = Read-Profile $installedTemplate
    if ($template.GameProfile.EmulationProfile -ne 'Outrun2SPXElf2' -or $template.GameProfile.EmulatorType -ne 'ElfLdr2' -or
        [int]$template.GameProfile.GameProfileRevision -lt [int]$shippedTemplate.GameProfile.GameProfileRevision) {
        throw "P$seat OutRun game definition is not compatible with the supplied ElfLdr2 revision. No files changed."
    }

    $newPath = Join-Path $userProfiles 'or2spdlxelf2.xml'
    $doc = $null
    if (Test-Path -LiteralPath $newPath -PathType Leaf) {
        $existing = Read-Profile $newPath
        if ($existing.GameProfile.EmulationProfile -ne 'Outrun2SPXElf2') { throw "Unexpected existing OutRun profile: $newPath" }
        $axis = $existing.SelectSingleNode('//JoystickButtons[InputMapping="Analog0"]/XInputButton')
        $api = $existing.SelectSingleNode('//FieldInformation[FieldName="Input API"]/FieldValue')
        if ($axis -and $api -and $api.InnerText -eq 'XInput') { $doc = $existing }
    }
    if (!$doc) {
        $doc = Convert-OutRunProfile $template (Read-Profile $oldProfile) $seat
        Set-ChildText $doc.DocumentElement 'GamePath' ([string]$entry[0].sourceGamePath)
    }
    [void](Set-ServiceButtons $doc "P$seat or2spdlxelf2" $report)
    Add-Change $changes "$seatRelative\UserProfiles\or2spdlxelf2.xml" (Get-XmlBytes $doc)
    foreach ($file in Get-ChildItem -LiteralPath $userProfiles -File -Filter '*.xml') {
        if ($file.BaseName -eq 'or2spdlxelf2') { continue }
        $doc = Read-Profile $file.FullName
        if (Set-ServiceButtons $doc "P$seat $($file.BaseName)" $report) {
            Add-Change $changes "$seatRelative\UserProfiles\$($file.Name)" (Get-XmlBytes $doc)
        }
    }
}

Add-Change $changes 'SunshineDualScreen\config\Arcade-Service-Bindings.txt' (Text-Bytes ($report -join "`r`n"))
$backup = Commit-Changes $Root $changes
Write-Host "Updated $($changes.Count) files. Backups: $backup"
Write-Host 'Launch your usual OutRun entry in RetroBat. It now selects or2spdlxelf2.xml for each seat.'
Write-Host 'L3 = Test, R3 = Service. Missing actions and existing overlaps are listed in config\Arcade-Service-Bindings.txt.'
