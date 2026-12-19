# Builds a Windows playtest zip: build\StandGame-<commit>.zip
# Easiest: double-click "Build Playtest.bat" in the project folder.
# Or: powershell -ExecutionPolicy Bypass -File tools\build_windows.ps1 [-Godot PATH] [-Pack DIR] [-NoPack] [-Release]
#   -Godot  Godot 4.8 exe (default: $env:GODOT, "godot" on PATH, then the winget install)
#   -Pack   local character pack folder to bundle (default: .\character_pack if it exists)
#   -Release  also publish the zip as a GitHub prerelease (needs gh signed in; friends need repo access)
#   -Test NAME  publish it as a named test build instead ("Combat animations test"): players pick
#             it in the game's Versions card; the main release's players are never moved onto it
# Downloads the matching Godot export templates the first time if they're missing.
param(
	[string]$Godot = "",
	[string]$Pack = "",
	[switch]$NoPack,
	[switch]$Release,
	[string]$Test = ""
)
$ErrorActionPreference = "Stop"
if ($Test) {
	$Release = $true
	# "Combat animations test" -> "combat-animations"; the tag is test-<slug>-<commit>.
	$slug = ($Test.ToLower() -replace "[^a-z0-9]+", "-").Trim("-")
	$slug = ($slug -replace "-test$", "")
	if (-not $slug) { throw "-Test needs a name, like -Test ""Combat animations test""" }
}
$RequiredMinor = "4.8"
$Root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).Path

function Get-GodotCandidates {
	if ($Godot) { return @($Godot) }
	$list = @()
	if ($env:GODOT) { $list += $env:GODOT }
	foreach ($name in @("godot", "godot4", "godot_console")) {
		$cmd = Get-Command $name -ErrorAction SilentlyContinue
		if ($cmd) { $list += $cmd.Source }
	}
	$pkgs = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages"
	if (Test-Path -LiteralPath $pkgs) {
		$list += Get-ChildItem -LiteralPath $pkgs -Recurse -Filter "Godot_v$RequiredMinor*_win64*.exe" -ErrorAction SilentlyContinue |
			ForEach-Object { $_.FullName }
	}
	return $list
}

# Prefer the *_console.exe next to a GUI exe, so Godot's output shows in this window.
function Get-ConsoleSibling([string]$exe) {
	if ($exe -like "*_console.exe") { return $exe }
	# winget's "godot" alias is a symlink: follow it to the real exe first.
	$item = Get-Item -LiteralPath $exe -ErrorAction SilentlyContinue
	if ($item -and $item.LinkType -and $item.Target) {
		$target = @($item.Target)[0]
		if (-not [System.IO.Path]::IsPathRooted($target)) { $target = Join-Path $item.DirectoryName $target }
		$exe = $target
		if ($exe -like "*_console.exe") { return $exe }
	}
	$sibling = $exe -replace '\.exe$', '_console.exe'
	if (Test-Path -LiteralPath $sibling) { return $sibling }
	return $exe
}

# "4.8.stable.official.6b1d9928d" -> "4.8.stable" (the export template folder name).
function Get-GodotVersion([string]$exe) {
	try {
		$out = & $exe --version 2>$null | Select-Object -Last 1
	} catch {
		return ""
	}
	if (-not $out) { return "" }
	$parts = "$out".Trim().Split(".")
	$stable = [array]::IndexOf($parts, "stable")
	if ($stable -lt 2) { return "" }
	return ($parts[0..$stable] -join ".")
}

function Find-Godot {
	$tried = @()
	foreach ($candidate in Get-GodotCandidates) {
		$exe = Get-ConsoleSibling $candidate
		$version = Get-GodotVersion $exe
		$tried += "$exe ($version)"
		if ($version -like "$RequiredMinor.*stable" -or $version -like "$RequiredMinor.stable") {
			return @{ Exe = $exe; Version = $version }
		}
	}
	$msg = "Can't find Godot $RequiredMinor. Pass -Godot C:\path\to\Godot_v$RequiredMinor-stable_win64_console.exe"
	if ($tried.Count -gt 0) { $msg += "`nTried: " + ($tried -join "; ") }
	throw $msg
}

