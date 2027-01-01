param(
    [ValidateRange(1,32)][int]$Jobs = 4,
    [switch]$Explain,
    [ValidateRange(0,100000)][int]$MaxSteps = 0,
    [switch]$Reconfigure
)

$ErrorActionPreference = 'Stop'
$commit = 'c627f65fb3a63d90b5db27df540c524c05e1f86d'
$patches = @(
    (Join-Path $PSScriptRoot 'Eglantine-SDS-v1.2.1.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Room-Routing.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Dual.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Session-Performance.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Auto-Graphics.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Warmup-Compile-Fix.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Cadence-2x.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Race-Metrics.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Shared-Warmup.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Standalone-Warmup.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Driver-Cache-Export.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Driver-Cache-Size.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Race-Rearm.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Independent-Speed-HUD.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Pregame-Cadence-Warmup.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Private-Room-Handoff.patch')
)
$buildRoot = Join-Path $PSScriptRoot '_build'
$source = Join-Path $buildRoot 'Eglantine'
$build = Join-Path $buildRoot 'win-x64'
$payload = Join-Path $PSScriptRoot 'Payload'

function Invoke-BuildTool([string]$Executable, [string[]]$Arguments) {
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Executable exited with code $LASTEXITCODE." }
}

function Find-Tool([string]$Name, [string]$Fallback) {
    $found = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { return $found.Source }
    if ($Fallback -and (Test-Path -LiteralPath $Fallback -PathType Leaf)) { return $Fallback }
    throw "Missing $Name. See the Windows build prerequisites in README.txt."
}

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (!(Test-Path -LiteralPath $vswhere -PathType Leaf)) {
    throw 'Visual Studio Build Tools are required. See README.txt.'
}
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'No Visual Studio installation with the x64 C++ toolset was found.' }
$vcvars = Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'
$vsEnvironment = cmd.exe /c "`"$vcvars`" >nul && set"
if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the Visual Studio x64 build environment.' }
foreach ($line in $vsEnvironment) {
    if ($line -match '^([^=]+)=(.*)$') {
        [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process')
    }
}

$git = Find-Tool 'git.exe' ''
$preferredClang = Join-Path $vs 'VC\Tools\Llvm\x64\bin\clang-cl.exe'
$clang = if (Test-Path -LiteralPath $preferredClang) { $preferredClang } else { Find-Tool 'clang-cl.exe' '' }
$bundledCMake = Join-Path $vs 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
$standaloneCMake = Join-Path $env:ProgramFiles 'CMake\bin\cmake.exe'
$cmakeCandidates = @($bundledCMake, $standaloneCMake) + @(
    Get-Command cmake.exe -All -CommandType Application -ErrorAction SilentlyContinue |
        ForEach-Object Source
)
$cmake = $null
foreach ($candidate in ($cmakeCandidates | Select-Object -Unique)) {
    if (!(Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
    $versionOutput = @(& $candidate --version)
    if ($LASTEXITCODE -eq 0 -and $versionOutput[0] -match '^cmake version (\d+\.\d+\.\d+)' -and
        [version]$Matches[1] -ge [version]'4.1.0') {
        $cmake = $candidate
        break
    }
}
if (!$cmake) {
    throw 'Install Windows x64 CMake 4.1 or newer from https://cmake.org/download/. CMake 3.31 and 4.0 cannot select C++26 with clang-cl.'
}
$ninja = Find-Tool 'ninja.exe' (Join-Path $vs 'Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe')
Invoke-BuildTool $clang @('--version')
Invoke-BuildTool $cmake @('--version')

$null = New-Item -ItemType Directory -Path $buildRoot -Force
if (!(Test-Path -LiteralPath $source)) {
    $clone = Join-Path $buildRoot ('source-' + [Guid]::NewGuid().ToString('N'))
    Invoke-BuildTool $git @('-c','core.autocrlf=false','clone','--depth','1','--branch','v1.2.1',
        'https://github.com/Eglantine-Community/Eglantine.git',$clone)
    Move-Item -LiteralPath $clone -Destination $source
}
$revision = & $git -C $source rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $revision -ne $commit) {
    throw "Expected Eglantine v1.2.1 commit $commit in $source."
}
# Compose patches in a disposable index. Older SDS patches touch some of the
# same lines. Checking those independently fails on an already upgraded tree.
$normalized = @()
foreach ($patch in $patches) {
    $patchName = [IO.Path]::GetFileNameWithoutExtension($patch)
    $normalizedPatch = Join-Path $buildRoot "$patchName.lf.patch"
    $patchText = [IO.File]::ReadAllText($patch).Replace("`r`n", "`n")
    [IO.File]::WriteAllText($normalizedPatch, $patchText, [Text.UTF8Encoding]::new($false))
    $normalized += $normalizedPatch
}

