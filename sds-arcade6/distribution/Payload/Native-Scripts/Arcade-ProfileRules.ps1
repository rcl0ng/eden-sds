function Get-ArcadeAspectPolicy([xml]$Document){
 $core=[string]$Document.GameProfile.EmulationProfile;$hack=$false;$options=New-Object 'Collections.Generic.List[string]'
 foreach($field in $Document.SelectNodes('/GameProfile/ConfigValues/FieldInformation')){
  $name=[string]$field.FieldName;$value=[string]$field.FieldValue
  if($name -match '(?i)wide|aspect|stretch'){[void]$options.Add("$name=$value")}
  if($name -eq 'Widescreen' -and $value -match '^(1|true)$'){$hack=$true}
 }
 # User-confirmed Model 2/3 wider-render-target hacks use their fullscreen
 # presentation option. Vegas revision-signed widescreen keeps fit/pillarbox
 # presentation so a declined patch cannot silently stretch native 4:3.
 $allowStretch=($core -match '^TeknoModel[23]$' -and $hack)
 [pscustomobject]@{Core=$core;Stretch=if($allowStretch){'1'}else{'0'};Reason=if($allowStretch){'Model 2/3 widescreen option enabled; preserve working fullscreen presentation'}elseif($core -eq 'TeknoVegas'){'Vegas True Widescreen retained; preserve proportions even if revision patch falls back'}else{'No verified stretch prerequisite; preserve original proportions'};Options=($options -join '; ');RuntimePatchVerified='requires visual/core confirmation'}
}
function Repair-ArcadeProfile([xml]$Document){
 $labels=0;$indexes=0;$stretch=0;$resolution=0;$aspect=Get-ArcadeAspectPolicy $Document
 foreach($button in $Document.SelectNodes('//XInputButton')){
  $index=$button.SelectSingleNode('XInputIndex');if(!$index){continue}
  if($index.InnerText -ne '0'){$index.InnerText='0';$indexes++}
  $parent=$button.ParentNode
  $fallback=''
  foreach($key in 'BindNameXi','BindName'){$n=$parent.SelectSingleNode($key);if($n -and $n.InnerText){$fallback=$n.InnerText;break}}
  if(!$fallback){
   $control='';foreach($flag in @(@('IsLeftTrigger','LeftTrigger'),@('IsRightTrigger','RightTrigger'),@('IsLeftThumbX','LeftThumbX'),@('IsLeftThumbY','LeftThumbY'),@('IsRightThumbX','RightThumbX'),@('IsRightThumbY','RightThumbY'))){if($button.SelectSingleNode($flag[0]) -and $button.SelectSingleNode($flag[0]).InnerText -ieq 'true'){$control=$flag[1];break}}
   if(!$control){
    $names=@{1='DPadUp';2='DPadDown';4='DPadLeft';8='DPadRight';16='Start';32='Back';64='LeftThumb';128='RightThumb';256='LeftShoulder';512='RightShoulder';4096='A';8192='B';16384='X';32768='Y'}
    $code=0;$node=$button.SelectSingleNode('ButtonCode');if($node){[void][int]::TryParse($node.InnerText,[ref]$code)}
    $parts=@(foreach($mask in @($names.Keys|Sort-Object)){if(($code -band [int]$mask) -ne 0){$names[$mask]}});$control=$parts -join '+'
   }
   if(!$control){continue};$fallback='Input Device 0 '+$control
  }
  foreach($key in 'BindNameXi','BindName'){
   $node=$parent.SelectSingleNode($key)
   $text=if($node -and $node.InnerText){$node.InnerText}else{$fallback}
   $text=[regex]::Replace($text,'(?i)Input Device\s+\d+','Input Device 0')
   if(!$node){$node=$Document.CreateElement($key);[void]$parent.AppendChild($node)}
   if($node.InnerText -ne $text){$node.InnerText=$text;$labels++}
  }
 }
 $width=$null;$height=$null;$custom=$null
 foreach($field in $Document.SelectNodes('/GameProfile/ConfigValues/FieldInformation')){
  $name=$field.SelectSingleNode('FieldName');$value=$field.SelectSingleNode('FieldValue');if(!$name -or !$value){continue}
  $key=$name.InnerText -replace '[ _-]',''
  if($key -ieq 'StretchtoFullscreen' -and $value.InnerText -ne $aspect.Stretch){$value.InnerText=$aspect.Stretch;$stretch++}
  if($key -in 'ResolutionWidth','CustomResolutionWidth'){$width=$value}
  if($key -in 'ResolutionHeight','CustomResolutionHeight'){$height=$value}
  if($key -ieq 'CustomResolution'){$custom=$value}
 }
 # Pixel dimensions only. Internal Resolution is an integer scale, not a width.
 if($width -and $height){$width.InnerText='1920';$height.InnerText='1080';if($custom){$custom.InnerText='1'};$resolution++}
 return "indices=$indexes labels=$labels aspect-adjustments=$stretch desired-stretch=$($aspect.Stretch) 1080p-pairs=$resolution"
}
