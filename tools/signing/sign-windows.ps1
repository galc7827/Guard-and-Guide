# QAC, for a release: signs Windows programs with Microsoft Artifact Signing (the Craft and Logic
# Studio account), with a timestamp, then checks each signature.
#   powershell -ExecutionPolicy Bypass -File tools\signing\sign-windows.ps1 -Files <exe> [<exe> ...]
# For a release, run tools\qac-build\release-windows.ps1: it builds with -Sign (tools\qac-launcher\build.ps1,
# then tools\qac-installer\build.ps1), which call this, in a temporary copy of the commit.
# The account, its region and the certificate profile are in windows-signing.json (none of it is a
# secret). Sign-in is Azure PowerShell's, once per computer (it is kept until it expires):
#   powershell -ExecutionPolicy Bypass -Command "Connect-AzAccount -UseDeviceAuthentication -Tenant supportcraftandlogicstudio.onmicrosoft.com"
# (Az.Accounts module, Install-Module Az.Accounts -Scope CurrentUser). No key or password is kept in
# the repository. The other ways Azure could find an identity on this computer (Azure CLI, Visual
# Studio, managed identity and so on) are turned off in windows-signing.json, and the environment
# variables a service identity would be read from (AZURE_CLIENT_ID and the rest) are cleared for the
# signing run, so only that sign-in is used.
# SignTool and Microsoft's signing library (from nuget.org) and Az.Accounts 2.16.0 (from the
# PowerShell Gallery) are pinned to the versions and SHA-256 below and fetched into
# %LOCALAPPDATA%\QAC\signing-tools (or QAC_SIGNING_TOOLS) the first time; nothing needs administrator
# rights. They need the .NET 8 runtime.
# Pure ASCII.
param(
    [Parameter(Mandatory = $true)][string[]]$Files
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$config = Join-Path $here 'windows-signing.json'
$settings = [IO.File]::ReadAllText($config) | ConvertFrom-Json
foreach ($k in 'Endpoint', 'CodeSigningAccountName', 'CertificateProfileName') {
    if (-not $settings.$k) { throw "windows-signing.json has no $k." }
}
if ($settings.Endpoint -notmatch '^https://[a-z]+\.codesigning\.azure\.net/?$') { throw 'windows-signing.json: Endpoint is not an Artifact Signing endpoint.' }

# --- the tools ------------------------------------------------------------------------------------
# Sign-in: the signing library asks Azure PowerShell for a token through Windows PowerShell, which
# cannot read the SecureString token it asks Az.Accounts 2.17 and later for. So the signing run sees
# only Az.Accounts 2.16.0, kept in the tools folder; it reads the same saved sign-in that
# Connect-AzAccount made, with whichever version.
$tools = $env:QAC_SIGNING_TOOLS
if (-not $tools) { $tools = Join-Path $env:LOCALAPPDATA 'QAC\signing-tools' }
$nuget = 'https://api.nuget.org/v3-flatcontainer/'
$packages = @(
    @{ Name = 'microsoft.artifactsigning.client.1.0.151'; Folder = 'microsoft.artifactsigning.client.1.0.151'
       Url = $nuget + 'microsoft.artifactsigning.client/1.0.151/microsoft.artifactsigning.client.1.0.151.nupkg'
       Sha256 = '35375A4BC4E1102DA729FC3D8D9925F774C3BAAE6B8B7FF6398D948CA9AB0D8A' }
    @{ Name = 'microsoft.windows.sdk.buildtools.10.0.28000.3231'; Folder = 'microsoft.windows.sdk.buildtools.10.0.28000.3231'
       Url = $nuget + 'microsoft.windows.sdk.buildtools/10.0.28000.3231/microsoft.windows.sdk.buildtools.10.0.28000.3231.nupkg'
       Sha256 = '8A4264AE5B6294FBE74718F954FE276A5EE88C0DF2B2483A6E5F53CE2BE963D0' }
    @{ Name = 'az.accounts.2.16.0'; Folder = 'psmodules\Az.Accounts\2.16.0'; Module = $true
       Url = 'https://www.powershellgallery.com/api/v2/package/Az.Accounts/2.16.0'
       Sha256 = '7B2974BE26F5E736C80CFF04ADB255713F336BF86D4DE48B7F434D8D8BED3540' }
)
[void][IO.Directory]::CreateDirectory($tools)
Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach ($p in $packages) {
    $folder = Join-Path $tools $p.Folder
    $ok = Join-Path $folder '.ok'
    if ((Test-Path -LiteralPath $ok) -and ([IO.File]::ReadAllText($ok).Trim() -eq $p.Sha256)) { continue }
    $nupkg = Join-Path $tools ($p.Name + '.nupkg')
    if (-not (Test-Path -LiteralPath $nupkg)) {
        Write-Host "Getting $($p.Name)..."
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -OutFile $nupkg $p.Url
    }
    $got = (Get-FileHash -LiteralPath $nupkg -Algorithm SHA256).Hash
    if ($got -ne $p.Sha256) { Remove-Item -LiteralPath $nupkg -Force; throw "$($p.Name) does not match its pinned SHA-256: removed." }
    if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
    [IO.Compression.ZipFile]::ExtractToDirectory($nupkg, $folder)
    if ($p.Module) {
        # Laid out as Save-Module would: without the package's own files.
        foreach ($n in '_rels', 'package', '[Content_Types].xml', 'Az.Accounts.nuspec') {
            $x = Join-Path $folder $n
            if (Test-Path -LiteralPath $x) { Remove-Item -LiteralPath $x -Recurse -Force }
        }
        # Every program and script in it is signed: by Microsoft, or (Newtonsoft.Json) by Json.NET.
        foreach ($f in Get-ChildItem -LiteralPath $folder -Recurse -File | Where-Object { $_.Extension -in '.dll', '.psm1', '.ps1', '.psd1', '.ps1xml' }) {
            $s = Get-AuthenticodeSignature -LiteralPath $f.FullName
            $by = if ($s.SignerCertificate) { $s.SignerCertificate.Subject } else { '' }
            if ($s.Status -ne 'Valid' -or ($by -notmatch ', O=Microsoft Corporation,' -and -not ($f.Name -eq 'Newtonsoft.Json.dll' -and $by -match '^CN=Json\.NET \(\.NET Foundation\),'))) {
                Remove-Item -LiteralPath $folder -Recurse -Force
                throw "$($f.FullName) is not validly signed by Microsoft ($($s.Status)): removed $($p.Name)."
            }
        }
    }
    [IO.File]::WriteAllText($ok, $got)
}
$dlib = Join-Path $tools 'microsoft.artifactsigning.client.1.0.151\bin\x64\Azure.CodeSigning.Dlib.dll'
$signtool = @(Get-ChildItem -LiteralPath (Join-Path $tools 'microsoft.windows.sdk.buildtools.10.0.28000.3231\bin') -Recurse -Filter signtool.exe |
    Where-Object { $_.FullName -match '\\x64\\signtool\.exe$' } | Select-Object -First 1)
if (-not (Test-Path -LiteralPath $dlib) -or -not $signtool) { throw "SignTool or the signing library is missing from $tools." }
$signtool = $signtool[0].FullName
$modules = Join-Path $tools 'psmodules'
$azAccounts = Join-Path $modules 'Az.Accounts\2.16.0\Az.Accounts.psd1'
foreach ($t in $dlib, $signtool, $azAccounts) {
    $s = Get-AuthenticodeSignature -LiteralPath $t
    if ($s.Status -ne 'Valid' -or $s.SignerCertificate.Subject -notmatch '^CN=Microsoft Corporation,') { throw "$t is not signed by Microsoft." }
}

# --- sign, then check -----------------------------------------------------------------------------
$targets = @($Files | ForEach-Object {
    if (-not (Test-Path -LiteralPath $_)) { throw "No such file: $_" }
    (Resolve-Path -LiteralPath $_).ProviderPath
})
# For the signing run only: just Az.Accounts 2.16.0 among the modules, and no service identity.
$serviceVars = 'AZURE_CLIENT_ID', 'AZURE_CLIENT_SECRET', 'AZURE_CLIENT_CERTIFICATE_PATH', 'AZURE_CLIENT_CERTIFICATE_PASSWORD',
    'AZURE_CLIENT_SEND_CERTIFICATE_CHAIN', 'AZURE_USERNAME', 'AZURE_PASSWORD', 'AZURE_TENANT_ID', 'AZURE_AUTHORITY_HOST', 'AZURE_FEDERATED_TOKEN_FILE'
$kept = @{}
foreach ($n in $serviceVars) { $kept[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }
$keepPath = $env:PSModulePath
try {
    foreach ($n in $serviceVars) { [Environment]::SetEnvironmentVariable($n, $null, 'Process') }
    $env:PSModulePath = $modules + ';' + (Join-Path $PSHOME 'Modules') + ';' + (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules')
    # /d: the name that Windows shows when it asks for permission.
    & $signtool sign /v /d 'Guard & Guide' /fd SHA256 /tr 'http://timestamp.acs.microsoft.com' /td SHA256 /dlib $dlib /dmdf $config $targets
}
finally {
    $env:PSModulePath = $keepPath
    foreach ($n in $serviceVars) { [Environment]::SetEnvironmentVariable($n, $kept[$n], 'Process') }
}
if ($LASTEXITCODE) {
    throw ("SignTool could not sign ($LASTEXITCODE). Signed in? See the sign-in line at the top of " +
        "tools\signing\sign-windows.ps1. Identity validation and the certificate profile " +
        "'$($settings.CertificateProfileName)' must be done in the Artifact Signing account.")
}
foreach ($f in $targets) {
    & $signtool verify /pa /tw $f | Out-Null
    if ($LASTEXITCODE) { throw "The signature on $f does not verify." }
    $s = Get-AuthenticodeSignature -LiteralPath $f
    if ($s.Status -ne 'Valid' -or -not $s.TimeStamperCertificate) { throw "$f is not validly signed with a timestamp ($($s.Status))." }
    Write-Host ("Signed {0}: {1}" -f [IO.Path]::GetFileName($f), $s.SignerCertificate.Subject)
}