$prefixes = @()
$oldIndex = $env:GIT_INDEX_FILE
$isolatedIndex = Join-Path $buildRoot ('index-' + [Guid]::NewGuid().ToString('N'))
$gitAtSource = @('-c','core.autocrlf=false','-C',$source)
try {
    $env:GIT_INDEX_FILE = $isolatedIndex
    Invoke-BuildTool $git ($gitAtSource + @('read-tree','HEAD'))
    foreach ($path in $normalized) {
        Invoke-BuildTool $git ($gitAtSource + @('apply','--cached',$path))
        $prefix = Join-Path $buildRoot ('sds-prefix-{0}.lf.patch' -f ($prefixes.Count + 1))
        Invoke-BuildTool $git ($gitAtSource + @('diff','--cached','--no-ext-diff','--binary',"--output=$prefix",'HEAD'))
        $prefixes += $prefix
        if ([IO.Path]::GetFileName($path) -eq 'Eglantine-SDS-Warmup-Compile-Fix.lf.patch') {
            $preExperimentTree = Invoke-BuildTool $git ($gitAtSource + @('write-tree'))
        }
    }
    $targetTree = Invoke-BuildTool $git ($gitAtSource + @('write-tree'))
} finally {
    if ($null -eq $oldIndex) { Remove-Item Env:GIT_INDEX_FILE -ErrorAction SilentlyContinue }
    else { $env:GIT_INDEX_FILE = $oldIndex }
    Remove-Item -LiteralPath $isolatedIndex -Force -ErrorAction SilentlyContinue
}

function Test-Applied([string]$Path) {
    $PSNativeCommandUseErrorActionPreference = $false
    & $git @gitAtSource apply --reverse --check --quiet $Path
    return ($LASTEXITCODE -eq 0)
}

