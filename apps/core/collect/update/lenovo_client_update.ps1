# Guard & Guide: Lenovo driver and firmware updates, run by the update step.
[CmdletBinding()]
param()

# This file is dot-sourced by the fixed vendor-driver entry point. It accepts no
# caller path, URL, package ID, installer command, or signature-bypass option.
$script:LenovoModuleUri = 'https://www.powershellgallery.com/api/v2/package/Lenovo.Client.Update/1.0.6'
$script:LenovoArchiveSha256 = '3F0C9CF95A5ABE3F1E75B61B9ECE0EA5A49B7706778935B18881F7FDF68AA912'
# The exact signers of the pinned 1.0.6 archive: one Lenovo certificate for the
# module, scripts and most DLLs; a second (OU=G17) for the four private
# Lenovo.CertificateValidation DLLs. Change these only with the archive pin.
$script:LenovoSignerThumbprints = @(
    '77FE97F20C61D36A084D35E2386860771DD487D8',
    '3466ABFD27B3B918A69BCEEA4C022809E021235E'
)
$script:LenovoSafetyHalt = 70
$script:LenovoSafetyHaltMessage = 'Firmware update status is uncertain. Do not restart or turn off this PC. Check the vendor tool before continuing.'
$script:LenovoApplyAttempted = $false
$script:LenovoDriverAttempted = $false
# The stage that was running when servicing stopped, in plain words. Each one is
# a fixed label; it never carries a path, vendor text or caller input.
$script:LenovoStage = 'readiness'
# This script's and vendor_driver_update.ps1's own fixed failure sentences. Only
# these may reach the technical log verbatim; any other exception (vendor or
# .NET text can carry paths and user names) is logged by its type name alone.
$script:LenovoKnownFailures = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($knownFailure in @(
    'The protected Program Files location is unavailable.',
    'The Lenovo module or payload cache is not in a protected directory.',
    'The ProgramData location is unavailable or contains spaces.',
    'The Lenovo payload cache path contains spaces.',
    'The Lenovo module response was not an expected bounded HTTPS archive.',
    'The Lenovo module download exceeded its total deadline.',
    'The Lenovo module archive exceeds its fixed size limit.',
    'The Lenovo module archive is incomplete.',
    'The pinned Lenovo.Client.Update 1.0.6 archive failed custody verification.',
    'The Lenovo archive has too many entries.',
    'The Lenovo archive contains an unsafe path.',
    'The Lenovo archive path exceeds its depth limit.',
    'The Lenovo archive contains an unsafe path component.',
    'The Lenovo archive contains duplicate paths.',
    'A Lenovo archive entry is oversized.',
    'The Lenovo archive expands beyond its fixed limit.',
    'The Lenovo archive does not have the expected module structure.',
    'A Lenovo archive path escaped its protected destination.',
    'A Lenovo archive entry exceeded its declared length.',
    'A Lenovo archive entry was incomplete.',
    'The extracted Lenovo module tree is not protected.',
    'The extracted Lenovo module file inventory changed.',
    'A Lenovo module file is missing.',
    'An extracted Lenovo module file differs from the pinned archive.',
    'The Lenovo module signed-file inventory changed.',
    'A Lenovo module script or DLL lacks a valid Lenovo signature.',
    'The Lenovo module has an unexpected signer change.',
    'The Lenovo code-signing chain is not valid.',
    'The Lenovo payload cache is not protected.',
    'The Lenovo payload cache changed trust.',
    'The Lenovo update scan returned too many packages.',
    'Lenovo did not return exactly one per-package install result.',
    'Lenovo returned an incomplete or mismatched per-package result.',
    'Lenovo returned a nonnumeric per-package exit code.',
    'Unsupported vendor installation tree item.',
    'The vendor executable path changed or contains a reparse point.',
    'The vendor directory is no longer protected.',
    'A vendor support file or directory is not protected.',
    'The vendor executable has no valid Authenticode signature.',
    'The vendor executable signer does not match the detected manufacturer.',
    'The vendor code-signing certificate chain is not valid.',
    'The vendor process image is not approved.',
    'The packaged Lenovo adapter is missing.',
    'The Lenovo adapter returned an unconfirmed result.',
    'The Dell report folder is not an approved space-free path.',
    'The Dell report folder has an unexpected owner.',
    'The Dell report folder path contains a reparse point.',
    'The Dell report folder is not protected.',
    'The Dell report folder already exists.',
    'The Dell download address is not approved.',
    'Dell did not return the installer directly.',
    'The Dell installer is larger than allowed.',
    'The Dell download took too long.'
)) { [void]$script:LenovoKnownFailures.Add($knownFailure) }

function Write-LenovoStep {
    param([ValidateSet('running', 'ready', 'done', 'bypassed', 'attention')][string]$State,
          [string]$Message, [bool]$RestartRequired = $false)
    Write-DriverStep -State $State -Message (Limit-StepText $Message) -RestartRequired $RestartRequired
}

# Each driver step runs in its own PowerShell. On Windows 10, PowerShell 5.1 may offer only the
# old TLS 1.0, which the PowerShell Gallery and Lenovo's servers refuse, so the module download
# and the module's own downloads would fail. TLS 1.2 is added for this process; what is already
# allowed is kept, and the system default (newer Windows, which already offers TLS 1.2) is left alone.
function Enable-LenovoTls12 {
    try {
        $current = [Net.ServicePointManager]::SecurityProtocol
        if ([int]$current -ne 0 -and -not ($current -band [Net.SecurityProtocolType]::Tls12)) {
            [Net.ServicePointManager]::SecurityProtocol = $current -bor [Net.SecurityProtocolType]::Tls12
        }
    } catch {}
}

