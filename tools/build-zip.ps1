param(
	[string]$Version,
	[switch]$AllowDirty
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if (-not $Version) {
	$Version = (Select-String -Path "SuppleForever.toc" -Pattern '^## Version:\s*(.+)$').Matches[0].Groups[1].Value.Trim()
}

$dirty = git status --porcelain --untracked-files=normal
if ($dirty -and -not $AllowDirty) {
	Write-Output "Refusing to build: the working tree has uncommitted changes."
	$dirty | ForEach-Object { Write-Output "  $_" }
	Write-Output "Commit first, or pass -AllowDirty for a local test build."
	exit 1
}

$files = @(
	"SuppleForever.toc", "Icon.tga",
	"Stonks_Engine.lua", "Crafter_Core.lua", "Crafter_UI.lua",
	"Stonks_Core.lua", "Stonks_Recipes.lua", "Stonks_Scanner.lua",
	"Stonks_UI.lua", "Talents_Core.lua", "Talents_UI.lua",
	"QuestSparkles_Core.lua", "QuestSparkles_UI.lua",
	"BagMarkers_Core.lua", "BagMarkers_UI.lua", "BagPositioning.lua",
	"QuickActions.lua", "Options.lua", "Bridge.lua",
	"README.md", "CHANGELOG.md", "LICENSE"
)
foreach ($file in $files) {
	if (-not (Test-Path (Join-Path $root $file))) { throw "Missing release file: $file" }
}

$distDir = Join-Path $root "dist"
if (-not (Test-Path $distDir)) { New-Item -ItemType Directory -Path $distDir | Out-Null }

$zipName = "SuppleForever-$Version.zip"
$zipPath = Join-Path $distDir $zipName
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$archive = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
	foreach ($file in $files) {
		$source = Join-Path $root $file
		$entryName = "SuppleForever/$file"
		[System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
			$archive, $source, $entryName, [System.IO.Compression.CompressionLevel]::Optimal
		) | Out-Null
	}
} finally {
	$archive.Dispose()
}

# Read the archive back and confirm its layout before hashing it.
$check = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
try {
	$names = @($check.Entries | ForEach-Object { $_.FullName })
	foreach ($expected in ($files | ForEach-Object { "SuppleForever/$_" })) {
		if ($names -notcontains $expected) { throw "Zip verification failed: missing $expected" }
	}
	if ($names.Count -ne $files.Count) { throw "Zip verification failed: unexpected entry count" }
	Write-Output "Zip contents:"
	$check.Entries | ForEach-Object { Write-Output ("  {0} ({1} bytes)" -f $_.FullName, $_.Length) }
} finally {
	$check.Dispose()
}

$hash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
$shaPath = "$zipPath.sha256"
$shaLine = "$hash  $zipName"
[System.IO.File]::WriteAllText($shaPath, $shaLine + "`n", (New-Object System.Text.UTF8Encoding($false)))

Write-Output "Built: $zipPath"
Write-Output "SHA-256: $hash"
