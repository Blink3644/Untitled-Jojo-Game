# Builds a Windows playtest zip: build\StandGame-<commit>.zip
# Easiest: double-click "Build Playtest.bat" in the project folder.
# Or: powershell -ExecutionPolicy Bypass -File tools\build_windows.ps1 [-Godot PATH] [-Pack DIR] [-NoPack]
#   -Godot  Godot 4.8 exe (default: $env:GODOT, "godot" on PATH, then the winget install)
#   -Pack   local character pack folder to bundle (default: .\character_pack if it exists)
# Downloads the Godot 4.8 Windows export templates the first time if they're missing.
param(
	[string]$Godot = "",
	[string]$Pack = "",
	[switch]$NoPack
)
$ErrorActionPreference = "Stop"
$GodotVersion = "4.8-stable"
$TemplateDirName = "4.8.stable"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

function Find-Godot {
	if ($Godot) { return $Godot }
	if ($env:GODOT) { return $env:GODOT }
	foreach ($name in @("godot", "godot4", "godot_console")) {
		$cmd = Get-Command $name -ErrorAction SilentlyContinue
		if ($cmd) { return $cmd.Source }
	}
	# winget keeps the real exe under its Packages folder; prefer the console build so output shows here.
	$pkgs = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages"
	if (Test-Path $pkgs) {
		$found = Get-ChildItem $pkgs -Recurse -Filter "Godot_v4.8*_win64_console.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
		if (-not $found) {
			$found = Get-ChildItem $pkgs -Recurse -Filter "Godot_v4.8*_win64.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
		}
		if ($found) { return $found.FullName }
	}
	throw "Can't find Godot 4.8. Pass -Godot C:\path\to\Godot_v4.8-stable_win64_console.exe"
}

function Ensure-Templates {
	$dir = Join-Path $env:APPDATA "Godot\export_templates\$TemplateDirName"
	if (Test-Path (Join-Path $dir "windows_release_x86_64.exe")) { return }
	Write-Host "== Export templates missing; downloading Godot $GodotVersion templates (about 1.3 GB, one time only)"
	New-Item -ItemType Directory -Force -Path $dir | Out-Null
	$tpz = Join-Path $env:TEMP "Godot_v$($GodotVersion)_export_templates.tpz"
	$url = "https://github.com/godotengine/godot/releases/download/$GodotVersion/Godot_v$($GodotVersion)_export_templates.tpz"
	$ProgressPreference = "SilentlyContinue"   # the progress bar makes Invoke-WebRequest very slow
	Invoke-WebRequest -Uri $url -OutFile $tpz
	Add-Type -AssemblyName System.IO.Compression.FileSystem
	$zip = [System.IO.Compression.ZipFile]::OpenRead($tpz)
	try {
		$wanted = @("version.txt", "windows_release_x86_64.exe", "windows_release_x86_64_console.exe",
			"windows_debug_x86_64.exe", "windows_debug_x86_64_console.exe")
		foreach ($entry in $zip.Entries) {
			if ($wanted -contains $entry.Name) {
				[System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $dir $entry.Name), $true)
			}
		}
	} finally {
		$zip.Dispose()
	}
	Remove-Item $tpz -ErrorAction SilentlyContinue
}

function Invoke-Godot([string[]]$GodotArgs) {
	# Start-Process -Wait also waits for the non-console Godot exe, which & would not.
	$quoted = $GodotArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }
	$p = Start-Process -FilePath $script:GodotExe -ArgumentList $quoted -NoNewWindow -Wait -PassThru
	if ($p.ExitCode -ne 0) { throw "Godot failed ($($p.ExitCode)): $($GodotArgs -join ' ')" }
}

$script:GodotExe = Find-Godot
Write-Host "== Using Godot: $script:GodotExe"
Ensure-Templates

if (-not $Pack -and (Test-Path (Join-Path $Root "character_pack"))) { $Pack = Join-Path $Root "character_pack" }
$commit = "local"
try {
	$rev = & git -C $Root rev-parse --short HEAD 2>&1
	if ($LASTEXITCODE -eq 0 -and $rev) { $commit = "$rev".Trim() }
} catch { }
$buildDir = Join-Path $Root "build"
$out = Join-Path $buildDir "StandGame"
$zipPath = Join-Path $buildDir "StandGame-$commit.zip"

New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
New-Item -ItemType File -Force -Path (Join-Path $buildDir ".gdignore") | Out-Null
if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Force -Path $out | Out-Null

Write-Host "== Importing project"
Invoke-Godot @("--headless", "--path", $Root, "--import")
Write-Host "== Running tests"
Invoke-Godot @("--headless", "--path", $Root, "--script", "res://tests/run_tests.gd")
Write-Host "== Exporting Windows build"
Invoke-Godot @("--headless", "--path", $Root, "--export-release", "Windows Desktop", (Join-Path $out "StandGame.exe"))
if (-not (Test-Path (Join-Path $out "StandGame.exe"))) { throw "Export failed: no StandGame.exe" }

if (-not $NoPack -and $Pack) {
	if (-not (Test-Path $Pack)) { throw "Character pack not found: $Pack" }
	Write-Host "== Bundling character pack from $Pack"
	$packOut = Join-Path $out "character_pack"
	New-Item -ItemType Directory -Force -Path $packOut | Out-Null
	Copy-Item -Path (Join-Path $Pack "*") -Destination $packOut -Recurse -Force
	Remove-Item (Join-Path $packOut ".gdignore") -ErrorAction SilentlyContinue
}

Copy-Item (Join-Path $Root "tools\playtest_readme.txt") (Join-Path $out "HOW TO PLAY.txt")
Set-Content -Path (Join-Path $out "version.txt") -Value $commit

if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
Compress-Archive -Path $out -DestinationPath $zipPath
Write-Host "== Done: $zipPath"
