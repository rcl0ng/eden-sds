function Initialize-EglantineInput([string]$ProbeDirectory,[string]$Profile,[int]$Seat) {
    $configDirectory = Join-Path $Profile 'config'
    $configPath = Join-Path $configDirectory 'sdl2-config.ini'
    if (Test-Path -LiteralPath $configPath -PathType Leaf) {return}

    $dll = Join-Path $ProbeDirectory 'SDL3.dll'
    if (!(Test-Path -LiteralPath $dll -PathType Leaf)) {
        throw 'Automatic controller setup requires the SDL3.dll installed for the SDS controller probe.'
    }
    if (!('SDSEglantineSDL' -as [type])) {
        $literal = $dll.Replace('"','""')
        Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class SDSEglantineSDL {
    const string Library = @"$literal";
    [DllImport(Library, CallingConvention=CallingConvention.Cdecl)] [return:MarshalAs(UnmanagedType.I1)]
    static extern bool SDL_Init(uint flags);
    [DllImport(Library, CallingConvention=CallingConvention.Cdecl)] static extern IntPtr SDL_GetGamepads(out int count);
    [DllImport(Library, CallingConvention=CallingConvention.Cdecl)] static extern IntPtr SDL_GetGamepadMappingForID(uint id);
    [DllImport(Library, CallingConvention=CallingConvention.Cdecl)] static extern void SDL_free(IntPtr data);
    [DllImport(Library, CallingConvention=CallingConvention.Cdecl)] static extern void SDL_Quit();
    public static string[] Mappings() {
        if (!SDL_Init(0x2000)) throw new InvalidOperationException("SDL gamepad startup failed");
        try {
            var result = new List<string>();
            int count;
            IntPtr ids = SDL_GetGamepads(out count);
            try {
                for (int i=0; ids != IntPtr.Zero && i<count; i++) {
                    IntPtr entry = SDL_GetGamepadMappingForID(unchecked((uint)Marshal.ReadInt32(ids,i*4)));
                    if (entry == IntPtr.Zero) continue;
                    try { result.Add(Marshal.PtrToStringAnsi(entry)); } finally { SDL_free(entry); }
                }
            } finally { if (ids != IntPtr.Zero) SDL_free(ids); }
            return result.ToArray();
        } finally { SDL_Quit(); }
    }
}
"@
    }
    # Only the ViGEm Xbox-class device is accepted for the generated bindings.
    $mapping = [SDSEglantineSDL]::Mappings() | Where-Object {
        $_ -match '^[a-fA-F0-9]{32},[^,]*(Xbox|XInput)'
    } | Select-Object -First 1
    if (!$mapping) {throw "No Xbox-class SDL gamepad mapping found for P$Seat. Press a handheld button and retry."}
    $parts = $mapping.Split(',')
    $guid = $parts[0].Substring(0,4) + '0000' + $parts[0].Substring(8)
    $values = @{}
    foreach ($entry in ($parts | Select-Object -Skip 2)) {
        $pair = $entry.Split(':',2)
        if ($pair.Count -eq 2) {$values[$pair[0]] = $pair[1]}
    }
    $base = "engine:sdl,guid:$guid,port:0"
    $aliases = [ordered]@{a='b';b='a';x='y';y='x';lstick='leftstick';rstick='rightstick';l='leftshoulder';
        r='rightshoulder';zl='lefttrigger';zr='righttrigger';plus='start';minus='back';dleft='dpleft';
        dup='dpup';dright='dpright';ddown='dpdown';home='guide'}
    $hatDirections = @{'1'='up';'2'='right';'4'='down';'8'='left'}
    $lines = @('[Controls]','player_0_connected=true','player_0_type=0')
    foreach ($entry in $aliases.GetEnumerator()) {
        $binding = $values[$entry.Value]
        $value = switch -Regex ($binding) {
            '^b(\d+)$' { "$base,button:$($Matches[1])"; break }
            '^[+\-]?a(\d+)$' { "$base,axis:$($Matches[1]),direction:+,threshold:0.5"; break }
            '^h(\d+)\.([1248])$' { "$base,hat:$($Matches[1]),direction:$($hatDirections[$Matches[2]])"; break }
            default { if ($entry.Key -ne 'home') {throw "Unsupported SDL binding for $($entry.Value)."} }
        }
        if ($value) {$lines += "player_0_button_$($entry.Key)=$value"}
    }
    foreach ($stick in @(@('lstick','leftx','lefty'),@('rstick','rightx','righty'))) {
        if ($values[$stick[1]] -notmatch '^a(\d+)$') {throw "Unsupported SDL axis $($stick[1])."}
        $x = $Matches[1]
        if ($values[$stick[2]] -notmatch '^a(\d+)$') {throw "Unsupported SDL axis $($stick[2])."}
        $y = $Matches[1]
        $lines += "player_0_$($stick[0])=$base,axis_x:$x,axis_y:$y,offset_x:0,offset_y:0,invert_x:+,invert_y:+"
    }
    foreach ($slot in 1..7) {$lines += "player_${slot}_connected=false"}
    $null = New-Item -Path $configDirectory -ItemType Directory -Force
    [IO.File]::WriteAllLines($configPath, [string[]]$lines, [Text.UTF8Encoding]::new($false))
}
