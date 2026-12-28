$ErrorActionPreference='Stop'
$base=Split-Path -Parent $PSScriptRoot;$root=Split-Path -Parent $base
$failed=0
function Check([bool]$OK,[string]$Message){if($OK){Write-Host "[OK] $Message"}else{$script:failed++;Write-Host "[CHECK] $Message" -ForegroundColor Yellow}}
foreach($file in 'Common.ps1','SDS-Hidden.exe','SunshineDualScreen.exe','Native-LAN.json','Native-LAN\SDS-NativeRunner.exe','Native-LAN\SDS-Injector32.exe','Native-LAN\SDS-Injector64.exe','Native-LAN\NativeSeat32.dll','Native-LAN\NativeSeat64.dll'){Check (Test-Path -LiteralPath "$base\$file" -PathType Leaf) $file}
$games=Get-Content "$base\Native-LAN.json" -Raw|ConvertFrom-Json
foreach($seat in 1,2){
 $folder="$root\emulators\SDS-TEKNOPARROT-P$seat"
 Check (Test-Path -LiteralPath "$folder\TeknoParrotUi.exe" -PathType Leaf) "P$seat TeknoParrot UI"
 foreach($g in $games){
  $file="$folder\UserProfiles\$($g.id).xml"
  Check (Test-Path -LiteralPath $file -PathType Leaf) "P$seat $($g.id) profile"
  if(Test-Path -LiteralPath $file){
   [xml]$x=Get-Content -LiteralPath $file -Raw
   Check ((@($x.SelectNodes('//XInputButton/XInputIndex')|Where-Object {$_.InnerText -ne '0'}).Count) -eq 0) "P$seat $($g.id) private logical pad 0"
   Check (Test-Path -LiteralPath $x.GameProfile.GamePath -PathType Leaf) "P$seat $($g.id) executable"
   $second=$x.GameProfile.SelectSingleNode('GamePath2');if($second -and $second.InnerText){Check (Test-Path -LiteralPath $second.InnerText -PathType Leaf) "P$seat $($g.id) secondary image/CHD"}
  }
 }
}
$drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($root));Write-Host "Free space: $([math]::Round($drive.AvailableFreeSpace/1GB,1)) GB. First native launch makes two full copies of that title."
Write-Host 'Game test-menu settings may still need link enabled and cabinet numbers 1 / 2. See Native-Readiness.csv in the installer backup.'
Write-Host "Read-only checks completed; review items=$failed. No driver or adapter changes."

