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
# Studio, managed identity and so on) are turned off in windows-signing.json, so an account signed in
# there is never used. AZURE_CLIENT_ID and the other EnvironmentCredential variables, when set, would
# still win: leave them unset.
# SignTool and Microsoft's signing library come from nuget.org, pinned to the versions and SHA-256
# below, into %LOCALAPPDATA%\QAC\signing-tools (or QAC_SIGNING_TOOLS) the first time; nothing needs
# administrator rights. They need the .NET 8 runtime.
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
$tools = $env:QAC_SIGNING_TOOLS
if (-not $tools) { $tools = Join-Path $env:LOCALAPPDATA 'QAC\signing-tools' }
$packages = @(
    @{ Id = 'microsoft.artifactsigning.client'; Version = '1.0.151'; Sha256 = '35375A4BC4E1102DA729FC3D8D9925F774C3BAAE6B8B7FF6398D948CA9AB0D8A' }
    @{ Id = 'microsoft.windows.sdk.buildtools'; Version = '10.0.28000.3231'; Sha256 = '8A4264AE5B6294FBE74718F954FE276A5EE88C0DF2B2483A6E5F53CE2BE963D0' }
)
[void][IO.Directory]::CreateDirectory($tools)
Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach ($p in $packages) {
    $base = $p.Id + '.' + $p.Version
    $folder = Join-Path $tools $base
    if (Test-Path -LiteralPath (Join-Path $folder '.ok')) { continue }
    $nupkg = Join-Path $tools ($base + '.nupkg')
    if (-not (Test-Path -LiteralPath $nupkg)) {
        Write-Host "Getting $base from nuget.org..."
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -OutFile $nupkg ('https://api.nuget.org/v3-flatcontainer/{0}/{1}/{2}.nupkg' -f $p.Id, $p.Version, $base)
    }
    $got = (Get-FileHash -LiteralPath $nupkg -Algorithm SHA256).Hash
    if ($got -ne $p.Sha256) { Remove-Item -LiteralPath $nupkg -Force; throw "$base does not match its pinned SHA-256: removed." }
    if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
    [IO.Compression.ZipFile]::ExtractToDirectory($nupkg, $folder)
    [IO.File]::WriteAllText((Join-Path $folder '.ok'), $got)
}
$dlib = Join-Path $tools 'microsoft.artifactsigning.client.1.0.151\bin\x64\Azure.CodeSigning.Dlib.dll'
$signtool = @(Get-ChildItem -LiteralPath (Join-Path $tools 'microsoft.windows.sdk.buildtools.10.0.28000.3231\bin') -Recurse -Filter signtool.exe |
    Where-Object { $_.FullName -match '\\x64\\signtool\.exe$' } | Select-Object -First 1)
if (-not (Test-Path -LiteralPath $dlib) -or -not $signtool) { throw "SignTool or the signing library is missing from $tools." }
$signtool = $signtool[0].FullName
# Sign-in: the signing library asks Azure PowerShell for a token through Windows PowerShell, which
# cannot read the SecureString token it asks Az.Accounts 2.17 and later for. So the signing run sees
# only Az.Accounts 2.16.0, kept in the tools folder; it reads the same saved sign-in that Connect-AzAccount
# made, with whichever version.
$modules = Join-Path $tools 'psmodules'
$azAccounts = Join-Path $modules 'Az.Accounts\2.16.0\Az.Accounts.psd1'
if (-not (Test-Path -LiteralPath $azAccounts)) {
    Write-Host 'Getting Az.Accounts 2.16.0 from the PowerShell Gallery...'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    # Save-Module needs the NuGet provider; installed for this user only, without asking.
    if (-not (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue | Where-Object { $_.Version -ge [version]'2.8.5.201' })) {
        Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force | Out-Null
    }
    Save-Module -Name Az.Accounts -RequiredVersion 2.16.0 -Repository PSGallery -Path $modules -Force
}
foreach ($t in $dlib, $signtool, $azAccounts) {
    $s = Get-AuthenticodeSignature -LiteralPath $t
    if ($s.Status -ne 'Valid' -or $s.SignerCertificate.Subject -notmatch '^CN=Microsoft Corporation,') { throw "$t is not signed by Microsoft." }
}

# --- sign, then check -----------------------------------------------------------------------------
$targets = @($Files | ForEach-Object {
    if (-not (Test-Path -LiteralPath $_)) { throw "No such file: $_" }
    (Resolve-Path -LiteralPath $_).ProviderPath
})
$keepPath = $env:PSModulePath
try {
    $env:PSModulePath = $modules + ';' + (Join-Path $PSHOME 'Modules') + ';' + (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules')
    & $signtool sign /v /fd SHA256 /tr 'http://timestamp.acs.microsoft.com' /td SHA256 /dlib $dlib /dmdf $config $targets
}
finally { $env:PSModulePath = $keepPath }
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
