param(
	[string]$LuaDir = $env:LUA51_DIR
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Find-Tool([string]$name) {
	if ($LuaDir) {
		$candidate = Join-Path $LuaDir $name
		if (Test-Path $candidate) { return $candidate }
	}
	$command = Get-Command $name -ErrorAction SilentlyContinue
	if ($command) { return $command.Source }
	return $null
}

$luac = Find-Tool "luac5.1.exe"
$lua = Find-Tool "lua5.1.exe"
if (-not $luac -or -not $lua) {
	throw "Lua 5.1 not found. Put luac5.1.exe and lua5.1.exe on PATH or set LUA51_DIR."
}

$failed = $false

Write-Output "== Syntax =="
$luaFiles = (Get-ChildItem -Filter *.lua | ForEach-Object { $_.Name }) +
	(Get-ChildItem tests -Filter *.lua | ForEach-Object { "tests\$($_.Name)" })
foreach ($file in $luaFiles) {
	& $luac -p $file
	if ($LASTEXITCODE -ne 0) {
		Write-Output "FAIL syntax: $file"
		$failed = $true
	} else {
		Write-Output "ok $file"
	}
}

Write-Output "== Tests =="
$commands = @(
	@("tests\run.lua"),
	@("tests\test_engine.lua", "Stonks_Engine.lua"),
	@("tests\test_scanner.lua"),
	@("tests\smoke_addon.lua")
)
foreach ($cmd in $commands) {
	& $lua @cmd
	if ($LASTEXITCODE -ne 0) {
		Write-Output "FAIL tests: $($cmd -join ' ')"
		$failed = $true
	}
}

Write-Output "== ASCII source check =="
$sourceFiles = @("SuppleForever.toc", "README.md", "LICENSE", "CHANGELOG.md") +
	(Get-ChildItem -Filter *.lua | ForEach-Object { $_.Name }) +
	(Get-ChildItem tests, tools -File | ForEach-Object { $_.FullName.Substring($root.Length + 1) })
$asciiOk = $true
foreach ($file in $sourceFiles) {
	$bytes = [System.IO.File]::ReadAllBytes((Join-Path $root $file))
	$bad = $bytes | Where-Object { $_ -gt 127 }
	if ($bad) {
		Write-Output "FAIL non-ASCII bytes in $file"
		$asciiOk = $false
		$failed = $true
	}
}
if ($asciiOk) { Write-Output "all ASCII" }

Write-Output "== Version consistency =="
$tocVersion = (Select-String -Path "SuppleForever.toc" -Pattern '^## Version:\s*(.+)$').Matches[0].Groups[1].Value.Trim()
if (-not (Select-String -Path "README.md" -Pattern ("Version " + [regex]::Escape($tocVersion) + "\.") -Quiet)) {
	Write-Output "FAIL README.md does not state version $tocVersion"
	$failed = $true
} else {
	Write-Output "ok version $tocVersion in TOC and README"
}

if ($failed) {
	Write-Output "CHECK FAILED"
	exit 1
}
Write-Output "CHECK PASSED"
