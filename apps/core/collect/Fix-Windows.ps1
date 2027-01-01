<#
.SYNOPSIS
    Guard & Guide: does what a button in the report asks for.

.DESCRIPTION
    The app's window runs this hidden, with its own rights (administrator), and writes one line to its
    standard input: what to do, as base64 of JSON. Answers are lines that start with @@QAC@@, as from the check.

    { do: "settings", ids: ["pua", "firewall"] }
        Turns protection on, and reads each setting back: { t: "setting", id, ok }.
    { do: "block", sid, browsers: [{ browser, profiles: { "Default": ["news.example"] } }] }
        Stops websites from showing notifications (Fix-Browser.ps1, as the person at the screen: sid):
        { t: "browser", browser, code }, the code of Fix-Browser.ps1.
    { do: "show", local, sid, browser, profile, id, window }
        Opens the browser on one extension's own page: { t: "shown", ok, window }. Only the person can remove
        it there. local is their AppData\Local folder; window the one that showed the extension before this
        one in the same profile, or 0: it is used again.
    It ends with { t: "done" }.

.PARAMETER DataDir
    For tests: another data folder for the browser.

.PARAMETER BrowserExe
    For tests: the browser's program.

.PARAMETER Direct
    For tests: programs are started from here, not by Explorer or as another account.
#>
param([string]$DataDir = '', [string]$BrowserExe = '', [switch]$Direct)
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
function Send-Fix($Object) { [Console]::Out.WriteLine('@@QAC@@' + (ConvertTo-Json -Compress -Depth 5 -InputObject $Object)); [Console]::Out.Flush() }

$ask = $null
try {
    $ask = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String([Console]::In.ReadLine())) | ConvertFrom-Json
    . ([IO.Path]::Combine($PSScriptRoot, 'FixParts.ps1'))
} catch { [Console]::Error.WriteLine($_.Exception.Message); exit 4 }

# ---------------------------------------------------------------- settings --

# Turns one kind of protection on. $true when Windows says it is on now (read as the check reads it).
function Set-FixProtection([string]$Id) {
    try {
        switch ($Id) {
            'pua' {
                Set-MpPreference -PUAProtection Enabled -ErrorAction Stop
                return ([int](Get-MpPreference -ErrorAction Stop).PUAProtection -eq 1)
            }
            'defender' {
                Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop
                # (It starts by itself, in a moment.)
                foreach ($n in 1..20) {
                    $now = Get-MpComputerStatus -ErrorAction Stop
                    if ($now.AntivirusEnabled -and $now.RealTimeProtectionEnabled) { return $true }
                    Start-Sleep -Milliseconds 500
                }
                return $false
            }
            'signatures' {
                Update-MpSignature -ErrorAction Stop
                return ([int](Get-MpComputerStatus -ErrorAction Stop).AntivirusSignatureAge -le 2)
            }
            'smartscreen' {
                # (A work or school may have set it: that is left as it is.)
                $set = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -ErrorAction SilentlyContinue).EnableSmartScreen
                if ($null -ne $set) { return ("$set" -eq '1') }
                $key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer'
                Set-ItemProperty -LiteralPath $key -Name SmartScreenEnabled -Value 'Warn' -Type String -ErrorAction Stop
                return ((Get-ItemProperty -LiteralPath $key -ErrorAction Stop).SmartScreenEnabled -eq 'Warn')
            }
            'firewall' {
                $service = Get-Service -Name MpsSvc -ErrorAction Stop
                if ($service.Status -ne 'Running') { Set-Service -Name MpsSvc -StartupType Automatic -ErrorAction Stop; Start-Service -Name MpsSvc -ErrorAction Stop }
                Set-NetFirewallProfile -All -Enabled True -ErrorAction Stop
                return (@(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop | Where-Object { "$($_.Enabled)" -ne 'True' }).Count -eq 0)
            }
        }
    } catch { [Console]::Error.WriteLine($Id + ': ' + $_.Exception.Message) }
    return $false
}

# ----------------------------------------------------------- notifications --

function Invoke-FixBlock([string]$Browser, $Profiles, [string]$Sid) {
    $text = ConvertTo-Json -Compress -Depth 4 -InputObject $Profiles
    $exe = [IO.Path]::Combine($PSHOME, 'powershell.exe')
    $a = '-NoProfile -ExecutionPolicy Bypass -File "' + [IO.Path]::Combine($PSScriptRoot, 'Fix-Browser.ps1') + '" -Browser "' + $Browser + '" -Block ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text))
    if ($DataDir) { $a += ' -DataDir "' + $DataDir + '"' }
    if ($BrowserExe) { $a += ' -Exe "' + $BrowserExe + '"' }
    if ($Direct) {
        $p = Start-Process -FilePath $exe -ArgumentList ($a + ' -Direct') -WindowStyle Hidden -PassThru
        # (Kept: without it the exit code cannot be read.)
        $handle = $p.Handle
        if (-not $p.WaitForExit(90000) -or -not $handle) { return 4 }
        return $p.ExitCode
    }
    $r = Invoke-AsUser $exe $a 90 $Sid $null $true
    if ($null -eq $r.code) { return 4 }
    return $r.code
}

# -------------------------------------------------------------- extensions --

