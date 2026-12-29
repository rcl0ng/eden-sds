function Add-FlycastBattleCable([string]$Source) {
    $anchor = '  $pi.Arguments='
    $index = $Source.IndexOf($anchor,[StringComparison]::Ordinal)
    if ($index -lt 0 -or $Source.IndexOf($anchor,$index+1,[StringComparison]::Ordinal) -ge 0 -or
        !$Source.Contains('if($Kind -eq ''flycast'')')) {
        throw 'The installed native launcher layout differs from the supported SDS Flycast launcher.'
    }
    $addition = @'
  if($Kind -eq 'flycast'){
   $title=[IO.Path]::GetFileNameWithoutExtension($sourceGame)
   if($title -match '(?i)(oratorio[\s._-]+tangram|\bf355\b|aero[\s._-]+dancing[\s._-]+[fi]\b|sega[\s._-]+tetris|hell[\s._-]+gate)'){
    $local=19700+$n
    $remote=19703-$n
    $arguments='-config network:BattleCable=yes -config network:Enable=no -config network:GGPO=no -config network:DCNet=no -config network:EnableUPnP=no -config network:LocalPort='+$local+' -config network:server=127.0.0.1:'+$remote+' '+$arguments
    Write-NativeLog "P$n Flycast Battle Cable UDP $local -> 127.0.0.1:$remote"
   }
  }
'@
    return $Source.Insert($index,$addition+"`r`n")
}