function Update-RetiredSdsCheckout {
    # The installer rolls back the running build. Ninja's source cache may still have
    # the previous experimental patches. Normalized copies are already in _build.
    $PSNativeCommandUseErrorActionPreference = $false
    $archivedStacks = @(
        @{ Files = @(
            'Eglantine-SDS-Auto-10-FPS.lf.patch'
            'Eglantine-SDS-Auto-10-VI2.lf.patch'
            'Eglantine-SDS-Auto-10-Cadence.lf.patch'
            'Eglantine-SDS-FrameGen-110ms.lf.patch'
        ) }
        @{ Files = @('Eglantine-SDS-FrameGen-110ms.lf.patch') }
    )
    $savedIndex = $env:GIT_INDEX_FILE
    $index = Join-Path $buildRoot ('migration-index-' + [Guid]::NewGuid().ToString('N'))
    $delta = "$index.patch"
    try {
        $env:GIT_INDEX_FILE = $index
        foreach ($stack in $archivedStacks) {
            Invoke-BuildTool $git ($gitAtSource + @('read-tree',$preExperimentTree))
            foreach ($name in $stack.Files) {
                $path = Join-Path $buildRoot $name
                if (!(Test-Path -LiteralPath $path -PathType Leaf)) { break }
                & $git @gitAtSource apply --cached --quiet $path
                if ($LASTEXITCODE -ne 0) { break }

                $previousTree = Invoke-BuildTool $git ($gitAtSource + @('write-tree'))
                & $git @gitAtSource diff --no-ext-diff --quiet $previousTree --
                if ($LASTEXITCODE -ne 0) { continue }
                $untrackedSource = Invoke-BuildTool $git ($gitAtSource +
                    @('ls-files','--others','--exclude-standard','--','src'))
                if ($untrackedSource) { continue }

                Invoke-BuildTool $git ($gitAtSource + @('diff','--no-ext-diff','--binary',
                    "--output=$delta",$previousTree,$targetTree,'--'))
                Invoke-BuildTool $git ($gitAtSource + @('apply','--check',$delta))
                Invoke-BuildTool $git ($gitAtSource + @('apply',$delta))
                Invoke-BuildTool $git ($gitAtSource + @('read-tree',$targetTree))
                Invoke-BuildTool $git ($gitAtSource + @('diff','--no-ext-diff','--quiet',$targetTree,'--'))
                Write-Host 'Updated the verified retired SDS source stack. Unchanged files and Ninja objects were preserved.'
                return $true
            }
        }
        return $false
    } finally {
        if ($null -eq $savedIndex) { Remove-Item Env:GIT_INDEX_FILE -ErrorAction SilentlyContinue }
        else { $env:GIT_INDEX_FILE = $savedIndex }
        Remove-Item -LiteralPath $index,$delta -Force -ErrorAction SilentlyContinue
    }
}

function Test-CanApply([string]$Path) {
    $PSNativeCommandUseErrorActionPreference = $false
    & $git @gitAtSource apply --check --quiet $Path
    return ($LASTEXITCODE -eq 0)
}

# A later patch can modify the context an earlier patch added. Find the
# longest verified prefix before trying to apply anything to the checkout.
$appliedCount = $normalized.Count
while ($appliedCount -gt 0 -and !(Test-Applied $prefixes[$appliedCount - 1])) {
    $appliedCount--
}
if ($appliedCount -eq $normalized.Count) {
    Write-Host 'All SDS patches already applied. Source timestamps preserved.'
} elseif (!(Test-CanApply $normalized[$appliedCount])) {
    if (!(Update-RetiredSdsCheckout)) {
        throw "SDS could not identify the existing source patch stack in $source. The source and Ninja objects were left intact."
    }
    if (!(Test-Applied $prefixes[-1])) { throw 'Migrated SDS patch stack did not verify. Build stopped.' }
} else {
    for ($i = $appliedCount; $i -lt $normalized.Count; $i++) {
        $path = $normalized[$i]
        Invoke-BuildTool $git ($gitAtSource + @('apply','--check',$path))
        Invoke-BuildTool $git ($gitAtSource + @('apply',$path))
        Write-Host "Applied $([IO.Path]::GetFileName($path))"
    }
    if (!(Test-Applied $prefixes[-1])) { throw 'SDS patch stack did not verify. Build stopped.' }
}

# Use the standalone SDL target with the upstream Windows ABI and bundled libraries.
$configuration = [ordered]@{
    CMAKE_BUILD_TYPE = 'Release'
    ENABLE_QT = 'OFF'
    YUZU_CMD = 'ON'
    YUZU_ROOM = 'OFF'
    YUZU_ROOM_STANDALONE = 'OFF'
    YUZU_USE_BUNDLED_QT = 'OFF'
    YUZU_USE_BUNDLED_SDL3 = 'ON'
    YUZU_TESTS = 'OFF'
    BUILD_TESTING = 'OFF'
    ENABLE_WERROR = 'OFF'
    ENABLE_LSFG = 'ON'
    ENABLE_UPDATE_CHECKER = 'OFF'
    EGLANTINE_RELEASE_PLATFORM = 'windows-x86_64'
}
$toolPaths = [ordered]@{
    CMAKE_HOME_DIRECTORY = $source
    CMAKE_COMMAND = $cmake
    CMAKE_MAKE_PROGRAM = $ninja
    CMAKE_C_COMPILER = $clang
    CMAKE_CXX_COMPILER = $clang
}

