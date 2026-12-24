# Guard & Guide, for a release: makes "Install Guard and Guide for Mac <version>.zip", signed with the Developer ID
# and notarized by Apple, from the last commit.
#   powershell -ExecutionPolicy Bypass -File tools\qac-build\release-mac.ps1 [-Out Release] [-Mac mac]
# It takes a copy of the commit (git archive) into a temporary folder and puts the Mac installer
# together there with that copy's build.ps1, copies it to the build Mac (ssh host -Mac, default
# "mac") into a folder of its own under /tmp, runs the copy's apps/mac/sign-release.sh there (with
# apps/mac/QAC.entitlements) in an interactive ssh session (the Mac asks for its login password once,
# to unlock its keychain; nothing here sees or keeps it), fetches the zip into <Out>, and removes the
# temporary folders on both sides. It refuses to run while tracked files have changes that are not
# committed, so what it signs is what the commit holds.
# <Out> is taken from the repository folder when it is not a full path; inside the repository only
# Release (which git ignores) may hold it: a signed zip names its signer and is never committed.
# QAC_MAC_SIGN_ID and QAC_NOTARY_PROFILE, when set here, are passed on (see sign-release.sh).
# Pure ASCII.
param(
    [string]$Out = 'Release',
    [string]$Mac = 'mac'
)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Split-Path -Parent (Split-Path -Parent $PSScriptRoot))).TrimEnd('\')
if (-not [IO.Path]::IsPathRooted($Out)) { $Out = Join-Path $repo $Out }
$Out = [IO.Path]::GetFullPath($Out).TrimEnd('\')
$inRepo = ($Out -ieq $repo) -or $Out.StartsWith($repo + '\', [StringComparison]::OrdinalIgnoreCase)
$inRelease = ($Out -ieq "$repo\Release") -or $Out.StartsWith("$repo\Release\", [StringComparison]::OrdinalIgnoreCase)
if ($inRepo -and -not $inRelease) { throw 'Out must be outside the repository, or in its Release folder (which git ignores).' }
if ($Mac -notmatch '^[A-Za-z0-9][A-Za-z0-9._@-]*\z') { throw 'Mac must be an ssh host name.' }
$envs = ''
foreach ($n in 'QAC_MAC_SIGN_ID', 'QAC_NOTARY_PROFILE') {
    $v = [Environment]::GetEnvironmentVariable($n)
    if ($v) {
        if ($v -notmatch '^[A-Za-z0-9._-]+\z') { throw "$n may hold only letters, digits, dots, dashes and underscores." }
        $envs += "$n=$v "
    }
}

$changed = @(git -C $repo status --porcelain --untracked-files=no)
if ($LASTEXITCODE) { throw 'git status failed.' }
if ($changed.Count) { throw "Commit or put away the changes first: a release is built from the last commit.`n" + ($changed -join "`n") }

function Invoke-Native([string]$What, [scriptblock]$Run) {
    & $Run
    if ($LASTEXITCODE) { throw "$What failed ($LASTEXITCODE)." }
}

$stage = Join-Path ([IO.Path]::GetTempPath()) ('qac-release-' + [Guid]::NewGuid().ToString('N').Substring(0, 12))
$remote = '/tmp/qac-release-' + [Guid]::NewGuid().ToString('N').Substring(0, 12)
$inst = 'Install Guard & Guide.app'
$madeRemote = $false
try {
    [void][IO.Directory]::CreateDirectory($stage)
    $zip = Join-Path $stage 'source.zip'
    Invoke-Native 'git archive' { git -C $repo archive --format=zip -o $zip HEAD }
    $src = Join-Path $stage 'source'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $src)
    $version = ([IO.File]::ReadAllText((Join-Path $src 'VERSION'))).Trim()
    if ($version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+\z') { throw "VERSION is not a version: $version" }

    & (Join-Path $src 'tools\qac-build\build.ps1') -Out (Join-Path $stage 'out') -Apps Mac
    $built = Join-Path $stage "out\Guard and Guide\$inst"
    if (-not (Test-Path -LiteralPath $built)) { throw "build.ps1 made no $inst." }

    Invoke-Native 'Making the folder on the Mac' { ssh -o BatchMode=yes $Mac "mkdir -p $remote/in && chmod 700 $remote" }
    $madeRemote = $true
    Invoke-Native 'Copying the installer to the Mac' { scp -q -r -o BatchMode=yes $built "${Mac}:$remote/in/" }
    Invoke-Native 'Copying sign-release.sh to the Mac' { scp -q -o BatchMode=yes (Join-Path $src 'apps\mac\sign-release.sh') "${Mac}:$remote/sign-release.sh" }
    Invoke-Native 'Copying QAC.entitlements to the Mac' { scp -q -o BatchMode=yes (Join-Path $src 'apps\mac\QAC.entitlements') "${Mac}:$remote/QAC.entitlements" }

    # line ends: a Windows checkout may have given the script CRLF
    $cmd = "tr -d '\r' < $remote/sign-release.sh > $remote/sign.sh && ${envs}bash $remote/sign.sh '$remote/in/$inst' $remote/out.zip"
    Invoke-Native 'Signing and notarizing on the Mac' { ssh -t $Mac $cmd }

    [void][IO.Directory]::CreateDirectory($Out)
    $outZip = Join-Path $Out "Install Guard and Guide for Mac $version.zip"
    if (Test-Path -LiteralPath $outZip) { Remove-Item -LiteralPath $outZip -Force }
    Invoke-Native 'Fetching the zip' { scp -q -o BatchMode=yes "${Mac}:$remote/out.zip" $outZip }
    Write-Host "Made $outZip"
}
finally {
    # This computer's folder first; the Mac's last, and a failure there only warns, so neither can
    # hide the error that stopped the run.
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    if ($madeRemote) { try {
        $ErrorActionPreference = 'Continue'
        ssh -o BatchMode=yes $Mac "rm -rf $remote" 2>$null | Out-Null
        if ($LASTEXITCODE) { Write-Warning "Could not remove $remote on the Mac ($LASTEXITCODE)." }
    }
    catch { Write-Warning "Could not remove $remote on the Mac: $($_.Exception.Message)" } }
}