function Ensure-Templates([string]$version) {
	$dir = Join-Path $env:APPDATA "Godot\export_templates\$version"
	if (Test-Path -LiteralPath (Join-Path $dir "windows_release_x86_64.exe")) { return }
	# "4.8.stable" -> "4.8-stable", "4.8.1.stable" -> "4.8.1-stable" (GitHub release tag).
	$tag = $version -replace '\.stable$', '-stable'
	Write-Host "== Export templates missing; downloading Godot $tag templates (about 1.3 GB, one time only)"
	New-Item -ItemType Directory -Force -Path $dir | Out-Null
	$tpz = Join-Path $env:TEMP "Godot_v$($tag)_export_templates.tpz"
	$url = "https://github.com/godotengine/godot/releases/download/$tag/Godot_v$($tag)_export_templates.tpz"
	[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
	$ProgressPreference = "SilentlyContinue"   # the progress bar makes Invoke-WebRequest very slow
	Invoke-WebRequest -Uri $url -OutFile $tpz -UseBasicParsing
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
	Remove-Item -LiteralPath $tpz -ErrorAction SilentlyContinue
}

function Invoke-Godot([string[]]$GodotArgs) {
	# Start-Process -Wait also waits for a non-console Godot exe, which & would not.
	# Arguments with spaces get quoted. None of ours end in "\", which would break the quoting.
	$quoted = $GodotArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }
	$p = Start-Process -FilePath $script:GodotExe -ArgumentList $quoted -NoNewWindow -Wait -PassThru
	if ($p.ExitCode -ne 0) { throw "Godot failed ($($p.ExitCode)): $($GodotArgs -join ' ')" }
}

