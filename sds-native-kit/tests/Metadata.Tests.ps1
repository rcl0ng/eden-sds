param([string]$Kit)
$ErrorActionPreference='Stop';$Kit=(Resolve-Path $Kit).Path
$temp=Join-Path ([IO.Path]::GetTempPath()) ('SDS-Metadata-'+[guid]::NewGuid().ToString('N'));$root=Join-Path $temp 'RetroBatLink';$folder=Join-Path $root 'roms\teknoparrot-sds';$target=Join-Path $folder 'gamelist.xml'
function Put($p,$s){[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p));[IO.File]::WriteAllText($p,$s,[Text.UTF8Encoding]::new($false))}
function Need($ok,$s){if(!$ok){throw "Metadata fixture: $s"}}
try{
 Put "$folder\SSASR.sdsnative" 'SSASR';Put "$folder\vr.sdsarcade" 'vr'
 Put $target '<gameList><game><path>./</path><name>Bad entry</name></game><game><path>./SSASR.sdsnative</path><name>SSASR</name><favorite>true</favorite><playcount>7</playcount></game><game><path>./vr.sdsarcade</path><name>vr</name></game></gameList>'
 $original=(Get-FileHash $target).Hash
 $image="$temp\OriginalLibrary\images\Sonic.png";Put $image 'existing-media';$imageHash=(Get-FileHash $image).Hash
 $payload="$temp\metadata.xml";$escaped=[Security.SecurityElement]::Escape($image)
 Put $payload ('<gameList><game id="42"><path>./SSASR.sdsnative</path><name>Sonic Racing</name><image>'+$escaped+'</image><favorite>false</favorite><playcount>999</playcount><md5>wrong-source-file</md5></game><game><path>./vr.sdsarcade</path><name>Virtua Racing</name></game></gameList>')
 & "$Kit\installer\Repair-Arcade-Metadata.ps1" -Root $root -Metadata $payload
 [xml]$fixed=Get-Content $target -Raw
 Need (@($fixed.gameList.game).Count -eq 2) 'Only real launcher entries retained'
 $sonic=$fixed.SelectSingleNode('/gameList/game[path="./SSASR.sdsnative"]')
 Need ($sonic.name -eq 'Sonic Racing') 'Imported readable title'
 Need ($sonic.image -eq $image) 'Original media reference retained'
 Need ($sonic.favorite -eq 'true' -and $sonic.playcount -eq '7') 'Existing SDS personal state preserved'
 Need (!$sonic.SelectSingleNode('md5')) 'Source file hash must not be copied to a different wrapper'
 Need ((Get-FileHash $image).Hash -eq $imageHash) 'Original library file untouched'
 Need ((Get-Content "$folder\SSASR.sdsnative" -Raw) -eq 'SSASR') 'Launcher content untouched'
 & "$Kit\installer\Repair-Arcade-Metadata.ps1" -Root $root -Undo
 Need ((Get-FileHash $target).Hash -eq $original) 'Undo restores exact original gamelist'
 Write-Host 'Metadata tests passed: invalid entries removed, titles/media imported, favorite/history preserved, source media unchanged and exact undo.'
}finally{Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue}
