param([ValidateRange(1,32)][int]$Jobs = 4)

$ErrorActionPreference = 'Stop'
$commit = 'c627f65fb3a63d90b5db27df540c524c05e1f86d'
$patches = @(
    (Join-Path $PSScriptRoot 'Eglantine-SDS-v1.2.1.patch')
    (Join-Path $PSScriptRoot 'Eglantine-SDS-Room-Routing.patch')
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
# Normalize each patch for the LF-only upstream checkout.
foreach ($patch in $patches) {
    $patchName = [IO.Path]::GetFileNameWithoutExtension($patch)
    $normalizedPatch = Join-Path $buildRoot "$patchName.lf.patch"
    $patchText = [IO.File]::ReadAllText($patch).Replace("`r`n", "`n")
    [IO.File]::WriteAllText($normalizedPatch, $patchText, [Text.UTF8Encoding]::new($false))
    $patchAlreadyApplied = & {
        $PSNativeCommandUseErrorActionPreference = $false
        & $git -c core.autocrlf=false -C $source apply --reverse --check --quiet $normalizedPatch
        $LASTEXITCODE -eq 0
    }
    if (!$patchAlreadyApplied) {
        Invoke-BuildTool $git @('-c','core.autocrlf=false','-C',$source,'apply','--check',$normalizedPatch)
        Invoke-BuildTool $git @('-c','core.autocrlf=false','-C',$source,'apply',$normalizedPatch)
    }
}

# Use the standalone SDL target with the upstream Windows ABI and bundled libraries.
$flags = @(
    '-S',$source,'-B',$build,'-G','Ninja',
    "-DCMAKE_MAKE_PROGRAM=$ninja",
    "-DCMAKE_C_COMPILER=$clang",
    "-DCMAKE_CXX_COMPILER=$clang",
    '-DCMAKE_BUILD_TYPE=Release',
    '-DENABLE_QT=OFF','-DYUZU_CMD=ON','-DYUZU_ROOM=OFF','-DYUZU_ROOM_STANDALONE=OFF',
    '-DYUZU_USE_BUNDLED_QT=OFF','-DYUZU_USE_BUNDLED_SDL3=ON',
    '-DYUZU_TESTS=OFF','-DBUILD_TESTING=OFF','-DENABLE_WERROR=OFF',
    '-DENABLE_LSFG=ON','-DENABLE_UPDATE_CHECKER=OFF','-DEGLANTINE_RELEASE_PLATFORM=windows-x86_64'
)
$cache = Join-Path $build 'CMakeCache.txt'
if (Test-Path -LiteralPath $cache -PathType Leaf) {
    $cachedCommand = Select-String -LiteralPath $cache -Pattern '^CMAKE_COMMAND:INTERNAL=(.+)$' |
        Select-Object -First 1
    if ($cachedCommand -and
        [IO.Path]::GetFullPath($cachedCommand.Matches[0].Groups[1].Value) -ine [IO.Path]::GetFullPath($cmake)) {
        $flags = @('--fresh') + $flags
    }
}
Invoke-BuildTool $cmake $flags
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
Write-Host "Built $exePath"
Write-Host "SHA-256 $hash"