$cache = Join-Path $build 'CMakeCache.txt'
$manifest = Join-Path $build 'build.ninja'
$cached = @{}
if (Test-Path -LiteralPath $cache -PathType Leaf) {
    foreach ($line in [IO.File]::ReadLines($cache)) {
        if ($line -match '^([^#/:][^:]*):[^=]+=(.*)$') {
            $cached[$Matches[1]] = $Matches[2]
        }
    }
}

$reasons = @()
$fresh = $false
if (!(Test-Path -LiteralPath $manifest -PathType Leaf) -or !$cached.Count) {
    $reasons += 'the Ninja graph or CMake cache is missing'
}
if ($Reconfigure) {
    $reasons += 'reconfiguration was requested'
}
if ($cached.Count) {
    if ($cached['CMAKE_GENERATOR'] -ne 'Ninja') {
        $reasons += 'the existing generator differs'
        $fresh = $true
    }
    foreach ($entry in $toolPaths.GetEnumerator()) {
        $previous = $cached[$entry.Key]
        if (!$previous -or
            [IO.Path]::GetFullPath($previous) -ine [IO.Path]::GetFullPath($entry.Value)) {
            $reasons += "$($entry.Key) changed"
            if ($previous -and $entry.Key -in 'CMAKE_HOME_DIRECTORY','CMAKE_C_COMPILER','CMAKE_CXX_COMPILER') {
                $fresh = $true
            }
        }
    }
    foreach ($entry in $configuration.GetEnumerator()) {
        if ($cached[$entry.Key] -ne $entry.Value) {
            $reasons += "$($entry.Key) changed"
        }
    }
}

if ($Explain -or $MaxSteps) {
    if (!(Test-Path -LiteralPath $manifest -PathType Leaf)) {
        throw 'No Ninja graph to inspect. A first build needs a regular Build.bat run.'
    }
    if ($reasons.Count) {
        Write-Host "Configuration mismatch: $($reasons -join '; '). Preview is for the existing graph."
    }
    $report = Join-Path $buildRoot 'ninja-explain.txt'
    function Get-NinjaPreview([string]$Graph) {
        $ErrorActionPreference = 'Continue'
        $PSNativeCommandUseErrorActionPreference = $false
        $env:NINJA_STATUS = '[%f/%t] '
        & $ninja -C $build -f $Graph -n -d explain yuzu-cmd 2>&1 | ForEach-Object { $_.ToString() }
        if ($LASTEXITCODE -ne 0) { throw "Ninja preview exited with code $LASTEXITCODE." }
    }
    $plan = @(Get-NinjaPreview 'build.ninja')
    if (!$reasons.Count -and ($plan -match 'Re-checking globbed directories|VerifyGlobs\.cmake_force')) {
        # CONFIGURE_DEPENDS has an always-dirty check. In dry-run mode Ninja
        # cannot restat its output, so it stops at a speculative CMake rerun.
        # Settle only the manifest, then inspect the verified graph through
        # a temporary include so -n doesn't speculate about the same check.
        $plan | Set-Content -LiteralPath $report -Encoding UTF8
        Write-Host 'Checking CMake directory lists and refreshing build.ninja if needed.'
        Invoke-BuildTool $ninja @('-C',$build,'build.ninja')
        $wrapper = 'sds-preview-' + [Guid]::NewGuid().ToString('N') + '.ninja'
        $wrapperPath = Join-Path $build $wrapper
        try {
            [IO.File]::WriteAllText($wrapperPath, "include build.ninja`n", [Text.Encoding]::ASCII)
            $plan = @(Get-NinjaPreview $wrapper)
        } finally {
            Remove-Item -LiteralPath $wrapperPath -Force -ErrorAction SilentlyContinue
        }
    }
    $plan | Set-Content -LiteralPath $report -Encoding UTF8
    $tasks = @($plan | Where-Object { $_ -match '^\[\d+/\d+\]' })
    $regen = @($plan | Where-Object { $_ -match 'Re-running CMake|regenerate-during-build|rebuilding.*build\.ninja' })
    $idle = $plan -match 'no work to do'
    Write-Host "Ninja preview: $($tasks.Count) steps. Full explanation: $report"
    $tasks | Select-Object -First 16 | ForEach-Object { Write-Host $_ }
    if ($idle) { Write-Host 'Ninja reports no work to do.' }
    if ($regen.Count) { Write-Warning 'Ninja may regenerate the graph. This estimate is incomplete.' }
    if ($Explain) { return }
    if ($reasons.Count -or $regen.Count -or (!$tasks.Count -and !$idle) -or $tasks.Count -gt $MaxSteps) {
        throw "Incremental guard stopped before compiling. Limit $MaxSteps. Inspect $report and the configuration message."
    }
}

