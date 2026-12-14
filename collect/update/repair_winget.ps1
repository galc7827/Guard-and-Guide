# Copied from WTS PC Care (galc7827/WTS-Onsite-Toolkit, app/powershell/repair_winget.ps1, commit 45518b6),
# used as it is by the Computer Check-Up Kit when winget is missing or does not answer.
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

function Resolve-WinGet {
    $packages = @(
        Get-AppxPackage -AllUsers -Name 'Microsoft.DesktopAppInstaller' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -eq 'Microsoft.DesktopAppInstaller' -and $_.PackageFamilyName -eq 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe' } |
            Sort-Object Version -Descending
    )
    foreach ($package in $packages) {
        if ([string]::IsNullOrWhiteSpace([string]$package.InstallLocation)) { continue }
        $installRoot = [IO.Path]::GetFullPath([string]$package.InstallLocation).TrimEnd('\')
        $candidate = [IO.Path]::GetFullPath((Join-Path $installRoot 'winget.exe'))
        if (-not $candidate.StartsWith($installRoot + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return $null
}

function Test-WinGetHealth {
    param([AllowNull()][string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    try {
        & $Path --version *> $null
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    }
}

function Test-WinGetModuleSigner {
    param([Parameter(Mandatory=$true)][IO.FileInfo]$File, [Parameter(Mandatory=$true)]$Certificate)

    $subject = [string]$Certificate.Subject
    if ($subject -match '(?:^|,\s*)O=Microsoft Corporation(?:,|$)') { return $true }
    # Microsoft ships Json.NET with its publisher's own signature; Windows reports
    # it whenever no matching Windows catalog entry is present on the PC.
    return ($File.Name -eq 'Newtonsoft.Json.dll' -and
        $subject -match '(?:^|,\s*)CN=Json\.NET \(\.NET Foundation\)(?:,|$)' -and
        $subject -match '(?:^|,\s*)O=Json\.NET \(\.NET Foundation\)(?:,|$)')
}

function Test-WinGetSignerChain {
    param([Parameter(Mandatory=$true)]$Certificate)

    # Microsoft signs with short-lived certificates and timestamps each file.
    # Get-AuthenticodeSignature only reports Valid for an expired certificate
    # when a trusted timestamp proves it signed in time, so expiry is not
    # rechecked here; this chain adds the code-signing usage and revocation.
    $chain = New-Object Security.Cryptography.X509Certificates.X509Chain
    try {
        $chain.ChainPolicy.RevocationMode = [Security.Cryptography.X509Certificates.X509RevocationMode]::Online
        $chain.ChainPolicy.RevocationFlag = [Security.Cryptography.X509Certificates.X509RevocationFlag]::EntireChain
        $chain.ChainPolicy.VerificationFlags = [Security.Cryptography.X509Certificates.X509VerificationFlags]::IgnoreNotTimeValid -bor
            [Security.Cryptography.X509Certificates.X509VerificationFlags]::IgnoreCtlNotTimeValid
        $chain.ChainPolicy.UrlRetrievalTimeout = [TimeSpan]::FromSeconds(10)
        [void]$chain.ChainPolicy.ApplicationPolicy.Add((New-Object Security.Cryptography.Oid '1.3.6.1.5.5.7.3.3'))
        return $chain.Build($Certificate)
    } finally { $chain.Dispose() }
}

function Assert-WinGetModuleSignatures {
    param([Parameter(Mandatory=$true)][string]$Directory)

    # Everything PowerShell can load: manifest, format data, scripts and
    # assemblies. Help text, notices and PowerShellGet's install record are data.
    $code = @(Get-ChildItem -LiteralPath $Directory -File -Recurse -Force -ErrorAction Stop |
        Where-Object { $_.Extension -in @('.cdxml', '.dll', '.exe', '.ps1', '.ps1xml', '.psd1', '.psm1', '.winmd') })
    $manifest = Join-Path $Directory 'Microsoft.WinGet.Client.psd1'
    if (-not ($code | Where-Object { $_.FullName -eq $manifest })) {
        throw 'Microsoft.WinGet.Client was not loaded: its module manifest is missing.'
    }
    $signers = @{}
    foreach ($file in $code) {
        $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName -ErrorAction Stop
        if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid -or
            $null -eq $signature.SignerCertificate -or
            -not (Test-WinGetModuleSigner -File $file -Certificate $signature.SignerCertificate)) {
            throw "Microsoft.WinGet.Client was not loaded: $($file.Name) is not validly signed by Microsoft."
        }
        $signers[$signature.SignerCertificate.Thumbprint] = $signature.SignerCertificate
    }
    foreach ($certificate in $signers.Values) {
        if (-not (Test-WinGetSignerChain -Certificate $certificate)) {
            throw 'Microsoft.WinGet.Client was not loaded: a signing certificate chain is not valid or was revoked.'
        }
    }
}

Write-Output 'Checking WinGet registration...'
$winget = Resolve-WinGet
if (Test-WinGetHealth $winget) {
    Write-Output 'WinGet is already available.'
    exit 0
}
if ($null -ne $winget) {
    Write-Output 'WinGet was found but did not start successfully; attempting repair.'
}

try {
    Write-Output 'Registering the Microsoft Desktop App Installer package for this profile...'
    Add-AppxPackage -RegisterByFamilyName -MainPackage 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe'
} catch {
    Write-Output "App Installer registration did not restore WinGet: $($_.Exception.Message)"
}
$winget = Resolve-WinGet
if (-not (Test-WinGetHealth $winget)) {
    Write-Output 'Using Microsoft.WinGet.Client to repair the package manager for all users...'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    PackageManagement\Install-PackageProvider -Name NuGet -Force -Confirm:$false | Out-Null
    PowerShellGet\Install-Module -Name Microsoft.WinGet.Client -Repository PSGallery -Scope AllUsers -Force -AllowClobber -Confirm:$false
    $trustedModuleRoot = Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)) 'WindowsPowerShell\Modules\Microsoft.WinGet.Client'
    # Version folders must be compared as versions: as text, 1.9 sorts above 1.10.
    $trustedManifest = Get-ChildItem -LiteralPath $trustedModuleRoot -Filter 'Microsoft.WinGet.Client.psd1' -File -Recurse -ErrorAction SilentlyContinue |
        Sort-Object -Descending -Property @(
            @{ Expression = { $parsed = $null; if ([version]::TryParse([string]$_.Directory.Name, [ref]$parsed)) { $parsed } else { [version]'0.0' } } },
            @{ Expression = { $_.FullName } }
        ) | Select-Object -First 1
    if ($null -eq $trustedManifest) { throw 'The all-users Microsoft.WinGet.Client module was installed but its trusted manifest was not found.' }
    Write-Output 'Checking the Microsoft signatures on the repair module...'
    Assert-WinGetModuleSignatures -Directory $trustedManifest.DirectoryName
    Import-Module -Name $trustedManifest.FullName -Force
    Microsoft.WinGet.Client\Repair-WinGetPackageManager -AllUsers -Force -Latest
}
$winget = Resolve-WinGet
if ($null -eq $winget) { throw 'WinGet repair completed but winget.exe is still unavailable. Restart Windows and retry.' }
& $winget --version
if ($LASTEXITCODE -ne 0) { throw "WinGet repair completed, but the repaired command returned exit code $LASTEXITCODE." }
Write-Output 'WinGet is ready.'