function Get-LenovoProtectedRoot {
    $programFiles = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
    if ($programFiles -notmatch '\A[A-Za-z]:\\' -or -not (Test-SafePathComponents $programFiles)) {
        throw 'The protected Program Files location is unavailable.'
    }
    return (Join-Path $programFiles 'Guard and Guide\VendorModules\Lenovo.Client.Update')
}

function Assert-LenovoProtectedDirectory {
    param([Parameter(Mandatory=$true)][string]$Path)
    if (-not (Test-SafePathComponents $Path) -or -not (Test-ProtectedDirectoryAcl $Path)) {
        throw 'The Lenovo module or payload cache is not in a protected directory.'
    }
}

function Initialize-LenovoProtectedDirectory {
    param([Parameter(Mandatory=$true)][string]$Path)
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    $parent = [IO.Directory]::GetParent($full)
    if ($null -eq $parent -or -not (Test-Path -LiteralPath $parent.FullName -PathType Container)) {
        Initialize-LenovoProtectedDirectory -Path $parent.FullName
    } else {
        Assert-LenovoProtectedDirectory -Path $parent.FullName
    }
    if (-not (Test-Path -LiteralPath $full -PathType Container)) {
        [void][IO.Directory]::CreateDirectory($full)
    }
    Assert-LenovoProtectedDirectory -Path $full
}

# The pinned module quotes a package path that contains spaces and then appends
# a backslash, so its extract/install commands end in \" and Windows reads that
# as a literal quote. Under "C:\Program Files\QAC Computer Guardian" (now "Guard and Guide") every Lenovo
# installer was "not found". Payloads therefore live in a space-free folder that
# is created with an administrators-only DACL (ProgramData itself lets users
# create files, so an inherited DACL would not be protected).
function Get-LenovoPayloadCacheRoot {
    $programData = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
    if ($programData -notmatch '\A[A-Za-z]:\\[^\s]*\z' -or -not (Test-SafePathComponents $programData)) {
        throw 'The ProgramData location is unavailable or contains spaces.'
    }
    return (Join-Path $programData 'QacCoreLenovo')
}

function New-LenovoPayloadCacheSecurity {
    $security = New-Object Security.AccessControl.DirectorySecurity
    $security.SetAccessRuleProtection($true, $false)
    $administrators = New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544'
    $security.SetOwner($administrators)
    $inherit = [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    $none = [Security.AccessControl.PropagationFlags]::None
    $allow = [Security.AccessControl.AccessControlType]::Allow
    foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
        $security.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule (
            (New-Object Security.Principal.SecurityIdentifier $sid),
            [Security.AccessControl.FileSystemRights]::FullControl, $inherit, $none, $allow)))
    }
    $security.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule (
        (New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-545'),
        [Security.AccessControl.FileSystemRights]::ReadAndExecute, $inherit, $none, $allow)))
    return $security
}

function Initialize-LenovoPayloadCache {
    $root = Get-LenovoPayloadCacheRoot
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        # Created with its DACL in one call, so it is never briefly writable.
        [void][IO.Directory]::CreateDirectory($root, (New-LenovoPayloadCacheSecurity))
    }
    # A folder someone else created first keeps its foreign owner and is refused.
    Assert-LenovoProtectedDirectory -Path $root
    $cache = Join-Path $root 'PayloadCache'
    if (-not (Test-Path -LiteralPath $cache -PathType Container)) {
        [void][IO.Directory]::CreateDirectory($cache)
    }
    Assert-LenovoProtectedDirectory -Path $cache
    if ($cache -match '\s') { throw 'The Lenovo payload cache path contains spaces.' }
    Clear-LenovoPayloadCache -Cache $cache
    return $cache
}

