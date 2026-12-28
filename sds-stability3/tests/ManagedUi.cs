using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
class ManagedUi {
 static int Main(string[] args){
  if(args.Length!=3||args[0]!="ui")return 2;
  string root=args[1],result=args[2];
  for(int i=0;i<200&&!File.Exists(Path.Combine(root,"other.pid"));i++)Thread.Sleep(100);
  int other=int.Parse(File.ReadAllText(Path.Combine(root,"other.pid"))),stock=int.Parse(File.ReadAllText(Path.Combine(root,"stock.pid")));
  bool own=false,unrelated=false,peer=false;
  foreach(var p in Process.GetProcessesByName("TeknoParrotUi")){own|=p.Id==Process.GetCurrentProcess().Id;unrelated|=p.Id==stock;peer|=p.Id==other;p.Dispose();}
  bool pass=own&&unrelated&&!peer;
  File.WriteAllText(result,pass?"PASS .NET Framework GetProcessesByName: own+stock visible other SDS UI excluded":"FAIL managed UI own="+own+" stock="+unrelated+" peer="+peer);
  if(pass)Thread.Sleep(30000);return pass?0:2;
 }
}
