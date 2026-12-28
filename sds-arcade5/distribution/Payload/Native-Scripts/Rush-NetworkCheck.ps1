function Get-RushAdapterCandidate {
 try{
  $choices=@(foreach($ip in Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop){
   if($ip.AddressState -ne 'Preferred' -or $ip.IPAddress -match '^(127\.|169\.254\.)'){continue}
   $adapter=Get-NetAdapter -ErrorAction SilentlyContinue|Where-Object {$_.ifIndex -eq $ip.InterfaceIndex}|Select-Object -First 1
   if(!$adapter -or $adapter.Status -ne 'Up' -or $adapter.InterfaceDescription -match '(?i)hyper-v|virtual|vpn|tunnel|loopback|tap|wintun'){continue}
   $metric=Get-NetIPInterface -AddressFamily IPv4 -InterfaceIndex $ip.InterfaceIndex -ErrorAction SilentlyContinue|Select-Object -First 1
   [pscustomobject]@{IP=$ip.IPAddress;Alias=$ip.InterfaceAlias;Index=$ip.InterfaceIndex;Metric=if($metric){[int]$metric.InterfaceMetric}else{9999}}
  })
  return $choices|Sort-Object Metric,Index|Select-Object -First 1
 }catch{return $null}
}
function Invoke-RushInterfaceProbe([string]$Exe,[string]$Folder){
 if(!(Test-Path -LiteralPath $Exe -PathType Leaf)){return [pscustomobject]@{OK=$false;Text='TeknoVegas executable missing'}}
 $p=$null
 try{
  $pi=New-Object Diagnostics.ProcessStartInfo;$pi.FileName=$Exe;$pi.WorkingDirectory=$Folder;$pi.Arguments='--list-network-interfaces';$pi.UseShellExecute=$false;$pi.CreateNoWindow=$true;$pi.RedirectStandardOutput=$true;$pi.RedirectStandardError=$true
  $p=[Diagnostics.Process]::Start($pi);$stdout=$p.StandardOutput.ReadToEndAsync();$stderr=$p.StandardError.ReadToEndAsync()
  if(!$p.WaitForExit(12000)){$p.Kill();[void]$p.WaitForExit(3000);return [pscustomobject]@{OK=$false;Text='Interface-only probe timed out; its own probe process was closed. Network settings retained.'}}
  $text=$stdout.GetAwaiter().GetResult()+"`r`n"+$stderr.GetAwaiter().GetResult()
  return [pscustomobject]@{OK=($p.ExitCode -eq 0);Text=("ExitCode=$($p.ExitCode)`r`n"+$text)}
 }catch{return [pscustomobject]@{OK=$false;Text=$_.Exception.Message}}finally{if($p){$p.Dispose()}}
}
function Select-RushIPv4([string]$Candidate,$Probe1,$Probe2){
 if(!$Candidate -or !$Probe1.OK -or !$Probe2.OK){return ''}
 $pattern='(?<![0-9.])'+[regex]::Escape($Candidate)+'(?![0-9.])'
 if([regex]::IsMatch($Probe1.Text,$pattern) -and [regex]::IsMatch($Probe2.Text,$pattern)){return $Candidate}
 return ''
}
