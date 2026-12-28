function Repair-ArcadeProfile([xml]$Document){
 $labels=0;$indexes=0;$stretch=0;$resolution=0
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
  if($key -ieq 'StretchtoFullscreen' -and $value.InnerText -ne '0'){$value.InnerText='0';$stretch++}
  if($key -in 'ResolutionWidth','CustomResolutionWidth'){$width=$value}
  if($key -in 'ResolutionHeight','CustomResolutionHeight'){$height=$value}
  if($key -ieq 'CustomResolution'){$custom=$value}
 }
 # Pixel dimensions only. Internal Resolution is an integer scale, not a width.
 if($width -and $height){$width.InnerText='1920';$height.InnerText='1080';if($custom){$custom.InnerText='1'};$resolution++}
 return "indices=$indexes labels=$labels stretch-disabled=$stretch 1080p-pairs=$resolution"
}