# The browser's program: the one that runs, or where Windows has it, for the PC or for this account.
function Get-FixBrowserExe($Browser, [string]$Dir, [string]$Local, [string]$Sid) {
    if ($BrowserExe) { return $BrowserExe }
    if ($Dir) {
        $id = [QacFix.Windows]::Owner($Dir)
        if ($id) { try { $f = [Diagnostics.Process]::GetProcessById($id).MainModule.FileName; if ([IO.Path]::GetFileName($f) -eq $Browser.exe) { return $f } } catch {} }
    }
    $keys = @('HKLM:\SOFTWARE', 'HKLM:\SOFTWARE\WOW6432Node')
    if ($Sid -match '^S-1-[\d-]+$') { $keys = @('Registry::HKEY_USERS\' + $Sid + '\SOFTWARE') + $keys }
    foreach ($k in $keys) {
        try {
            $f = "$((Get-Item -LiteralPath ($k + '\Microsoft\Windows\CurrentVersion\App Paths\' + $Browser.exe) -ErrorAction Stop).GetValue(''))".Trim('"')
            if ([IO.Path]::GetFileName($f) -eq $Browser.exe -and [IO.File]::Exists($f)) { return $f }
        } catch {}
    }
    return ''
}

# Puts an address of the browser's own in the address bar of its window, as if typed there. $true when it has
# gone there: the bar then shows its short form, without the "?id=" part.
function Set-FixAddress([IntPtr]$Window, $Box, [string]$Url) {
    foreach ($n in 1..3) {
        try {
            $bar = $Box.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern)
            $bar.SetValue($Url)
            # (Enter only in the address bar, never on the page: that could press something there.)
            if (-not $Box.Current.HasKeyboardFocus) { throw 'not in the address bar' }
            [QacFix.Windows]::PressEnter($Window)
            $wait = [Diagnostics.Stopwatch]::StartNew()
            while ($wait.Elapsed.TotalSeconds -lt 3) {
                Start-Sleep -Milliseconds 150
                if ($bar.Current.Value -ne $Url -and -not [QacFix.Windows]::Title($Window).StartsWith('about:blank')) { return $true }
            }
        } catch { Start-Sleep -Milliseconds 300 }
    }
    return $false
}

# Opens the browser on the extension's own page. A browser takes no such address from another program, so it
# goes in the address bar of a new window. Returns whether it is there, and the window.
function Show-FixExtension($Ask) {
    $b = $FixBrowsers["$($Ask.browser)"]
    $r = @{ t = 'shown'; ok = $false; window = 0 }
    if (-not $b) { return $r }
    Initialize-FixNative
    $dir = ''
    if ($b.dir) { $dir = [IO.Path]::Combine("$($Ask.local)", $b.dir); if ($DataDir) { $dir = $DataDir } }
    $exe = Get-FixBrowserExe $b $dir "$($Ask.local)" "$($Ask.sid)"
    if (-not $exe) { return $r }
    if (-not $b.page) {
        # Firefox: its page of extensions; which one is said in the app.
        if ($Direct) { [void](Start-Process -FilePath $exe -ArgumentList 'about:addons') } else { Start-FixByExplorer $exe 'about:addons' }
        return $r
    }
    if ("$($Ask.profile)" -cnotmatch $FixProfileName -or "$($Ask.id)" -cnotmatch $FixExtensionId) { return $r }
    $before = @([QacFix.Windows]::Of([QacFix.Windows]::Owner($dir)))
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    $is = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ClassNameProperty, 'OmniboxViewViews')
    $url = $b.page + $Ask.id
    # The window of the extension before this one, when it still shows the page of extensions.
    try {
        $h = [IntPtr][int64]"$($Ask.window)"
        if ($before -contains $h) {
            $box = [Windows.Automation.AutomationElement]::FromHandle($h).FindFirst('Descendants', $is)
            $there = "$($box.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).Current.Value)"
            if ($there.StartsWith($b.page.Split('?')[0].TrimEnd('/')) -and (Set-FixAddress $h $box $url)) { $r.window = $h.ToInt64(); $r.ok = $true; return $r }
        }
    } catch {}
    $a = '--profile-directory="' + $Ask.profile + '" --new-window about:blank'
    if ($DataDir) { $a += ' --no-first-run --user-data-dir="' + $DataDir + '"' }
    if ($Direct) { [void](Start-Process -FilePath $exe -ArgumentList $a) } else { Start-FixByExplorer $exe $a }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $box = $null
    while (-not $box -and $clock.Elapsed.TotalSeconds -lt 20) {
        Start-Sleep -Milliseconds 200
        foreach ($h in @([QacFix.Windows]::Of([QacFix.Windows]::Owner($dir)))) {
            if ($before -contains $h -or -not [QacFix.Windows]::Title($h).StartsWith('about:blank')) { continue }
            $r.window = $h.ToInt64()
            try { $box = [Windows.Automation.AutomationElement]::FromHandle($h).FindFirst('Descendants', $is) } catch {}
            break
        }
    }
    if (-not $box) { return $r }
    $r.ok = (Set-FixAddress ([IntPtr]$r.window) $box $url)
    return $r
}

# -------------------------------------------------------------------- work --

switch ("$($ask.do)") {
    'settings' { foreach ($id in @($ask.ids)) { Send-Fix @{ t = 'setting'; id = "$id"; ok = [bool](Set-FixProtection "$id") } } }
    'block' {
        if (-not $Direct) {
            . ([IO.Path]::Combine($PSScriptRoot, 'UpdateCore.ps1'))
            Initialize-Upd @{ Quiet = $true; Windowed = $true }
        }
        foreach ($x in @($ask.browsers)) {
            $code = 4
            try { if ($FixBrowsers["$($x.browser)"]) { $code = Invoke-FixBlock "$($x.browser)" $x.profiles "$($ask.sid)" } } catch { [Console]::Error.WriteLine($_.Exception.Message) }
            Send-Fix @{ t = 'browser'; browser = "$($x.browser)"; code = $code }
        }
    }
    'show' {
        $r = @{ t = 'shown'; ok = $false; window = 0 }
        try { $r = Show-FixExtension $ask } catch { [Console]::Error.WriteLine($_.Exception.Message) }
        Send-Fix $r
    }
}
Send-Fix @{ t = 'done' }
exit 0
