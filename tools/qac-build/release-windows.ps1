# QAC, for a release: makes "Install Guard and Guide <version>.exe" signed with Microsoft
# Artifact Signing (tools\signing\sign-windows.ps1), app and installer both, from the last commit.
#   powershell -ExecutionPolicy Bypass -File tools\qac-build\release-windows.ps1 [-Out Release]
# It builds in a temporary copy of the commit (git archive), so the signed programs never land in the
# repository: a signature names the person it was issued to, and the tests refuse a signed program
# in git. It refuses to run while tracked files have changes that are not committed, so what it signs
# is what the commit holds. Sign in first (see tools\signing\sign-windows.ps1).
# <Out> is taken from the repository folder when it is not a full path; inside the repository only
# Release (which git ignores) may hold it.
# Pure ASCII.
param(
    [string]$Out = 'Release'
)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Split-Path -Parent (Split-Path -Parent $PSScriptRoot))).TrimEnd('\')
if (-not [IO.Path]::IsPathRooted($Out)) { $Out = Join-Path $repo $Out }
$Out = [IO.Path]::GetFullPath($Out).TrimEnd('\')
$inRepo = ($Out -ieq $repo) -or $Out.StartsWith($repo + '\', [StringComparison]::OrdinalIgnoreCase)
$inRelease = ($Out -ieq "$repo\Release") -or $Out.StartsWith("$repo\Release\", [StringComparison]::OrdinalIgnoreCase)
if ($inRepo -and -not $inRelease) { throw 'Out must be outside the repository, or in its Release folder (which git ignores).' }

$changed = @(git -C $repo status --porcelain --untracked-files=no)
if ($LASTEXITCODE) { throw 'git status failed.' }
if ($changed.Count) { throw "Commit or put away the changes first: a release is built from the last commit.`n" + ($changed -join "`n") }

$stage = Join-Path ([IO.Path]::GetTempPath()) ('qac-release-' + [Guid]::NewGuid().ToString('N').Substring(0, 12))
try {
    [void][IO.Directory]::CreateDirectory($stage)
    $zip = Join-Path $stage 'source.zip'
    git -C $repo archive --format=zip -o $zip HEAD
    if ($LASTEXITCODE) { throw 'git archive failed.' }
    $src = Join-Path $stage 'source'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $src)

    $version = ([IO.File]::ReadAllText((Join-Path $src 'VERSION'))).Trim()
    if ($version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') { throw "VERSION is not a version: $version" }
    & (Join-Path $src 'tools\qac-launcher\build.ps1') -Sign
    & (Join-Path $src 'tools\qac-installer\build.ps1') -Sign
    # (Without -Sign the build puts "(not signed)" in the name.)
    $name = 'Install Guard and Guide ' + $version + '.exe'
    $built = Join-Path $src ('apps\install\' + $name)
    $s = Get-AuthenticodeSignature -LiteralPath $built
    if ($s.Status -ne 'Valid') { throw "The installer is not validly signed ($($s.Status))." }

    [void][IO.Directory]::CreateDirectory($Out)
    Copy-Item -LiteralPath $built -Destination (Join-Path $Out $name) -Force
    Write-Host ("Made {0}, signed by {1}" -f (Join-Path $Out $name), $s.SignerCertificate.Subject)
}
finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
