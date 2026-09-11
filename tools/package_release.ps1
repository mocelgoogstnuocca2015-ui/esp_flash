param(
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version = '1.0.0'
)

$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$exe = Join-Path $root 'ESPFlashTool\ESPFlashTool.exe'
if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
    throw '未找到程序，请先执行 build_delphi.ps1 -RunTests。'
}

$name = 'ESPFlashTool-v' + $Version + '-windows-x86'
$dist = Join-Path $root 'dist'
$package = Join-Path $dist $name
$archive = Join-Path $dist ($name + '.zip')
$sums = Join-Path $dist ('SHA256SUMS-v' + $Version + '.txt')
if ((Test-Path -LiteralPath $package) -or (Test-Path -LiteralPath $archive) -or (Test-Path -LiteralPath $sums)) {
    throw '目标发布目录或文件已存在，请保留已有文件并选择新的版本号。'
}

# 按清单打包，禁止递归复制运行目录中的配置、录制与下载缓存。
$files = @{
    'ESPFlashTool\ESPFlashTool.exe' = 'ESPFlashTool.exe'
    'README.md' = 'README.md'
    'BUILDING.md' = 'BUILDING.md'
    'CHANGELOG.md' = 'CHANGELOG.md'
    'LICENSE' = 'LICENSE'
    'THIRD_PARTY_NOTICES.md' = 'THIRD_PARTY_NOTICES.md'
    'ESPFlashTool\README.md' = 'ESPFlashTool\README.md'
    'ESPFlashTool\assets\icon_preview\app_icon_128.png' = 'ESPFlashTool\assets\icon_preview\app_icon_128.png'
}
foreach ($source in $files.Keys) {
    $destination = Join-Path $package $files[$source]
    New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $root $source) -Destination $destination
}

Compress-Archive -LiteralPath $package -DestinationPath $archive -CompressionLevel Optimal
$lines = @(
    ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() + '  ' + (Split-Path $archive -Leaf))
    ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() + '  ' + $name + '/ESPFlashTool.exe')
)
[IO.File]::WriteAllLines($sums, $lines, (New-Object Text.UTF8Encoding($false)))
Write-Host ('发布包: ' + $archive)
Write-Host ('校验文件: ' + $sums)
Write-Host '仅包含程序、中文文档、图标与许可证，不包含运行配置和原始设备数据。'
