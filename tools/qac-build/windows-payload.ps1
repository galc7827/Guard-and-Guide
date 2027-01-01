# Guard & Guide, for development: the files the Windows installer installs, from the
# repository, laid out as the install script expects (the app, its icon and its licence, collect\, qac\shared,
# qac\windows, qac\install). tools\qac-installer\build.ps1 builds them into the installer exe, so the
# exe needs nothing beside it; the tests install from a folder this makes.
#   powershell -ExecutionPolicy Bypass -File tools\qac-build\windows-payload.ps1 [-Out <folder>]
# Returns one item per file: Repo (its full path), RepoRel (its path in the repository, with /) and
# Rel (its path in the layout, with \). With -Out it also copies them there and checks every copy.
# Pure ASCII.
param([string]$Out)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$items = New-Object Collections.Generic.List[object]
function Add-One([string]$RepoRel, [string]$Rel) {
    $full = Join-Path $repo $RepoRel
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Missing: $RepoRel (build it first: see README.md, Versions and updates)." }
    $items.Add([pscustomobject]@{ Repo = $full; RepoRel = ($RepoRel -replace '\\', '/'); Rel = $Rel })
}
function Add-Tree([string]$RepoRel, [string]$Rel, [string[]]$SkipTop = @()) {
    $root = Join-Path $repo $RepoRel
    foreach ($f in Get-ChildItem -LiteralPath $root -Recurse -File -Force | Sort-Object FullName) {
        $sub = $f.FullName.Substring($root.Length + 1)
        if ($SkipTop -contains $sub.Split([char]92)[0]) { continue }
        Add-One (Join-Path $RepoRel $sub) (Join-Path $Rel $sub)
    }
}
Add-One 'apps\windows\bin\Guard and Guide.exe' 'Guard and Guide.exe'
Add-One 'apps\brand\qac.ico' 'qac.ico'
Add-One 'LICENSE' 'LICENSE.txt'
foreach ($c in 'Assess-Windows.ps1', 'WindowParts.ps1', 'Update-Windows.ps1', 'UpdateCore.ps1', 'UpdateWindow.ps1', 'FixParts.ps1', 'Fix-Windows.ps1', 'Fix-Browser.ps1', 'rules.json') { Add-One "apps\core\collect\$c" "collect\$c" }
Add-Tree 'apps\core\collect\update' 'collect\update'
# kb.json (tools\export-kb.js), the Passwords page's word lists (tools\export-password.js) and the
# Scam safety lessons (apps\shared\LESSONS.md): both apps read these files.
foreach ($j in 'kb.json', 'password.json', 'lessons.json') { Add-One "apps\shared\$j" "qac\shared\$j" }
Add-Tree 'apps\windows' 'qac\windows' @('bin', 'lib', 'obj')
foreach ($n in 'QacInstallCommon.ps1', 'QacInstallWindow.ps1', 'Install-QacWindows.ps1', 'Uninstall-QacWindows.ps1') { Add-One "apps\install\$n" "qac\install\$n" }

if ($Out) {
    if (-not [IO.Path]::IsPathRooted($Out)) { $Out = Join-Path (Get-Location) $Out }
    $Out = [IO.Path]::GetFullPath($Out)
    if ($Out.TrimEnd('\\') -ieq $repo.TrimEnd('\\')) { throw 'Out must not be the repository folder itself.' }
    foreach ($i in $items) {
        $to = Join-Path $Out $i.Rel
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
        [IO.File]::Copy($i.Repo, $to, $true)
        if ((Get-FileHash -LiteralPath $i.Repo).Hash -ne (Get-FileHash -LiteralPath $to).Hash) { throw "The copy of $($i.RepoRel) does not match." }
    }
}
$items
