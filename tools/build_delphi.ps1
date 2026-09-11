param(
    [string]$Project = (Join-Path $PSScriptRoot '..\ESPFlashTool\ESPFlashTool.dproj'),
    [ValidateSet('Debug', 'Release')]
    [string]$Config = 'Release',
    [ValidateSet('Win32')]
    [string]$Platform = 'Win32',
    [string]$CompilerRoot,
    [switch]$RunTests
)

$ErrorActionPreference = 'Stop'

function Get-CompilerCandidates {
    $roots = New-Object System.Collections.Generic.List[string]

    if ($CompilerRoot) {
        $roots.Add($CompilerRoot)
    }

    if ($env:BDS) {
        $roots.Add($env:BDS)
    }

    foreach ($pattern in @(
        'Y:\Studio\*',
        'C:\Program Files (x86)\Embarcadero\Studio\*',
        'C:\Program Files\Embarcadero\Studio\*'
    )) {
        Get-ChildItem -Path $pattern -ErrorAction SilentlyContinue | Where-Object { $_.PSIsContainer } | ForEach-Object {
            $roots.Add($_.FullName)
        }
    }

    $roots |
        Where-Object { $_ -and (Test-Path (Join-Path $_ 'bin\dcc32.exe')) } |
        Sort-Object -Unique |
        ForEach-Object {
            $dcc32 = Join-Path $_ 'bin\dcc32.exe'
            $info = (Get-Item $dcc32).VersionInfo
            $productVersionText = if ($info.ProductVersion) { $info.ProductVersion } else { $info.FileVersion }
            $compilerVersionText = ''
            try {
                $compilerVersionText = (& $dcc32 '--version' 2>$null | Select-Object -First 1)
            } catch {
            }
            $version = [version]'0.0'
            try {
                $version = [version]($compilerVersionText -replace '.*version\s+', '' -replace '[^0-9\.].*$', '')
            } catch {
                try {
                    $version = [version]($productVersionText -replace '[^0-9\.].*$', '')
                } catch {
                }
            }
            if (-not $compilerVersionText) {
                $compilerVersionText = $productVersionText
            }

            [pscustomobject]@{
                Root = $_
                Dcc32 = $dcc32
                Version = $version
                VersionText = $compilerVersionText
            }
        } |
        Sort-Object Version -Descending
}

function Ensure-UserBuildConfig {
    param(
        [Parameter(Mandatory = $true)]
        [string]$StudioRoot
    )

    $studioVersion = Split-Path $StudioRoot -Leaf
    $envOptionsDir = Join-Path $env:APPDATA ("Embarcadero\BDS\" + $studioVersion)
    $envOptionsPath = Join-Path $envOptionsDir 'EnvOptions.proj'

    if (-not (Test-Path $envOptionsPath)) {
        New-Item -ItemType Directory -Path $envOptionsDir -Force | Out-Null
        @'
<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
</Project>
'@ | Set-Content -Path $envOptionsPath -Encoding UTF8
    }
}

$projectPath = [System.IO.Path]::GetFullPath((Resolve-Path $Project).Path)
$candidates = @(Get-CompilerCandidates)
if ($candidates.Count -eq 0) {
    throw '未找到 Delphi 编译器。请设置 -CompilerRoot 或安装 RAD Studio/Delphi。'
}

$selected = $candidates[0]
Ensure-UserBuildConfig -StudioRoot $selected.Root

$env:BDS = $selected.Root
$env:BDSINCLUDE = Join-Path $selected.Root 'include'
$env:BDSCOMMONDIR = Join-Path $env:PUBLIC ('Documents\Embarcadero\Studio\' + (Split-Path $selected.Root -Leaf))
$env:FrameworkDir = 'C:\Windows\Microsoft.NET\Framework\v4.0.30319'
$env:FrameworkVersion = 'v4.5'
$env:LANGDIR = 'EN'
$env:PATH = (Join-Path $selected.Root 'bin') + ';' + (Join-Path $selected.Root 'bin64') + ';' + $env:PATH

$msbuild = Join-Path $env:FrameworkDir 'MSBuild.exe'
if (-not (Test-Path $msbuild)) {
    throw "未找到 MSBuild: $msbuild"
}

Write-Host ("编译器目录: " + $selected.Root)
Write-Host ("编译器: " + $selected.Dcc32)
Write-Host ("版本: " + $selected.VersionText)
Write-Host ("项目: " + $projectPath)
Write-Host ("配置: " + $Config + ' / ' + $Platform)

$projectDirectory = Split-Path $projectPath -Parent
$outputExe = Join-Path $projectDirectory (([System.IO.Path]::GetFileNameWithoutExtension($projectPath)) + '.exe')
$oldProcesses = @(Get-Process -Name ([System.IO.Path]::GetFileNameWithoutExtension($outputExe)) -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -and [string]::Equals($_.Path, $outputExe, [StringComparison]::OrdinalIgnoreCase) })
foreach ($oldProcess in $oldProcesses) {
    Write-Host ("关闭旧进程: " + $oldProcess.Id + ' ' + $oldProcess.Path)
    Stop-Process -Id $oldProcess.Id -Force -ErrorAction Stop
    if (-not $oldProcess.WaitForExit(5000)) {
        throw '旧进程未退出，编译已停止。'
    }
}

Push-Location (Split-Path $projectPath -Parent)
try {
    & $msbuild $projectPath '/t:Rebuild' "/p:Config=$Config" "/p:Platform=$Platform" '/nologo'
    $buildExitCode = $LASTEXITCODE
} finally {
    Pop-Location
}
if ($buildExitCode -ne 0) {
    exit $buildExitCode
}

if ($RunTests) {
    $repositoryDirectory = Split-Path $PSScriptRoot -Parent
    $testDirectory = Join-Path $repositoryDirectory 'tests'
    $testOutput = Join-Path $repositoryDirectory 'Win32\Tests'
    New-Item -ItemType Directory -Path $testOutput -Force | Out-Null
    Push-Location $testDirectory
    try {
        foreach ($testName in @('FirmwareAnalyzerTests', 'FirmwareUITests', 'SerialWorkbenchTests', 'SerialUITests')) {
            Write-Host ("运行测试: " + $testName)
            & $selected.Dcc32 '-B' '-$R+' '-$Q+' ("-E" + $testOutput) ("-N0" + $testOutput) (Join-Path $testDirectory ($testName + '.dpr'))
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            & (Join-Path $testOutput ($testName + '.exe'))
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
    } finally {
        Pop-Location
    }
}
