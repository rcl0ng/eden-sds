function Get-SDSExitShortcutPlans([string]$Base){
 $plans=@()
 $files=@(Get-ChildItem -LiteralPath $Base -Filter 'Launch-*.ps1' -File)
 if(Test-Path -LiteralPath "$Base\Pair.ps1"){$files+=Get-Item -LiteralPath "$Base\Pair.ps1"}
 foreach($file in $files){
  $text=[IO.File]::ReadAllText($file.FullName);$tokens=$null;$errors=$null
  $ast=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
  if($errors.Count){throw "Cannot safely edit exit shortcut in $($file.Name): parse errors"}
  $edits=@();$recognizedLoops=0
  foreach($loop in $ast.FindAll({param($a) $a -is [Management.Automation.Language.WhileStatementAst]},$true)){
   if($loop.Extent.Text -notmatch '-band[ \t]+48' -or $loop.Extent.Text -notmatch 'ElapsedMilliseconds'){continue}
   $checks=@($loop.FindAll({param($a)
    $a -is [Management.Automation.Language.BinaryExpressionAst] -and
    [string]$a.Operator -eq 'Ige' -and
    $a.Left -is [Management.Automation.Language.MemberExpressionAst] -and
    $a.Left.Member.Value -eq 'ElapsedMilliseconds' -and
    $a.Right -is [Management.Automation.Language.ConstantExpressionAst]
   },$true))
   if($checks.Count -ne 1){throw "Ambiguous Select+Start timer in $($file.Name); no update applied"}
   $v=$checks[0].Right
   if([int]$v.Value -lt 100 -or [int]$v.Value -gt 5000){throw "Unexpected exit hold in $($file.Name)"}
   if([int]$v.Value -ne 100){$edits+=@{start=$v.Extent.StartOffset;end=$v.Extent.EndOffset;text='100'}}
   $sleeps=@($loop.FindAll({param($a) $a -is [Management.Automation.Language.CommandAst] -and $a.GetCommandName() -eq 'Start-Sleep'},$true))
   if($sleeps.Count){
    $sleepArgs=$sleeps[-1].CommandElements
    if($sleepArgs.Count -eq 3 -and $sleepArgs[1] -is [Management.Automation.Language.CommandParameterAst] -and $sleepArgs[1].ParameterName -eq 'Milliseconds' -and $sleepArgs[2] -is [Management.Automation.Language.ConstantExpressionAst]){
     $sleep=$sleepArgs[2]
     if([int]$sleep.Value -gt 25 -and [int]$sleep.Value -le 100){$edits+=@{start=$sleep.Extent.StartOffset;end=$sleep.Extent.EndOffset;text='25'}}
    }
   }
   $recognizedLoops++
  }
  if(!$recognizedLoops){continue}
  foreach($edit in $edits|Sort-Object start -Descending){$text=$text.Substring(0,$edit.start)+$edit.text+$text.Substring($edit.end)}
  $tokens=$null;$errors=$null
  [void][Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
  if($errors.Count){throw "Exit shortcut edit validation failed in $($file.Name)"}
  $plans+=@{path=$file.FullName;text=$text;changed=[bool]$edits.Count}
 }
 return $plans
}
