# Builds Windows release artifacts: portable .zip and WiX 3.14 .msi installer + SHA-256 checksums.
# Bundles goggles-link.exe, goggles-link-window.exe, sgl-capture-win.exe, assets/ (14 languages + community + analog),
# and goggles-mods/dist/.
# Part of Shramko Goggles Link (AGPL-3.0-or-later).
param(
    [string]$OutDir = "release-out",
    [switch]$SkipBuild
)
$ErrorActionPreference = "Stop"

$Root = (Resolve-Path "$PSScriptRoot\..\..").Path
$Version = (Get-Content "$Root\VERSION" -Raw).Trim()
$Stage = Join-Path $Root "build-win-stage"
$OutPath = if ([System.IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $Root $OutDir }

if (Test-Path $Stage) { Remove-Item -Recurse -Force $Stage }
New-Item -ItemType Directory -Force -Path $Stage, $OutPath | Out-Null

if (-not $SkipBuild) {
    Write-Host "== Building goggles-link.exe (release)"
    swift build --package-path "$Root\windows-app" -c release
    if ($LASTEXITCODE) { throw "windows-app release build failed ($LASTEXITCODE)" }

    Write-Host "== Building goggles-link-window.exe (release)"
    swift build --package-path "$Root\windows-app\ui" -c release
    if ($LASTEXITCODE) { throw "windows-app/ui release build failed ($LASTEXITCODE)" }

    Write-Host "== Building sgl-capture-win.exe"
    powershell -ExecutionPolicy Bypass -File "$Root\windows-native\build.ps1" -Out "$Stage\sgl-capture-win.exe"
    if ($LASTEXITCODE) { throw "sgl-capture-win build failed ($LASTEXITCODE)" }
}

$CliBin = (swift build --package-path "$Root\windows-app" -c release --show-bin-path).Trim()
$UiBin = (swift build --package-path "$Root\windows-app\ui" -c release --show-bin-path).Trim()

Copy-Item "$CliBin\goggles-link.exe" "$Stage\"
Copy-Item "$UiBin\goggles-link-window.exe" "$Stage\"
# Copy any companion Swift/SwiftCrossUI runtime DLLs next to the executables
Get-ChildItem -Path $CliBin, $UiBin -Filter "*.dll" -ErrorAction SilentlyContinue | ForEach-Object {
    Copy-Item $_.FullName "$Stage\" -Force
}
if ($env:SDKROOT) {
    $RuntimeBin = Join-Path (Split-Path (Split-Path $env:SDKROOT -Parent) -Parent) "Runtimes"
    Get-ChildItem -Path $RuntimeBin -Recurse -Filter "*.dll" -ErrorAction SilentlyContinue | ForEach-Object {
        Copy-Item $_.FullName "$Stage\" -Force
    }
}
Copy-Item -Recurse "$Root\assets" "$Stage\assets"
New-Item -ItemType Directory -Force -Path "$Stage\goggles-mods" | Out-Null
Copy-Item -Recurse "$Root\goggles-mods\dist" "$Stage\goggles-mods\dist"
Copy-Item "$Root\VERSION", "$Root\LICENSE", "$Root\NOTICE" "$Stage\"

$ZipName = "ShramkoGogglesLink-$Version-Windows-x64-portable.zip"
$ZipPath = Join-Path $OutPath $ZipName
if (Test-Path $ZipPath) { Remove-Item -Force $ZipPath }
Write-Host "== Creating $ZipName"
Compress-Archive -Path "$Stage\*" -DestinationPath $ZipPath -CompressionLevel Optimal

$Artifacts = @($ZipPath)

# Build .msi installer via WiX Toolset v3.14 (pre-installed on GitHub windows-2022 runners).
$WixBin = "${env:WIX}bin"
if (-not (Test-Path "$WixBin\candle.exe")) {
    $WixBin = "C:\Program Files (x86)\WiX Toolset v3.14\bin"
}
if (Test-Path "$WixBin\candle.exe") {
    $MsiName = "ShramkoGogglesLink-$Version-Windows-x64.msi"
    $MsiPath = Join-Path $OutPath $MsiName
    $Work = Join-Path $Root "build-win-wix"
    if (Test-Path $Work) { Remove-Item -Recurse -Force $Work }
    New-Item -ItemType Directory -Force -Path $Work | Out-Null

    Write-Host "== Building $MsiName via WiX"
    & "$WixBin\heat.exe" dir $Stage -cg StagedFiles -dr INSTALLFOLDER -gg -g1 -sfrag -srd -sreg -var var.StageDir -out "$Work\files.wxs"
    if ($LASTEXITCODE) { throw "WiX heat failed" }
    & "$WixBin\candle.exe" -arch x64 "-dAppVersion=$Version" "-dStageDir=$Stage" -out "$Work\" "$PSScriptRoot\GogglesLink.wxs" "$Work\files.wxs"
    if ($LASTEXITCODE) { throw "WiX candle failed" }
    & "$WixBin\light.exe" -ext WixUIExtension -out $MsiPath "$Work\GogglesLink.wixobj" "$Work\files.wixobj"
    if ($LASTEXITCODE) { throw "WiX light failed" }
    $Artifacts += $MsiPath
} else {
    Write-Warning "WiX Toolset not found; skipping .msi installer (portable ZIP was built)."
}

$SumFile = Join-Path $OutPath "SHA256SUMS-Windows-x64.txt"
$Lines = foreach ($f in $Artifacts) {
    $h = (Get-FileHash -Algorithm SHA256 $f).Hash.ToLowerInvariant()
    "$h  $(Split-Path -Leaf $f)"
}
Set-Content -Path $SumFile -Value $Lines -Encoding ascii
Write-Host "== Windows release complete:"
$Lines | ForEach-Object { Write-Host "   $_" }
