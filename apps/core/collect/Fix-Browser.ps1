<#
.SYNOPSIS
    Guard & Guide: stops websites from showing notifications, in one browser of the person at the screen.

.DESCRIPTION
    Fix-Windows.ps1 runs this as that person, without administrator rights: a program with more rights than
    they have never writes in their folders. The browser is closed the way Windows closes it before a
    restart, "allowed" becomes "blocked" for the websites named in its own settings file (Preferences), and it opens
    again with its tabs. The browser keeps to that: the setting is the one its own Block makes.

    Exit code 0: done. 2: the browser did not close, so nothing was changed. 3: not everything could be
    changed. 4: it could not start.

.PARAMETER Browser
    Google Chrome, Microsoft Edge or Brave.

.PARAMETER Block
    The websites by the profile's folder, as base64 of JSON: {"Default":["news.example"]}.

.PARAMETER DataDir
    For tests: another data folder, with its own browser.

.PARAMETER Exe
    For tests: the browser's program.

.PARAMETER Direct
    For tests: the browser is started from here, not by Explorer.
#>
param(
    [string]$Browser = '',
    [string]$Block = '',
    [string]$DataDir = '',
    [string]$Exe = '',
    [switch]$Direct
)
$ErrorActionPreference = 'Stop'
$other = [bool]$DataDir
try {
    . ([IO.Path]::Combine($PSScriptRoot, 'FixParts.ps1'))
    $b = $FixBrowsers[$Browser]
    if (-not $b -or -not $b.dir) { exit 4 }
    if (-not $DataDir) { $DataDir = [IO.Path]::Combine([Environment]::GetFolderPath('LocalApplicationData'), $b.dir) }
    Add-Type -AssemblyName System.Web.Extensions
    $json = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $want = $json.DeserializeObject([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Block)))
    Initialize-FixNative
} catch { exit 4 }

# Whether a browser still uses the folder: it keeps this file open for as long as it runs.
function Test-FixInUse { return ([QacFix.Windows]::Owner($DataDir) -ne 0 -or [IO.File]::Exists([IO.Path]::Combine($DataDir, 'lockfile'))) }

# Closes the browser if it is open. $true when it is closed now; $was says what was open.
$was = @{ exe = $Exe; windows = 0; running = $false }
function Close-FixBrowser {
    $id = [QacFix.Windows]::Owner($DataDir)
    if (-not $id) { return (-not (Test-FixInUse)) }
    $main = [Diagnostics.Process]::GetProcessById($id)
    if (-not $was.exe) { $was.exe = $main.MainModule.FileName }
    if ([IO.Path]::GetFileName($was.exe) -ne $b.exe) { return $false }
    $was.running = $true
    $open = @([QacFix.Windows]::Of($id))
    $was.windows = $open.Count
    $clock = [Diagnostics.Stopwatch]::StartNew()
    if ($open.Count) {
        # (Not every window of a browser listens, such as the one that asks which profile to use.)
        foreach ($h in $open) { [QacFix.Windows]::EndSession($h); if ($main.WaitForExit(2000)) { break } }
    } else { $main.Kill() }   # at work in the background, with no window: nothing is open that could be lost
    while ($clock.Elapsed.TotalSeconds -lt 20) {
        if ($main.HasExited -and -not (Test-FixInUse)) { return $true }
        Start-Sleep -Milliseconds 100
    }
    return $false
}

# Opens it again as it was. A browser that marks that it "was restarted" brings back every window of every
# profile, and does not first ask which profile to use.
function Open-FixBrowser {
    if (-not $was.running) { return }
    $how = '--no-startup-window'
    if ($was.windows) {
        $how = '--restore-last-session'
        try {
            $state = [IO.Path]::Combine($DataDir, 'Local State')
            $text = [IO.File]::ReadAllText($state)
            $mark = '"was":{"restarted":false}'
            $k = $text.IndexOf($mark, [StringComparison]::Ordinal)
            if ($k -gt 0 -and $text.IndexOf($mark, $k + 1, [StringComparison]::Ordinal) -lt 0) { Write-FixFile $state ($text.Replace($mark, '"was":{"restarted":true}')) }
        } catch {}
    }
    if ($other) { $how += ' --no-first-run --user-data-dir="' + $DataDir + '"' }
    $started = $false
    if (-not $Direct) { try { Start-FixByExplorer $was.exe $how; $started = $true } catch {} }
    if (-not $started) { [void](Start-Process -FilePath $was.exe -ArgumentList $how -PassThru) }
    # (The app comes to the front again after its window is there.)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($was.windows -and $clock.Elapsed.TotalSeconds -lt 12 -and @([QacFix.Windows]::Of([QacFix.Windows]::Owner($DataDir))).Count -eq 0) { Start-Sleep -Milliseconds 200 }
}

# Writes a file of the browser's as a whole: a new file beside it takes its place, with its permissions.
function Write-FixFile([string]$File, [string]$Text) {
    $new = $File + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    [IO.File]::WriteAllText($new, $Text, (New-Object Text.UTF8Encoding($false)))
    try { [IO.File]::Replace($new, $File, [NullString]::Value) }
    catch { [IO.File]::Copy($new, $File, $true) }
    finally { if ([IO.File]::Exists($new)) { [IO.File]::Delete($new) } }
}

# Blocks the websites in one profile. $true when none of them is allowed there any more.
function Set-FixBlocked([string]$File, [string[]]$Hosts) {
    try {
        if (-not [IO.File]::Exists($File)) { return $true }   # no such profile any more
        $strict = New-Object Text.UTF8Encoding($false, $true)
        $old = [IO.File]::ReadAllBytes($File)
        $n = 0
        $text = [QacFix.Settings]::Block($strict.GetString($old), $Hosts, [ref]$n)
        if ($n -eq 0) { return $true }
        # Exactly those numbers may differ, nothing else.
        if ([QacFix.Settings]::Differences($old, $strict.GetBytes($text)) -ne $n) { return $false }
        Write-FixFile $File $text
        [void][QacFix.Settings]::Block($strict.GetString([IO.File]::ReadAllBytes($File)), $Hosts, [ref]$n)
        return ($n -eq 0)
    } catch { return $false }
}

$code = 0
try {
    if (-not (Close-FixBrowser)) { exit 2 }
    try {
        foreach ($p in @($want.Keys)) {
            if ($p -cnotmatch $FixProfileName -or -not (Set-FixBlocked ([IO.Path]::Combine($DataDir, $p, 'Preferences')) ([string[]]@($want[$p])))) { $code = 3 }
        }
    } finally { Open-FixBrowser }
} catch { if ($code -eq 0) { $code = 3 } }
exit $code