if ($reasons.Count) {
    Write-Host "Configuring CMake because $($reasons -join '; ')."
    $flags = @(
        '-S',$source,'-B',$build,'-G','Ninja',
        "-DCMAKE_MAKE_PROGRAM=$ninja",
        "-DCMAKE_C_COMPILER=$clang",
        "-DCMAKE_CXX_COMPILER=$clang"
    )
    foreach ($entry in $configuration.GetEnumerator()) {
        $flags += "-D$($entry.Key)=$($entry.Value)"
    }
    if ($fresh) { $flags = @('--fresh') + $flags }
    Invoke-BuildTool $cmake $flags
} else {
    Write-Host 'Using the existing CMake configuration and Ninja objects.'
}
Invoke-BuildTool $cmake @('--build',$build,'--target','yuzu-cmd','--parallel',[string]$Jobs)

$exe = Join-Path $build 'bin\eden-cli.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) {
    throw "The Windows CLI binary was not found at $exe."
}
$null = New-Item -ItemType Directory -Path $payload -Force
$exePath = Join-Path $payload 'eden-cli.exe'
Copy-Item -LiteralPath $exe -Destination $exePath -Force
$hash = (Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash
Set-Content -LiteralPath (Join-Path $payload 'eden-cli.sha256') -Value $hash -Encoding ASCII
Set-Content -LiteralPath (Join-Path $payload 'upstream-commit.txt') -Value $commit -Encoding ASCII
Set-Content -LiteralPath (Join-Path $payload 'sds-auto-graphics-v4.sha256') -Value $hash -Encoding ASCII
Set-Content -LiteralPath (Join-Path $payload 'sds-cadence-2x.sha256') -Value $hash -Encoding ASCII
Set-Content -LiteralPath (Join-Path $payload 'sds-race-metrics.sha256') -Value $hash -Encoding ASCII
Set-Content -LiteralPath (Join-Path $payload 'sds-shared-warmup.sha256') -Value $hash -Encoding ASCII
Set-Content -LiteralPath (Join-Path $payload 'sds-standalone-warmup.sha256') -Value $hash -Encoding ASCII
Set-Content -LiteralPath (Join-Path $payload 'sds-driver-cache-export.sha256') -Value $hash -Encoding ASCII
Set-Content -LiteralPath (Join-Path $payload 'sds-driver-cache-size.sha256') -Value $hash -Encoding ASCII
Set-Content -LiteralPath (Join-Path $payload 'sds-race-rearm.sha256') -Value $hash -Encoding ASCII
Set-Content -LiteralPath (Join-Path $payload 'sds-independent-speed-hud.sha256') -Value $hash -Encoding ASCII
Write-Host "Built $exePath"
Write-Host "SHA-256 $hash"