# The module never deletes what it downloaded and unpacked: gigabytes over time,
# and more files than the check of this folder accepts. Best effort: what is
# still in use stays until the next time.
function Clear-LenovoPayloadCache {
    param([Parameter(Mandatory=$true)][string]$Cache)
    Get-ChildItem -LiteralPath $Cache -Force -ErrorAction SilentlyContinue |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

function Receive-LenovoArchive {
    param([Parameter(Mandatory=$true)][string]$Path)
    # Fetch into the already-protected root; bound both response and bytes copied.
    $request = [Net.HttpWebRequest][Net.WebRequest]::Create($script:LenovoModuleUri)
    $request.Method = 'GET'
    $request.Timeout = 120000
    $request.ReadWriteTimeout = 60000
    $request.AllowAutoRedirect = $true
    $deadline = [Diagnostics.Stopwatch]::StartNew()
    $response = $null
    $source = $null
    $target = $null
    try {
        $response = [Net.HttpWebResponse]$request.GetResponse()
        if ($response.ResponseUri.Scheme -ne 'https' -or $response.ContentLength -gt 2097152) {
            throw 'The Lenovo module response was not an expected bounded HTTPS archive.'
        }
        $source = $response.GetResponseStream()
        $target = [IO.File]::Open($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        $buffer = New-Object byte[] 65536
        $total = 0L
        while ($true) {
            $remaining = 180000 - [int]$deadline.Elapsed.TotalMilliseconds
            if ($remaining -le 0) { throw 'The Lenovo module download exceeded its total deadline.' }
            $pending = $source.BeginRead($buffer, 0, $buffer.Length, $null, $null)
            try {
                if (-not $pending.AsyncWaitHandle.WaitOne($remaining)) {
                    $request.Abort()
                    throw 'The Lenovo module download exceeded its total deadline.'
                }
                $read = $source.EndRead($pending)
            } finally { $pending.AsyncWaitHandle.Close() }
            if ($read -le 0) { break }
            $total += $read
            if ($total -gt 2097152) { throw 'The Lenovo module archive exceeds its fixed size limit.' }
            $target.Write($buffer, 0, $read)
        }
        if ($total -lt 1024) { throw 'The Lenovo module archive is incomplete.' }
    } finally {
        if ($null -ne $target) { $target.Dispose() }
        if ($null -ne $source) { $source.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
    }
}

function Assert-LenovoArchiveHash {
    param([Parameter(Mandatory=$true)][string]$Path)
    if (-not (Test-SafePathComponents $Path) -or -not (Test-ProtectedTreeItemAcl $Path) -or
        (Get-Item -LiteralPath $Path -Force -ErrorAction Stop).Length -gt 2097152 -or
        (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash -ne $script:LenovoArchiveSha256) {
        throw 'The pinned Lenovo.Client.Update 1.0.6 archive failed custody verification.'
    }
}

function Get-LenovoZipFiles {
    param([Parameter(Mandatory=$true)]$Archive)
    if ($Archive.Entries.Count -gt 128) { throw 'The Lenovo archive has too many entries.' }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $files = New-Object 'System.Collections.Generic.List[object]'
    $total = 0L
    foreach ($entry in $Archive.Entries) {
        $name = [string]$entry.FullName
        if ($name.Length -gt 240 -or $name -match '[\\:]' -or $name.StartsWith('/') -or
            $name -match '[\x00-\x1f]' -or $name -match '//') {
            throw 'The Lenovo archive contains an unsafe path.'
        }
        $directoryEntry = $name.EndsWith('/')
        $parts = $name.TrimEnd('/').Split('/')
        if ($parts.Count -gt 8 -or $parts.Count -eq 0) { throw 'The Lenovo archive path exceeds its depth limit.' }
        foreach ($part in $parts) {
            if ($part -in @('', '.', '..') -or $part.EndsWith('.') -or $part.EndsWith(' ')) {
                throw 'The Lenovo archive contains an unsafe path component.'
            }
        }
        $relative = $parts -join '\'
        if (-not $seen.Add($relative)) { throw 'The Lenovo archive contains duplicate paths.' }
        if ($directoryEntry) { continue }
        if ($entry.Length -gt 2097152 -or $entry.Length -lt 0) { throw 'A Lenovo archive entry is oversized.' }
        $total += $entry.Length
        if ($total -gt 8388608) { throw 'The Lenovo archive expands beyond its fixed limit.' }
        $files.Add([pscustomobject]@{ Entry = $entry; Relative = $relative })
    }
    if ($files.Count -lt 40 -or $files.Count -gt 80 -or
        -not $seen.Contains('Lenovo.Client.Update.psd1') -or
        -not $seen.Contains('Lenovo.Client.Update.psm1')) {
        throw 'The Lenovo archive does not have the expected module structure.'
    }
    return $files
}

function Expand-LenovoArchiveSafely {
    param([Parameter(Mandatory=$true)][string]$ArchivePath,
          [Parameter(Mandatory=$true)][string]$Destination)
    Assert-LenovoArchiveHash -Path $ArchivePath
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    $archive = [IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        $files = @(Get-LenovoZipFiles -Archive $archive)
        [void][IO.Directory]::CreateDirectory($Destination)
        foreach ($file in $files) {
            $path = [IO.Path]::GetFullPath((Join-Path $Destination $file.Relative))
            if (-not $path.StartsWith(([IO.Path]::GetFullPath($Destination).TrimEnd('\') + '\'),
                    [StringComparison]::OrdinalIgnoreCase)) {
                throw 'A Lenovo archive path escaped its protected destination.'
            }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            $inputStream = $file.Entry.Open()
            $outputStream = $null
            try {
                $outputStream = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
                $buffer = New-Object byte[] 65536
                $copied = 0L
                while (($read = $inputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $copied += $read
                    if ($copied -gt 2097152 -or $copied -gt $file.Entry.Length) {
                        throw 'A Lenovo archive entry exceeded its declared length.'
                    }
                    $outputStream.Write($buffer, 0, $read)
                }
                if ($copied -ne $file.Entry.Length) { throw 'A Lenovo archive entry was incomplete.' }
            } finally {
                if ($null -ne $outputStream) { $outputStream.Dispose() }
                $inputStream.Dispose()
            }
        }
    } finally { $archive.Dispose() }
}

function Assert-LenovoExtractedContent {
    param([Parameter(Mandatory=$true)][string]$ArchivePath,
          [Parameter(Mandatory=$true)][string]$Directory)
    if (-not (Test-ProtectedVendorTree $Directory)) { throw 'The extracted Lenovo module tree is not protected.' }
    Assert-LenovoArchiveHash -Path $ArchivePath
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    $archive = [IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        $files = @(Get-LenovoZipFiles -Archive $archive)
        $actual = @(Get-ChildItem -LiteralPath $Directory -File -Recurse -Force -ErrorAction Stop)
        if ($actual.Count -ne $files.Count) { throw 'The extracted Lenovo module file inventory changed.' }
        foreach ($file in $files) {
            $path = Join-Path $Directory $file.Relative
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw 'A Lenovo module file is missing.' }
            $entryStream = $file.Entry.Open()
            $sha = [Security.Cryptography.SHA256]::Create()
            try {
                $expected = [BitConverter]::ToString($sha.ComputeHash($entryStream)).Replace('-', '')
            } finally { $sha.Dispose(); $entryStream.Dispose() }
            if ((Get-Item -LiteralPath $path -Force).Length -ne $file.Entry.Length -or
                (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $expected) {
                throw 'An extracted Lenovo module file differs from the pinned archive.'
            }
        }
    } finally { $archive.Dispose() }
}

function Test-LenovoSignerChain {
    param([Parameter(Mandatory=$true)]$Certificate)
    # Lenovo signs with short-lived certificates and timestamps each file.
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

function Assert-LenovoModuleSignatures {
    param([Parameter(Mandatory=$true)][string]$Directory)
    $signed = @(Get-ChildItem -LiteralPath $Directory -File -Recurse -Force |
        Where-Object { $_.Extension -in @('.dll', '.ps1', '.psd1', '.psm1') })
    if ($signed.Count -lt 45 -or $signed.Count -gt 50) { throw 'The Lenovo module signed-file inventory changed.' }
    $signers = @{}
    foreach ($file in $signed) {
        $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName -ErrorAction Stop
        if ($signature.Status -ne [Management.Automation.SignatureStatus]::Valid -or
            $null -eq $signature.SignerCertificate -or
            $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)CN=Lenovo(?:,|$)' -or
            $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)O=Lenovo(?:,|$)') {
            throw 'A Lenovo module script or DLL lacks a valid Lenovo signature.'
        }
        $thumbprint = [string]$signature.SignerCertificate.Thumbprint
        if ($script:LenovoSignerThumbprints -notcontains $thumbprint) {
            throw 'The Lenovo module has an unexpected signer change.'
        }
        $signers[$thumbprint] = $signature.SignerCertificate
    }
    foreach ($certificate in $signers.Values) {
        if (-not (Test-LenovoSignerChain -Certificate $certificate)) {
            throw 'The Lenovo code-signing chain is not valid.'
        }
    }
}

function Resolve-LenovoModule {
    $script:LenovoStage = 'module download'
    $root = Get-LenovoProtectedRoot
    Initialize-LenovoProtectedDirectory -Path $root
    $archivePath = Join-Path $root 'Lenovo.Client.Update.1.0.6.nupkg'
    if (-not (Test-Path -LiteralPath $archivePath -PathType Leaf)) {
        $temporary = Join-Path $root ('download-' + [guid]::NewGuid().ToString('N') + '.nupkg')
        try {
            Receive-LenovoArchive -Path $temporary
            $script:LenovoStage = 'archive check'
            Assert-LenovoArchiveHash -Path $temporary
            [IO.File]::Move($temporary, $archivePath)
        } finally {
            if (Test-Path -LiteralPath $temporary -PathType Leaf) { Remove-Item -LiteralPath $temporary -Force }
        }
    }
    $script:LenovoStage = 'archive check'
    Assert-LenovoArchiveHash -Path $archivePath
    $moduleDirectory = Join-Path $root '1.0.6'
    if (-not (Test-Path -LiteralPath $moduleDirectory -PathType Container)) {
        $stage = Join-Path $root ('extract-' + [guid]::NewGuid().ToString('N'))
        try {
            $script:LenovoStage = 'module extract'
            Expand-LenovoArchiveSafely -ArchivePath $archivePath -Destination $stage
            Assert-LenovoExtractedContent -ArchivePath $archivePath -Directory $stage
            $script:LenovoStage = 'signature check'
            Assert-LenovoModuleSignatures -Directory $stage
            $script:LenovoStage = 'module extract'
            [IO.Directory]::Move($stage, $moduleDirectory)
        } finally {
            # Still there only when a check failed: never leave one behind per run.
            if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
    $script:LenovoStage = 'archive check'
    Assert-LenovoExtractedContent -ArchivePath $archivePath -Directory $moduleDirectory
    $script:LenovoStage = 'signature check'
    Assert-LenovoModuleSignatures -Directory $moduleDirectory
    return (Join-Path $moduleDirectory 'Lenovo.Client.Update.psd1')
}

function Test-LenovoPackageIdentity {
    param([Parameter(Mandatory=$true)]$Package)
    $id = [string]$Package.ID
    if ($id -notmatch '\A[A-Za-z0-9][A-Za-z0-9._-]{0,79}\z' -or $id -match '\.\.') { return $false }
    if ($null -eq $Package.Installer -or $Package.Installer.Unattended -isnot [bool] -or
        -not $Package.Installer.Unattended) { return $false }
    # Reboot type 5 (most BIOS and dock firmware) only asks the caller for the
    # restart; types 1 and 4 restart or shut down the PC by themselves.
    if ([string]$Package.Type -notin @('Driver', 'BIOS', 'Firmware') -or
        $Package.RebootType -isnot [int] -or $Package.RebootType -notin @(0, 3, 5)) { return $false }
    if ($Package.IsApplicable -isnot [bool] -or -not $Package.IsApplicable -or
        $Package.IsInstalled -isnot [bool] -or $Package.IsInstalled) { return $false }
    $files = @($Package.Files)
    if ($files.Count -lt 1 -or $files.Count -gt 64) { return $false }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($file in $files) {
        $name = [string]$file.Name
        if ($name -notmatch '\A[A-Za-z0-9][A-Za-z0-9 ._()-]{0,127}\z' -or
            $name -match '\.\.' -or $name.EndsWith('.') -or $name.EndsWith(' ') -or -not $seen.Add($name)) {
            return $false
        }
        $uri = $null
        if (-not [Uri]::TryCreate([string]$file.AbsoluteLocation, [UriKind]::Absolute, [ref]$uri) -or
            $uri.Scheme -ne 'https' -or $uri.Host -ne 'download.lenovo.com' -or
            -not [string]::IsNullOrEmpty($uri.UserInfo)) { return $false }
    }
    return $true
}

function Get-LenovoDisplayName {
    param([Parameter(Mandatory=$true)]$Package)
    $title = [string]$Package.Title
    if ($title -match '\A[\p{L}\p{N} .,_()+/&:-]{1,72}\z' -and -not $title.EndsWith(' ')) {
        return $title
    }
    return [string]$Package.ID
}

# Mirrors the pinned module's own BIOS/firmware test (Install-LnvUpdate uses it to
# decide which installers must never be time-limited). Anything else is a driver.
function Test-LenovoFirmwarePackage {
    param([Parameter(Mandatory=$true)]$Package)
    $command = if ($null -ne $Package.Installer) { [string]$Package.Installer.Command } else { '' }
    $category = [string]$Package.Category
    $title = [string]$Package.Title
    return ([string]$Package.Type -in @('BIOS', 'Firmware') -or
        $command -like '*winuptp.exe*' -or $command -like '*Flash.cmd*' -or
        $category -like '*BIOS*' -or $category -like '*UEFI*' -or $category -like '*Firmware*' -or
        $title -like '*BIOS*' -or $title -like '*UEFI*' -or $title -like '*Firmware*' -or
        $Package.RebootType -eq 5)
}

# Process errors the pinned module reports with no exit code because the
# installer process was never created. Anything else may have run.
$script:LenovoNotStartedReasons = @(
    'FILE_NOT_FOUND', 'FILE_NOT_EXECUTABLE', 'ACCESS_DENIED', 'PROCESS_NONE_CREATED',
    'PROCESS_REQUIRES_ELEVATION', 'OPERATION_NOT_SUPPORTED', 'UNKNOWN'
)

function Test-LenovoInstallNotStarted {
    param([Parameter(Mandatory=$true)]$Result)
    return ($Result.Success -is [bool] -and -not $Result.Success -and $null -eq $Result.ExitCode -and
        [string]$Result.FailureReason -cin $script:LenovoNotStartedReasons)
}

# Install-LnvUpdate raises these, under -ErrorAction Stop, before it starts any
# installer: the downloaded file is missing, or its Lenovo signature failed.
function Get-LenovoPreInstallError {
    param([Parameter(Mandatory=$true)]$ErrorRecord)
    if ($ErrorRecord.Exception -is [Management.Automation.ParameterBindingException]) { return 'PARAMETER_REJECTED' }
    $message = [string]$ErrorRecord.Exception.Message
    if ($message -like '*could not be accessed or found and will be skipped*') { return 'INSTALLER_FILE_MISSING' }
    if ($message -like '*signature verification failed*' -or $message -like 'Failed to verify signature for*' -or
        $message -like '*Installation blocked for security*') { return 'SIGNATURE_REJECTED' }
    return $null
}

# Technical output gets a fixed category, never vendor text, which can carry
# window titles or paths.
function Write-LenovoTechnical {
    param([ValidateLength(1, 200)][string]$Message)
    [Console]::Out.WriteLine("[Lenovo] $Message")
}

# One technical line naming where servicing stopped and why. A fixed failure
# sentence from this adapter is written as is; anything else only by its .NET
# type name, because foreign exception text can carry paths or user names.
function Write-LenovoStopReason {
    param([Parameter(Mandatory=$true)]$ErrorRecord)
    $exception = $ErrorRecord.Exception
    $message = if ($null -ne $exception) { [string]$exception.Message } else { '' }
    $reason = if ($script:LenovoKnownFailures.Contains($message)) {
        $message
    } elseif ($null -ne $exception) {
        "$($exception.GetType().Name) was raised."
    } else {
        'An unknown error was raised.'
    }
    $line = "Stopped at $($script:LenovoStage): $reason"
    if ($line.Length -gt 200) { $line = $line.Substring(0, 197) + '...' }
    Write-LenovoTechnical $line
}

# What a BIOS or firmware update waits for, or $null (same rules as Dell and HP).
# Drivers do not wait.
function Get-LenovoFirmwareHold {
    param([bool]$RestartNeeded)
    $hold = Get-VendorFirmwareHold
    if ($RestartNeeded -and $hold -ne 'encryption') { return 'restart' }
    return $hold
}

# A stop part-way still says what is already in, and offers the restart that needs.
function Write-LenovoStop {
    param([int]$Installed, [bool]$RestartNeeded, [string]$Message)
    if ($Installed -gt 0) { $Message = "Lenovo: $Installed installed. $Message" }
    Write-LenovoStep -State attention -RestartRequired $RestartNeeded -Message $Message
}

function Get-LenovoSummary {
    param([int]$Installed, [int]$Failed, [int]$Waiting, [int]$Unchecked, [bool]$RestartNeeded, [bool]$ShutdownNeeded,
          [Collections.Generic.List[string]]$Elsewhere, [Collections.Generic.List[string]]$ReviewIds)
    $parts = @("$Installed installed")
    if ($Failed -gt 0) { $parts += "$Failed need review" }
    if ($Waiting -gt 0) { $parts += "$Waiting waiting" }
    if ($Unchecked -gt 0) { $parts += "$Unchecked could not be checked" }
    $summary = 'Lenovo: ' + ($parts -join ', ') + '.'
    if ($Installed -eq 0 -and $parts.Count -eq 1) { $summary = 'Lenovo: nothing was installed.' }
    if ($ShutdownNeeded) {
        $summary += if ($Waiting -gt 0) {
            ' When all is done, shut the PC down from the Start menu, turn it on again and run the updates again.'
        } else { ' When the updates are done, shut the PC down from the Start menu, then turn it on again.' }
    } elseif ($Waiting -gt 0 -and $RestartNeeded) {
        $summary += ' Restart the PC, then run the updates again.'
    } elseif ($Waiting -gt 0) {
        $summary += ' Leave the PC plugged in until the battery is at least half full, then run the updates again.'
    } elseif ($RestartNeeded) {
        $summary += ' Restart the PC to finish.'
    } elseif ($Failed -gt 0 -or $Unchecked -gt 0) {
        $summary += ' Run the updates again later.'
    }
    if ($Elsewhere.Count -gt 0) {
        # Not installed by this step (drive encryption, or it restarts the PC by itself).
        for ($named = $Elsewhere.Count; $named -ge 0; $named--) {
            $names = @($Elsewhere | Select-Object -First $named) -join ', '
            if ($named -lt $Elsewhere.Count) { $names += " and $($Elsewhere.Count - $named) more" }
            $note = if ($named -gt 0) { "Still to do in Lenovo Vantage, Lenovo's own app: $names." } else { "There is more to update in Lenovo Vantage, Lenovo's own app." }
            if (($summary + ' ' + $note).Length -le 180) { break }
        }
        $summary = Join-StepNote -Message $summary -Note $note
    }
    if ($ReviewIds.Count -gt 0) {
        $named = 'Review: '
        foreach ($reviewId in $ReviewIds) {
            $next = if ($named -eq 'Review: ') { $reviewId } else { ", $reviewId" }
            if (($summary + ' ' + $named + $next + '.').Length -gt 180) { break }
            $named += $next
        }
        if ($named -ne 'Review: ') { $summary += ' ' + $named + '.' }
    }
    return $summary
}

function Assert-LenovoInstallResult {
    param([Parameter(Mandatory=$true)]$Package, [Parameter(Mandatory=$true)][object[]]$Results)
    if ($Results.Count -ne 1) { throw 'Lenovo did not return exactly one per-package install result.' }
    $result = $Results[0]
    if ($null -eq $result -or [string]$result.ID -cne [string]$Package.ID -or
        $result.Success -isnot [bool] -or
        ($null -eq $result.ExitCode -and -not (Test-LenovoInstallNotStarted $result)) -or
        [string]$result.PendingAction -notin @('NONE', 'REBOOT_SUGGESTED', 'REBOOT_MANDATORY', 'SHUTDOWN')) {
        throw 'Lenovo returned an incomplete or mismatched per-package result.'
    }
    $code = 0L
    if ($null -ne $result.ExitCode -and -not [long]::TryParse([string]$result.ExitCode, [ref]$code)) {
        throw 'Lenovo returned a nonnumeric per-package exit code.'
    }
    return $result
}

function Invoke-LenovoClientUpdate {
    $script:LenovoApplyAttempted = $false
    $script:LenovoDriverAttempted = $false
    $script:LenovoStage = 'readiness'
    $installed = 0
    $restartNeeded = $false
    $ProgressPreference = 'SilentlyContinue'
    Enable-LenovoTls12
    try {
        if ((Get-CurrentVendor) -ne 'Lenovo') {
            Write-LenovoStep -State attention -Message 'Lenovo servicing was refused because the detected manufacturer changed.'
            return 2
        }
        if ((Get-VendorPower) -eq 'unplugged') {
            Write-LenovoStep -State attention -Message 'Lenovo updates need the PC to be plugged in. Plug it in, then run the updates again.'
            return 2
        }
        Write-LenovoStep -State running -Message 'Checking the Lenovo update tool.'
        $script:LenovoStage = 'module download'
        $modulePath = Resolve-LenovoModule
        $moduleDirectory = Split-Path -Parent $modulePath
        $script:LenovoStage = 'payload cache'
        $cache = Initialize-LenovoPayloadCache
        if (-not (Test-ProtectedVendorTree $cache)) { throw 'The Lenovo payload cache is not protected.' }
        $script:LenovoStage = 'module import'
        Import-Module -Name $modulePath -Force -ErrorAction Stop 3>$null 4>$null 5>$null 6>$null
        $script:LenovoStage = 'configuration'
        # Ends only a driver installer that hangs; the module never applies this
        # limit to BIOS or firmware.
        Set-LnvUpdateConfiguration -MaxInstallerRuntime ([TimeSpan]::FromMinutes(30)) -ErrorAction Stop 3>$null 4>$null 5>$null 6>$null
        $script:LenovoStage = 'scan'
        Write-LenovoStep -State running -Message 'Looking for Lenovo updates. This can take a few minutes.'
        $scanWarnings = @()
        $scanError = $null
        $packages = @()
        try {
            $packages = @(Get-LnvUpdate -ScratchDirectory $cache -FailUnsupportedDependencies -WarningVariable scanWarnings -WarningAction SilentlyContinue -ErrorAction Stop 3>$null 4>$null 5>$null 6>$null)
        } catch { $scanError = $_ }
        # For some models Lenovo has no list (404) or an empty one: that is no fault, a list out of
        # reach is. Only the warning about the model's own list tells; a database.xml is never there.
        $listTrouble = "$($scanWarnings -match '_Win\d+\.xml: ')"
        if ($listTrouble -match '\(404\)' -or (-not $listTrouble -and "$scanError" -match '^No (packages|information) ')) {
            Write-VendorNotCovered -Vendor 'Lenovo'
            return 0
        }
        if ($null -ne $scanError) { throw $scanError }
        if ($packages.Count -gt 256) { throw 'The Lenovo update scan returned too many packages.' }
        # Lenovo's apps are not part of this step.
        $offered = @($packages | Where-Object { [string]$_.Type -in @('Driver', 'BIOS', 'Firmware') })
        if ($offered.Count -eq 0 -and $scanWarnings.Count -eq 0) {
            Write-LenovoStep -State bypassed -Message 'Bypassed - Lenovo found no updates for this PC.'
            return 0
        }
        $eligible = @()
        $elsewhere = New-Object System.Collections.Generic.List[string]
        foreach ($package in $offered) {
            if (Test-LenovoPackageIdentity $package) { $eligible += $package } else { $elsewhere.Add((Get-LenovoDisplayName $package)) }
        }
        $left = $eligible.Count
        $failed = 0
        $waiting = 0
        $staged = $false
        $shutdownNeeded = $false
        $reviewIds = New-Object System.Collections.Generic.List[string]
        foreach ($package in $eligible) {
            $left--
            $id = [string]$package.ID
            $name = Get-LenovoDisplayName $package
            # Only BIOS/firmware work can leave the PC unsafe to restart. A driver
            # that fails is reported and servicing moves on to the next update.
            $isFirmware = Test-LenovoFirmwarePackage $package
            if ((Get-CurrentVendor) -ne 'Lenovo') {
                Write-LenovoStop $installed $restartNeeded 'Lenovo servicing stopped because detected hardware manufacturer changed.'
                return 2
            }
            if ((Get-VendorPower) -eq 'unplugged') {
                Write-LenovoStop $installed $restartNeeded 'The updates that are left need the PC to be plugged in. Plug it in, then run the updates again.'
                return 2
            }
            if ($isFirmware) {
                $hold = Get-LenovoFirmwareHold -RestartNeeded $restartNeeded
                if ($null -ne $hold) {
                    Write-LenovoTechnical "$id (BIOS/firmware) waits: $hold."
                    if ($hold -eq 'encryption') { $elsewhere.Add($name) } else { $waiting++ }
                    if ($hold -eq 'restart') { $restartNeeded = $true }
                    continue
                }
            }
            # BIOS or firmware is named only once it is being installed: the caller goes by that.
            Write-LenovoStep -State running -Message "Downloading and verifying $(if ($isFirmware) { 'a Lenovo update' } else { $name })."
            $script:LenovoStage = 'download'
            Clear-LenovoPayloadCache -Cache $cache
            try {
                Save-LnvUpdate -Package $package -Path $cache -ErrorAction Stop 3>$null 4>$null 5>$null 6>$null | Out-Null
                if (-not (Test-ProtectedVendorTree $cache)) { throw 'The Lenovo payload cache changed trust.' }
            } catch {
                Write-LenovoStep -State attention -Message "Lenovo package $id could not be saved and signature-verified; review manually."
                $failed++
                $reviewIds.Add($id)
                continue
            }
            if ((Get-CurrentVendor) -ne 'Lenovo') {
                Write-LenovoStop $installed $restartNeeded 'Lenovo servicing stopped because detected hardware manufacturer changed.'
                return 2
            }
            if ((Get-VendorPower) -eq 'unplugged') {
                Write-LenovoStop $installed $restartNeeded 'The updates that are left need the PC to be plugged in. Plug it in, then run the updates again.'
                return 2
            }
            if ($isFirmware) {
                $hold = Get-LenovoFirmwareHold -RestartNeeded $restartNeeded
                if ($null -ne $hold) {
                    Write-LenovoTechnical "$id (BIOS/firmware) waits: $hold."
                    if ($hold -eq 'encryption') { $elsewhere.Add($name) } else { $waiting++ }
                    if ($hold -eq 'restart') { $restartNeeded = $true }
                    continue
                }
            }
            Write-LenovoTechnical "Applying $id as $(if ($isFirmware) { 'BIOS/firmware' } else { 'driver' })."
            if ($isFirmware) {
                Write-LenovoStep -State running -Message "Applying $name, a BIOS or firmware update. Leave the PC on and plugged in."
                $script:LenovoStage = 'install'
                $script:LenovoApplyAttempted = $true
                $script:ApplyAttempted = $true
            } else {
                Write-LenovoStep -State running -Message "Installing Lenovo driver $name."
                $script:LenovoStage = 'install'
                $script:LenovoDriverAttempted = $true
            }
            $installError = $null
            $results = @()
            try {
                $results = @(Install-LnvUpdate -Package $package -Path $cache -ErrorAction Stop 3>$null 4>$null 5>$null 6>$null)
            } catch {
                $installError = $_
            }
            if ($null -ne $installError) {
                $preInstall = Get-LenovoPreInstallError $installError
                if ($null -ne $preInstall) {
                    # Raised before any installer started, so nothing was applied.
                    Write-LenovoTechnical "$id was not installed: $preInstall."
                    Write-LenovoStep -State attention -Message "Lenovo update $id not installed ($preInstall); continuing. Review in Lenovo Vantage."
                    $failed++
                    $reviewIds.Add($id)
                    continue
                }
                Write-LenovoTechnical "$id install raised $($installError.Exception.GetType().Name)."
                if ($isFirmware) {
                    Write-LenovoStep -State attention -Message $script:LenovoSafetyHaltMessage
                    return $script:LenovoSafetyHalt
                }
                Write-LenovoStop $installed $restartNeeded 'One Lenovo driver gave no clear result, so the rest were not installed. Restart the PC, then run the updates again.'
                return 2
            }
            try {
                $result = Assert-LenovoInstallResult -Package $package -Results $results
            } catch {
                Write-LenovoTechnical "$id returned $($results.Count) unreadable result(s)."
                if ($isFirmware) {
                    Write-LenovoStep -State attention -Message $script:LenovoSafetyHaltMessage
                    return $script:LenovoSafetyHalt
                }
                Write-LenovoStop $installed $restartNeeded 'One Lenovo driver gave no clear result, so the rest were not installed. Restart the PC, then run the updates again.'
                return 2
            }
            if (-not $result.Success) {
                $reason = [string]$result.FailureReason
                if ($reason -notmatch '\A[A-Z_]{1,40}\z') { $reason = 'INSTALLER_FAILURE' }
                Write-LenovoTechnical "$id failed: $reason, exit $($result.ExitCode)."
                if (Test-LenovoInstallNotStarted $result) {
                    Write-LenovoStep -State attention -Message "Lenovo update $id did not start ($reason); nothing installed, continuing."
                    $failed++
                    $reviewIds.Add($id)
                    continue
                }
                if (-not $isFirmware) {
                    Write-LenovoStep -State attention -Message "Lenovo driver $id failed (exit $($result.ExitCode), $reason); continuing."
                    $failed++
                    $reviewIds.Add($id)
                    continue
                }
                Write-LenovoStep -State attention -Message "Lenovo package $id failed (exit $($result.ExitCode), $reason); review vendor results."
                Write-LenovoStep -State attention -Message $script:LenovoSafetyHaltMessage
                return $script:LenovoSafetyHalt
            }
            if ([string]$result.PendingAction -eq 'SHUTDOWN' -or ([string]$result.PendingAction -ne 'NONE' -and $isFirmware)) {
                # A staged BIOS/firmware update completes at the restart, or at a
                # full shutdown (ThinkCentre); nothing else may be applied first.
                Write-LenovoTechnical "$id is staged: $([string]$result.PendingAction)."
                $installed++
                $waiting += $left
                $staged = $true
                if ([string]$result.PendingAction -eq 'SHUTDOWN') { $shutdownNeeded = $true } else { $restartNeeded = $true }
                break
            }
            if ([string]$result.PendingAction -ne 'NONE') {
                # A driver that asks for a restart is installed; later drivers
                # continue and BIOS/firmware waits for that restart.
                $installed++
                $restartNeeded = $true
                Write-LenovoStep -State running -Message "Lenovo driver $id installed; a restart finishes it."
                continue
            }
            if ([long]$result.ExitCode -ne 0 -and $isFirmware) {
                Write-LenovoStep -State attention -Message "Lenovo package $id reported success with exit $($result.ExitCode) but no restart action; verify in the vendor tool."
                Write-LenovoStep -State attention -Message $script:LenovoSafetyHaltMessage
                return $script:LenovoSafetyHalt
            }
            # A driver exit code Lenovo lists as success is success.
            $installed++
            Write-LenovoStep -State running -Message "Lenovo package $id completed with no reported restart action."
        }
        if (-not $staged) { Clear-LenovoPayloadCache -Cache $cache }
        $summary = Get-LenovoSummary -Installed $installed -Failed $failed -Waiting $waiting -Unchecked $scanWarnings.Count -RestartNeeded $restartNeeded -ShutdownNeeded $shutdownNeeded -Elsewhere $elsewhere -ReviewIds $reviewIds
        if ($elsewhere.Count -gt 0 -or $failed -gt 0 -or $waiting -gt 0 -or $shutdownNeeded -or $scanWarnings.Count -gt 0) {
            Write-LenovoStep -State attention -RestartRequired $restartNeeded -Message $summary
            return 2
        }
        Write-LenovoStep -State done -RestartRequired $restartNeeded -Message $summary
        return 0
    } catch {
        # Logging the reason must never change what happens next.
        try { Write-LenovoStopReason -ErrorRecord $_ } catch { }
        if ($script:LenovoApplyAttempted) {
            Write-LenovoStep -State attention -Message $script:LenovoSafetyHaltMessage
            return $script:LenovoSafetyHalt
        }
        if ($script:LenovoDriverAttempted) {
            Write-LenovoStop $installed $restartNeeded 'The Lenovo updates stopped before they finished. Restart the PC, then run the updates again.'
            return 2
        }
        Write-LenovoStep -State attention -Message 'The Lenovo updates could not start, so nothing was installed. Check the internet connection, restart the PC, then run the updates again.'
        return 2
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    # Standalone execution deliberately has no implicit vendor-driver helper
    # imports. The maintained caller must supply the verified fixed helpers.
    throw 'Run Lenovo servicing only through the guarded vendor-driver entry point.'
}