# Runs tests/run_tests.gd. A script that fails to compile there can still end in "0 failed"
# (Godot retries the load once the autoloads exist), so any SCRIPT ERROR stops the build too.
function Invoke-GodotTests {
	$errLog = Join-Path ([System.IO.Path]::GetTempPath()) "standgame_tests_stderr.txt"
	$p = Start-Process -FilePath $script:GodotExe -ArgumentList @("--headless", "--path", ('"' + $Root + '"'), "--script", "res://tests/run_tests.gd") `
		-NoNewWindow -Wait -PassThru -RedirectStandardError $errLog
	Get-Content -LiteralPath $errLog | ForEach-Object { Write-Host $_ }
	if ($p.ExitCode -ne 0) { throw "Tests failed ($($p.ExitCode))" }
	if (Select-String -LiteralPath $errLog -Pattern "SCRIPT ERROR" -SimpleMatch -Quiet) {
		throw "A script failed to compile while running the tests (see SCRIPT ERROR above)"
	}
}

$found = Find-Godot
$script:GodotExe = $found.Exe
Write-Host "== Using Godot $($found.Version): $script:GodotExe"
Ensure-Templates $found.Version

$defaultPack = Join-Path $Root "character_pack"
if (Test-Path -LiteralPath $defaultPack) {
	# Keep the editor from importing the pack's models.
	New-Item -ItemType File -Force -Path (Join-Path $defaultPack ".gdignore") | Out-Null
	if (-not $Pack) { $Pack = $defaultPack }
}
$commit = "local"
try {
	$rev = & git -C $Root describe --always --dirty 2>&1
	if ($LASTEXITCODE -eq 0 -and $rev) { $commit = "$rev".Trim() }
} catch { }
function Get-ReleaseTag {
	if ($Test) { return "test-$slug-$commit" }
	return "playtest-$commit"
}
# Main releases are titled after their update ("Update 9"), read back from the changelog.
function Get-ReleaseTitle {
	if ($Test) { return $Test }
	$json = Get-Content -LiteralPath (Join-Path $out "changelog.json") -Raw | ConvertFrom-Json
	if ($json.build.title) { return $json.build.title }
	return "Playtest $commit"
}
$buildDir = Join-Path $Root "build"
$out = Join-Path $buildDir "StandGame"
$zipPath = Join-Path $buildDir "StandGame-$commit.zip"

New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
New-Item -ItemType File -Force -Path (Join-Path $buildDir ".gdignore") | Out-Null
if (Test-Path -LiteralPath $out) {
	try {
		Remove-Item -LiteralPath $out -Recurse -Force
	} catch {
		throw "Can't clear $out. Close the game if it's running (and wait for OneDrive to finish syncing), then try again."
	}
}
New-Item -ItemType Directory -Force -Path $out | Out-Null

# The changelog sorts notes into releases by the playtest-* tags, so get every tag first.
if ($Release) { & git -C $Root fetch --quiet --tags origin }
$releaseNotes = Join-Path $buildDir "release_notes.md"

Write-Host "== Importing project"
Invoke-Godot @("--headless", "--path", $Root, "--import")
Write-Host "== Running tests"
Invoke-GodotTests
Write-Host "== Baking the network fingerprint"
Invoke-Godot @("--headless", "--path", $Root, "--script", "res://tools/write_net_fingerprint.gd")
Write-Host "== Exporting Windows build"
Invoke-Godot @("--headless", "--path", $Root, "--export-release", "Windows Desktop", (Join-Path $out "StandGame.exe"))
if (-not (Test-Path -LiteralPath (Join-Path $out "StandGame.exe"))) { throw "Export failed: no StandGame.exe" }

Write-Host "== Writing the What's new changelog"
$changelogArgs = @("--headless", "--path", $Root, "--script", "res://tools/make_changelog.gd", "--",
	"--out=$(Join-Path $out 'changelog.json')", "--notes=$releaseNotes")
if ($Release) { $changelogArgs += "--version=$(Get-ReleaseTag)" }
if ($Test) { $changelogArgs += "--title=$Test" }
Invoke-Godot $changelogArgs

if (-not $NoPack -and $Pack) {
	if (-not (Test-Path -LiteralPath $Pack)) { throw "Character pack not found: $Pack" }
	if (-not (Test-Path -LiteralPath (Join-Path $Pack "CREDITS.md"))) {
		throw "The character pack needs a CREDITS.md listing each model's author and license (CC-BY requires credit)."
	}
	Write-Host "== Bundling character pack from $Pack"
	$packOut = Join-Path $out "character_pack"
	New-Item -ItemType Directory -Force -Path $packOut | Out-Null
	Get-ChildItem -LiteralPath $Pack -Force | Copy-Item -Destination $packOut -Recurse -Force
	Remove-Item -LiteralPath (Join-Path $packOut ".gdignore") -ErrorAction SilentlyContinue
}

Copy-Item -LiteralPath (Join-Path $Root "tools\playtest_readme.txt") -Destination (Join-Path $out "HOW TO PLAY.txt")
Copy-Item -LiteralPath (Join-Path $Root "tools\safe_mode.bat") -Destination (Join-Path $out "Safe Mode.bat")
$crashCfg = Join-Path $Root "crash_report.cfg"
if (Test-Path -LiteralPath $crashCfg) {
	Copy-Item -LiteralPath $crashCfg -Destination (Join-Path $out "crash_report.cfg")
	Write-Host "== Crash reports go to the webhook in crash_report.cfg"
}
# Release builds carry their tag, which turns on auto-update; local builds carry the commit.
$versionText = $commit
if ($Release) { $versionText = Get-ReleaseTag }
Set-Content -LiteralPath (Join-Path $out "version.txt") -Value $versionText

if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
Compress-Archive -LiteralPath $out -DestinationPath $zipPath
Write-Host "== Done: $zipPath"

if ($Release) {
	if ($commit -like "*-dirty" -or $commit -eq "local") {
		throw "Commit your changes before publishing a release (this build is '$commit')."
	}
	$tag = Get-ReleaseTag
	# Release text: this update's What's new notes, then how to install.
	Add-Content -LiteralPath $releaseNotes -Value "`n`nDownload the zip, right-click > Extract All, run StandGame.exe. See HOW TO PLAY.txt inside."
	Write-Host "== Publishing GitHub prerelease $tag"
	# The release tag is created on GitHub at this commit, so the commit must already be pushed.
	& git -C $Root fetch --quiet origin
	$onRemote = & git -C $Root branch -r --contains HEAD
	if (-not $onRemote) { throw "Push this commit to GitHub first (git push), then run -Release again." }
	& gh release create $tag $zipPath --repo Blink3644/untitled-jojo-game --target (git -C $Root rev-parse HEAD) --prerelease --title (Get-ReleaseTitle) --notes-file $releaseNotes
	if ($LASTEXITCODE -ne 0) { throw "gh release create failed" }
}
