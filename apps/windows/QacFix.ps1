# Guard & Guide (Windows): the buttons in the report that put something right. Block notifications from
# websites, go to a browser extension to remove it, and turn protection on. What can be put right, and the
# words, come with the report (attention[].fix, docs\DESIGN.md). Each opens the app's own question box with a
# list in it (Overlay in QacWindow.xaml.ps1); the work is done by collect\Fix-Windows.ps1, hidden. Afterwards
# the problem's card says what was done, until the next check. A website or an extension has the choice of the
# Updates page beside it (New-QacChoice): the app suggests Block or Remove, and what the person keeps instead is
# remembered (kept.json). Needs collect\FixParts.ps1. Pure ASCII.
# Dot-sourced by QacApp.ps1.

# The person at the screen: their account's id, their folder's name (as the check has it) and their
# AppData\Local folder. With a separate administrator account the app runs as that one, on their desktop.
function Get-QacScreenPerson {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    try {
        $session = [Diagnostics.Process]::GetCurrentProcess().SessionId
        $desk = Get-Process explorer -IncludeUserName -ErrorAction Stop | Where-Object { $_.SessionId -eq $session -and $_.UserName } | Select-Object -First 1
        if ($desk) { $sid = ([Security.Principal.NTAccount]$desk.UserName).Translate([Security.Principal.SecurityIdentifier]).Value }
    } catch {}
    $dir = ''
    try { $dir = [Environment]::ExpandEnvironmentVariables("$((Get-ItemProperty -LiteralPath ('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\' + $sid) -ErrorAction Stop).ProfileImagePath)") } catch {}
    if (-not $dir) { $dir = [Environment]::GetFolderPath('UserProfile') }
    return @{ sid = $sid; user = [IO.Path]::GetFileName($dir.TrimEnd('\')); local = [IO.Path]::Combine($dir, 'AppData\Local') }
}

# Whether a browser of the person at the screen is open, with a window (Edge may also run without one).
function Test-QacBrowserOpen([string]$Browser) {
    $b = $FixBrowsers[$Browser]
    if (-not $b -or -not $b.dir) { return $false }
    try {
        $h = [QacApp.Taskbar]::FindWindowExW([IntPtr]::new(-3), [IntPtr]::Zero, 'Chrome_MessageWindow', [IO.Path]::Combine($script:QS.fix.person.local, $b.dir))
        if ($h -eq [IntPtr]::Zero) { return $false }
        $id = 0
        [void][QacApp.Taskbar]::GetWindowThreadProcessId($h, [ref]$id)
        return ([Diagnostics.Process]::GetProcessById($id).MainWindowHandle -ne [IntPtr]::Zero)
    } catch { return $false }
}

# What has been put right since the check, by the report's item, so that it is not asked for again.
function Get-QacFixKey($Item) { return "$($Item.name)|$($Item.where)" }
function Get-QacFixLeft { $d = $script:QS.fixDone[$script:QS.fix.id]; return @($script:QS.fix.every | Where-Object { -not $d -or $d.keys -notcontains (Get-QacFixKey $_) }) }
function Get-QacFixPlaces($Item) { return @($Item.places | Where-Object { $_ -and "$($_.user)" -eq $script:QS.fix.person.user }) }
# "1 website ..." or "3 websites ..." for these lines. (One that was allowed in two browsers is one website, as on the card.)
function Get-QacFixCount($Words, $Items) {
    $n = $(if ($script:QS.fix.fix.kind -eq 'notifications') { @($Items | ForEach-Object { "$($_.name)" } | Select-Object -Unique).Count } else { @($Items).Count })
    return $(if ($n -eq 1) { "$($Words.one)" } else { "$($Words.many)".Replace('{n}', "$n") })
}
function Join-QacNames($Names) { $l = @($Names); if ($l.Count -lt 2) { return "$($l[0])" }; return (($l[0..($l.Count - 2)] -join ', ') + ' and ' + $l[-1]) }

# ------------------------------------------------------------------ the box --

function Show-QacFix([string]$Id) {
    $S = $script:QS
    if ($S.fixBusy -or -not $S.model) { return }
    $a = @(@($S.model.attention) + @($S.model.sections | ForEach-Object { $_.items }) | Where-Object { $_ -and "$($_.id)" -eq $Id })[0]
    if (-not $a -or -not $a.fix) { return }
    if ($S.updateBusy) { Show-QacDialog 'Updates are running' 'Wait for the updates to finish, then try again.' 'OK' ''; return }
    if ($S.checking) { Show-QacDialog 'Your computer is being checked' 'Wait for the check to finish, then try again.' 'OK' ''; return }
    if (-not [IO.File]::Exists($S.paths.FixScript)) { Show-QacDialog "$($a.fix.title)" 'Some of the app''s files are missing. Install Guard & Guide again.' 'OK' ''; return }
    $S.fix = @{ id = $Id; fix = $a.fix; words = $a.fix.words; every = @($a.fix.items | Where-Object { $_ } | ForEach-Object { QacClone $_ }); person = (Get-QacScreenPerson); rows = @() }
    Read-QacFixKept
    $S.fix.items = @(Get-QacFixLeft)
    switch ("$($a.fix.kind)") {
        'notifications' { Show-QacFixWebsites }
        'extensions' { Show-QacFixExtensions }
        'settings' { Show-QacFixProtection }
    }
}

# The list in the box, empty, under its words.
function Open-QacFixItems([string]$Margin = '0,14,0,0') {
    $p = $script:QS.DlgItems
    $p.Children.Clear()
    $p.Margin = $Margin
    $p.Visibility = 'Visible'
    return $p
}

# A line that something is at work, with the turning ring, and no buttons until it has ended.
function Show-QacFixBusy([string]$Text) {
    $S = $script:QS
    Show-QacDialog "$($S.fix.fix.title)" '' 'OK' ''
    $S.DlgYes.Visibility = 'Collapsed'
    $g = New-Object Windows.Controls.Grid
    Add-QacColumns $g @('Auto', '*')
    $ring = New-StatusIcon 'running' 24
    $ring.VerticalAlignment = 'Center'
    [void]$g.Children.Add($ring)
    $t = New-QacWrapText $Text 16 '#101828'
    $t.Margin = '14,0,0,0'; $t.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($t, 1)
    [void]$g.Children.Add($t)
    [void](Open-QacFixItems '0,16,0,6').Children.Add($g)
    Invoke-QacSay $Text
}

# How it ended, and the same on the problem's card. Rows: lists of @(kind of dot, words). Yes and Then: another
# button than OK, and what it does.
function Show-QacFixEnd($Rows, [string]$Yes = 'OK', [string]$No = '', [scriptblock]$Then = $null) {
    $S = $script:QS
    Show-QacDialog "$($S.fix.fix.title)" '' $Yes $No $Then 'fix'
    $p = Open-QacFixItems '0,16,0,0'
    $lines = @()
    foreach ($r in $Rows) {
        $g = New-Object Windows.Controls.Grid
        if ($lines.Count) { $g.Margin = '0,14,0,0' }
        Add-QacColumns $g @('Auto', '*')
        $d = New-QacDot $r[0] 22
        $d.VerticalAlignment = 'Top'
        [void]$g.Children.Add($d)
        $t = New-QacWrapText $r[1] 16 '#101828'
        $t.Margin = '12,0,0,0'
        [Windows.Controls.Grid]::SetColumn($t, 1)
        [void]$g.Children.Add($t)
        [void]$p.Children.Add($g)
        $lines += $r[1]
    }
    [Windows.Automation.AutomationProperties]::SetHelpText($S.DlgYes, ($lines -join "`n"))
    Invoke-QacSay ($lines -join ' ')
}

# What the card says from now on: what was put right (Keys: those items), and what the person keeps; nothing when neither
# is so. The button goes when nothing is left that this person can do; when all of that is kept, it is there to change it.
function Set-QacFixDone([string]$Text, [string[]]$Keys) {
    $S = $script:QS; $f = $S.fix
    $d = @{ text = $Text; keys = @($Keys) }
    $S.fixDone[$f.id] = $d
    $left = @(Get-QacFixLeft | Where-Object { -not $_.places -or @(Get-QacFixPlaces $_).Count })
    $kept = @($left | Where-Object { $_.kept })
    if ($kept.Count) { $d.text = "$Text $(Get-QacFixCount $f.words.keptDone $kept)".Trim() }
    $d.all = (-not $left.Count)
    $d.change = ($kept.Count -gt 0 -and $kept.Count -eq $left.Count)
    if (-not $d.text) { $S.fixDone.Remove($f.id) }
    $slot = $script:QacFixSlots[$f.id]
    if (-not $slot) { return }
    # (The button that was pressed has just been replaced: the focus goes to what is there now.)
    Update-QacFixSlot $slot
    $to = $slot.Children[$slot.Children.Count - 1]
    if ($S.Overlay.Visibility -eq 'Visible') { $S.dialogBack = $to } else { [void]$to.Focus() }
}

# ------------------------------------------------------------- Block or Keep --

# A place's line in kept.json, as the report's engine knows it.
function Get-QacFixKeptKey($Item, $Place) {
    $kind = $(if ($script:QS.fix.fix.kind -eq 'extensions') { 'extension' } else { 'website' })
    return (QacKeptKey $kind $Place $(if ($Place.id) { "$($Place.id)" } else { "$($Item.name)" }))
}

# Which lines the person keeps now.
function Read-QacFixKept {
    $S = $script:QS; $f = $S.fix
    if ($f.fix.kind -eq 'settings') { return }
    $now = QacKept (Get-QacKept $S.paths) $null
    foreach ($it in $f.every) {
        $mine = @(Get-QacFixPlaces $it)
        $it.kept = ($mine.Count -gt 0 -and -not @($mine | Where-Object { -not $now.ContainsKey((Get-QacFixKeptKey $it $_)) }).Count)
    }
}

# Remembers the choices of the list, so that the next checks do not suggest what is kept: keptSaved says whether that
# worked.
function Save-QacFixKept {
    $S = $script:QS; $f = $S.fix
    $list = @(Get-QacKept $S.paths)
    $now = QacKept $list $null
    $at = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [Globalization.CultureInfo]::InvariantCulture)
    $new = $false
    foreach ($r in $f.rows) {
        foreach ($p in $r.mine) {
            $key = Get-QacFixKeptKey $r.item $p
            if ($now.ContainsKey($key) -ne $r.act) { continue }
            $new = $true
            if ($r.act) {
                $now.Remove($key)
                foreach ($x in $list) { if ((QacKept @($x) $null).ContainsKey($key)) { $x['until'] = $at } }
            } else {
                $now[$key] = $true
                $list += [ordered]@{ kind = $(if ($f.fix.kind -eq 'extensions') { 'extension' } else { 'website' }); name = "$($r.item.name)"; id = "$($p.id)"; browser = "$($p.browser)"; user = "$($p.user)"; at = $at }
            }
        }
    }
    $f.keptSaved = (-not $new -or (Save-QacDataFile $S.paths $S.paths.KeptFile ([ordered]@{ version = 1; kept = [object[]]$list })))
    if ($f.keptSaved) { foreach ($r in $f.rows) { if ($r.mine.Count) { $r.item.kept = -not $r.act } } }
}

# The line about them for the box at the end.
function Get-QacFixKeptRow {
    $f = $script:QS.fix
    $kept = @($f.rows | Where-Object { $_.mine.Count -and -not $_.act } | ForEach-Object { $_.item })
    if (-not $kept.Count) { return }
    if ($f.keptSaved) { , @('good', (Get-QacFixCount $f.words.keptDone $kept)) } else { , @('attention', "$($f.words.keptNot)") }
}

# A line of the list: what it is, and the choice beside it. The app suggests the first word, unless the person chose
# before to keep it. Another account's has no choice here.
function Add-QacFixLine($Panel, $Item, $About, [string]$Name) {
    $f = $script:QS.fix
    $row = @{ item = $Item; mine = @(Get-QacFixPlaces $Item); act = $false; bar = (New-Object Windows.Controls.Border); state = '' }
    $row.act = ($row.mine.Count -gt 0 -and -not $Item.kept)
    $g = New-Object Windows.Controls.Grid
    $g.Margin = '0,0,0,18'
    Add-QacColumns $g @('4', '12', '*', 'Auto')
    $row.bar.CornerRadius = 2
    [void]$g.Children.Add($row.bar)
    $About.VerticalAlignment = 'Center'; $About.Margin = '0,0,14,0'
    [Windows.Controls.Grid]::SetColumn($About, 2)
    [void]$g.Children.Add($About)
    if ($row.mine.Count) {
        $row.choice = New-QacChoice @(@('act', "$($f.fix.yes)", '#B54708'), @('keep', "$($f.words.keepYes)", '#101828')) $(if ($row.act) { 'act' } else { 'keep' }) $Name { param($Row, $Key) $Row.act = ($Key -eq 'act'); Update-QacFixChoices } $row
        [Windows.Controls.Grid]::SetColumn($row.choice, 3)
        [void]$g.Children.Add($row.choice)
    }
    [void]$Panel.Children.Add($g)
    $f.rows += $row
}

# After each choice: the button's word (Keep, when nothing is left to do), the lines' colours, and what happens to a
# browser that is open.
function Update-QacFixChoices {
    $S = $script:QS; $f = $S.fix
    $mine = @($f.rows | Where-Object { $_.mine.Count })
    $act = @($mine | Where-Object { $_.act })
    foreach ($r in $f.rows) { $r.bar.Background = Get-Brush $(if ($r.act) { '#F79009' } else { '#00FFFFFF' }) }
    $S.DlgYes.Content = $(if ($act.Count -or -not $mine.Count) { "$($f.fix.yes)" } else { "$($f.words.keepYes)" })
    $S.DlgYes.IsEnabled = ($mine.Count -gt 0)
    if ($f.note) {
        $open = @($act | ForEach-Object { $_.mine } | ForEach-Object { "$($_.browser)" } | Select-Object -Unique | Where-Object { $f.open -contains $_ } | ForEach-Object { $FixBrowsers[$_].short })
        $f.note.Child.Text = $(if ($open.Count) { "$(if ($open.Count -eq 1) { $f.words.open } else { $f.words.openMany })".Replace('{browser}', (Join-QacNames $open)) } else { '' })
        $f.note.Visibility = $(if ($open.Count) { 'Visible' } else { 'Collapsed' })
    }
    Set-QacFixHelp
}

# A few words above or under the list. Strong: what happens to something the person has open.
function New-QacFixNote([string]$Text, [bool]$Strong = $false) {
    $t = New-QacWrapText $Text 14.5 $(if ($Strong) { '#93370D' } else { '#667085' })
    if (-not $Strong) { $t.Margin = '16,0,0,12'; return $t }
    $b = New-Object Windows.Controls.Border
    $b.Background = Get-Brush '#FFFAEB'; $b.CornerRadius = 10; $b.Padding = '14,10,14,11'; $b.Margin = '0,0,0,18'
    $b.Child = $t
    return $b
}

# A screen reader says the question's words with its button.
function Set-QacFixHelp {
    $S = $script:QS
    $all = @($S.DlgTitle.Text) + @($S.DlgText.Text)
    foreach ($c in $S.DlgItems.Children) {
        $t = $(if ($c -is [Windows.Controls.Border] -and $c.Visibility -eq 'Visible') { $c.Child } else { $c })
        if ($t -is [Windows.Controls.TextBlock]) { $all += $t.Text }
    }
    [Windows.Automation.AutomationProperties]::SetHelpText($S.DlgYes, (@($all | Where-Object { $_ }) -join "`n"))
}

# ----------------------------------------------------------------- the work --

# Runs Fix-Windows.ps1 hidden with a request; Then gets its answers when it has ended (Watch-QacFixWork).
function Start-QacFixWork($Ask, [int]$Seconds, [scriptblock]$Then) {
    $S = $script:QS
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = [IO.Path]::Combine($PSHOME, 'powershell.exe')
    $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $S.paths.FixScript + '"'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    $psi.WorkingDirectory = [Environment]::SystemDirectory
    $w = @{ answers = @(); clock = [Diagnostics.Stopwatch]::StartNew(); limit = $Seconds; then = $Then; read = $null }
    try {
        $p = [Diagnostics.Process]::Start($psi)
        $w.proc = $p
        $w.read = $p.StandardOutput.ReadLineAsync()
        $w.err = $p.StandardError.ReadToEndAsync()
        $p.StandardInput.WriteLine([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -Compress -Depth 6 -InputObject $Ask))))
        $p.StandardInput.Close()
    } catch { & $Then @(); return }
    $S.fixWork = $w
    $S.fixBusy = $true
    $S.fixTimer.Start()
}

function Watch-QacFixWork {
    $S = $script:QS
    $w = $S.fixWork
    if (-not $w) { $S.fixTimer.Stop(); return }
    while ($w.read -and $w.read.IsCompleted) {
        $line = $null
        try { $line = $w.read.Result } catch {}
        if ($null -eq $line) { $w.read = $null; break }
        $w.read = $w.proc.StandardOutput.ReadLineAsync()
        if ($line.StartsWith('@@QAC@@')) { try { $w.answers += ($line.Substring(7) | ConvertFrom-Json) } catch {} }
    }
    $late = ($w.clock.Elapsed.TotalSeconds -ge $w.limit)
    if (-not $late -and ($w.read -or -not $w.proc.HasExited)) { return }
    $S.fixTimer.Stop()
    $S.fixWork = $null
    if (-not $w.proc.HasExited) { try { & ([IO.Path]::Combine([Environment]::SystemDirectory, 'taskkill.exe')) /PID $w.proc.Id /T /F 2>&1 | Out-Null } catch {} }
    try { $w.proc.Dispose() } catch {}
    $S.fixBusy = $false
    & $w.then $w.answers
}

# ----------------------------------------------------------- notifications --

function Show-QacFixWebsites {
    $S = $script:QS; $f = $S.fix; $w = $f.words
    Show-QacDialog "$($f.fix.title)" "$($f.fix.text)" "$($f.fix.yes)" 'Cancel' { Start-QacFixWebsites } 'fix'
    $p = Open-QacFixItems '0,16,0,-14'
    # What happens to a browser that is open comes first: a long list may be scrolled.
    $f.open = @($f.items | ForEach-Object { Get-QacFixPlaces $_ } | ForEach-Object { "$($_.browser)" } | Select-Object -Unique | Where-Object { Test-QacBrowserOpen $_ })
    $f.note = New-QacFixNote '' $true
    [void]$p.Children.Add($f.note)
    $others = @()
    foreach ($it in $f.items) {
        $sp = New-Object Windows.Controls.StackPanel
        [void]$sp.Children.Add((New-QacWrapText "$($it.name)" 15 '#101828' 'SemiBold'))
        [void]$sp.Children.Add((New-QacWrapText "$($it.where)" 14 '#667085'))
        Add-QacFixLine $p $it $sp "$($it.name), $($it.where)"
        if (-not $f.rows[-1].mine.Count) { foreach ($x in @($it.places)) { if ($x -and $others -notcontains "$($x.user)") { $others += "$($x.user)" } } }
    }
    foreach ($o in $others) { [void]$p.Children.Add((New-QacFixNote ("$($w.other)".Replace('{name}', $o)))) }
    Update-QacFixChoices
}

function Start-QacFixWebsites {
    $S = $script:QS; $f = $S.fix
    $f.chosen = @($f.rows | Where-Object { $_.act })
    Save-QacFixKept
    if (-not $f.chosen.Count) { Complete-QacFixWebsites @(); return }
    $by = [ordered]@{}
    foreach ($r in $f.chosen) {
        foreach ($x in $r.mine) {
            $b = "$($x.browser)"; $k = "$($x.profile)"
            if (-not $by.Contains($b)) { $by[$b] = @{} }
            if (-not $by[$b].ContainsKey($k)) { $by[$b][$k] = @() }
            $by[$b][$k] += "$($r.item.name)"
        }
    }
    Show-QacFixBusy "$($f.words.busy)"
    Start-QacFixWork @{ do = 'block'; sid = $f.person.sid; browsers = @($by.Keys | ForEach-Object { @{ browser = $_; profiles = $by[$_] } }) } (30 + 100 * $by.Count) { param($Answers) Complete-QacFixWebsites $Answers }
}

function Complete-QacFixWebsites($Answers) {
    $S = $script:QS; $f = $S.fix; $w = $f.words
    $code = @{}
    foreach ($a in @($Answers | Where-Object { $_.t -eq 'browser' })) { $code["$($a.browser)"] = [int]$a.code }
    $ok = @($f.chosen | Where-Object { @($_.mine | Where-Object { $code["$($_.browser)"] -ne 0 }).Count -eq 0 })
    $rows = @(if ($ok.Count) { , @('good', (Get-QacFixCount $w.done @($ok | ForEach-Object { $_.item }))) }) + @(Get-QacFixKeptRow)
    $keys = @(if ($S.fixDone[$f.id]) { $S.fixDone[$f.id].keys }) + @($ok | ForEach-Object { Get-QacFixKey $_.item })
    Set-QacFixDone $(if ($keys.Count) { Get-QacFixCount $w.done @($f.every | Where-Object { $keys -contains (Get-QacFixKey $_) }) } else { '' }) $keys
    $all = @($f.chosen | ForEach-Object { $_.mine } | ForEach-Object { "$($_.browser)" } | Select-Object -Unique)
    $stuck = @($all | Where-Object { $code[$_] -eq 2 } | ForEach-Object { $FixBrowsers[$_].short })
    foreach ($b in $stuck) { $rows += , @('attention', "$($w.stuck)".Replace('{browser}', $b)) }
    if (@($all | Where-Object { $code[$_] -ne 0 -and $code[$_] -ne 2 }).Count) { $rows += , @('attention', "$($w.failed)") }
    Show-QacFixEnd $rows
    # (The browser opened again in front.)
    try { [void]$S.win.Activate() } catch {}
}

# -------------------------------------------------------------- extensions --

# Whether an extension is still there: its folder, or for Firefox its line in the list Firefox keeps.
function Test-QacExtensionThere($Place) {
    $f = $script:QS.fix
    $b = $FixBrowsers["$($Place.browser)"]
    if (-not $b) { return $true }
    try {
        if ($b.dir) {
            if ("$($Place.profile)" -cnotmatch $FixProfileName -or "$($Place.id)" -cnotmatch $FixExtensionId) { return $true }
            return [IO.Directory]::Exists([IO.Path]::Combine($f.person.local, $b.dir, "$($Place.profile)", 'Extensions', "$($Place.id)"))
        }
        if ("$($Place.profile)" -match '[\\/:]|^\.*$') { return $true }
        $list = [IO.Path]::Combine([IO.Path]::GetDirectoryName($f.person.local), 'Roaming\Mozilla\Firefox\Profiles', "$($Place.profile)", 'extensions.json')
        $fs = New-Object IO.FileStream($list, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]'ReadWrite, Delete'))
        try { return ($fs.Length -gt 50MB -or (New-Object IO.StreamReader($fs)).ReadToEnd().Contains('"id":"' + $Place.id + '"')) } finally { $fs.Dispose() }
    } catch { return $true }
}
function Test-QacExtensionGone($Item) {
    $mine = @(Get-QacFixPlaces $Item)
    return ($mine.Count -gt 0 -and -not @($mine | Where-Object { Test-QacExtensionThere $_ }).Count)
}

# How many are gone, and what is kept, for the problem's card. $false when none is gone.
function Save-QacFixExtensions {
    $f = $script:QS.fix
    $gone = @($f.every | Where-Object { Test-QacExtensionGone $_ })
    if (-not $gone.Count -and -not $f.keptSaved) { return $false }
    Set-QacFixDone $(if ($gone.Count) { Get-QacFixCount $f.words.done $gone } else { '' }) @($gone | ForEach-Object { Get-QacFixKey $_ })
    return ($gone.Count -gt 0)
}

# The name of an extension, and where it is and why it is in the list.
function New-QacFixAbout($Item, [string]$Note = '') {
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-QacWrapText "$($Item.name)" 15.5 '#101828' 'SemiBold'))
    $t = New-QacWrapText (Get-QacFixAbout $Item) 14 '#667085'
    $t.Margin = '0,3,0,0'
    [void]$sp.Children.Add($t)
    if ($Note) { $t = New-QacWrapText $Note 14 '#667085'; $t.Margin = '0,3,0,0'; [void]$sp.Children.Add($t) }
    return $sp
}
function Get-QacFixAbout($Item) { return ("$($Item.where)" + $(if ($Item.off) { ', turned off' } else { '' }) + $(if ($Item.why) { ': ' + $Item.why } else { '' })) }

function Show-QacFixExtensions {
    $S = $script:QS; $f = $S.fix; $w = $f.words
    # (One that the person has removed since the check is not asked for.)
    if (Save-QacFixExtensions) { $f.items = @(Get-QacFixLeft) }
    if (-not @($f.items | Where-Object { @(Get-QacFixPlaces $_).Count }).Count -and $S.fixDone[$f.id]) { Show-QacFixEnd @(, @('good', "$($S.fixDone[$f.id].text)")); return }
    Show-QacDialog "$($f.fix.title)" "$($f.fix.text)" "$($f.fix.yes)" 'Cancel' { Start-QacFixExtensions } 'fix'
    $p = Open-QacFixItems '0,16,0,-14'
    foreach ($it in $f.items) {
        $about = New-QacFixAbout $it $(if (@(Get-QacFixPlaces $it).Count) { '' } else { "$($w.other)".Replace('{name}', "$(@($it.places)[0].user)") })
        Add-QacFixLine $p $it $about "$($it.name), $($it.where)"
    }
    Update-QacFixChoices
}

# The ones to remove, one after the other: the browser opens on its page, the person presses Remove there, and the
# next one opens as soon as it is gone. States of a line: wait, now, gone, keep, skip (not now).
function Start-QacFixExtensions {
    $S = $script:QS; $f = $S.fix; $w = $f.words
    $f.rows = @($f.rows | Where-Object { $_.mine.Count })
    Save-QacFixKept
    if (-not @($f.rows | Where-Object { $_.act }).Count) { [void](Save-QacFixExtensions); Show-QacFixEnd @(Get-QacFixKeptRow); return }
    Show-QacDialog "$($f.fix.title)" '' "$($w.stop)" '' { $script:QS.fixLook.Stop(); [void](Save-QacFixExtensions) } 'fix'
    $p = Open-QacFixItems '0,6,0,0'
    if (-not $f.keptSaved) { [void]$p.Children.Add((New-QacFixNote "$($w.keptNot)" $true)) }
    $n = 0
    foreach ($r in $f.rows) {
        $card = New-Object Windows.Controls.Border
        $card.CornerRadius = 12; $card.Padding = '16,12,14,13'; $card.Margin = '0,8,0,0'; $card.BorderThickness = 1.5
        $sp = New-Object Windows.Controls.StackPanel
        $g = New-Object Windows.Controls.Grid
        Add-QacColumns $g @('*', 'Auto')
        $about = New-QacFixAbout $r.item
        $about.VerticalAlignment = 'Center'
        [void]$g.Children.Add($about)
        $end = New-Object Windows.Controls.StackPanel
        $end.Orientation = 'Horizontal'; $end.VerticalAlignment = 'Center'; $end.Margin = '14,0,4,0'
        [Windows.Controls.Grid]::SetColumn($end, 1)
        [void]$g.Children.Add($end)
        [void]$sp.Children.Add($g)
        $note = New-QacWrapText '' 15 '#101828'
        $note.Margin = '0,10,0,0'
        [void]$sp.Children.Add($note)
        $btns = New-Object Windows.Controls.WrapPanel
        $btns.Margin = '0,12,0,-8'
        foreach ($x in @('again', { Start-QacFixShow }), @('keep', { Skip-QacFixExtension })) {
            $b = New-QacLookButton "$($w.($x[0]))" $false
            $b.Margin = '0,0,10,8'
            [Windows.Automation.AutomationProperties]::SetName($b, "$($w.($x[0])): $($r.item.name)")
            [Windows.Automation.AutomationProperties]::SetAutomationId($b, ('Fix' + $x[0] + '-' + $n))
            $b.Add_Click($x[1])
            [void]$btns.Children.Add($b)
        }
        [void]$sp.Children.Add($btns)
        $card.Child = $sp
        [void]$p.Children.Add($card)
        $r.card = $card; $r.end = $end; $r.note = $note; $r.btns = $btns
        Set-QacFixRow $r $(if ($r.act) { 'wait' } else { 'keep' })
        $n++
    }
    $f.window = 0; $f.windowOf = ''
    $S.fixLook.Start()
    Step-QacFixExtension
}

function Set-QacFixRow($Row, [string]$State) {
    $w = $script:QS.fix.words
    $Row.state = $State
    $now = ($State -eq 'now')
    $Row.card.Background = Get-Brush $(if ($now) { '#FFFFFF' } else { '#F7F8FA' })
    $Row.card.BorderBrush = Get-Brush $(if ($now) { '#0F766E' } else { '#F7F8FA' })
    foreach ($x in $Row.note, $Row.btns) { $x.Visibility = $(if ($now) { 'Visible' } else { 'Collapsed' }) }
    $Row.end.Children.Clear()
    if ($State -eq 'gone') {
        [void]$Row.end.Children.Add((New-QacDot 'good' 20))
        $t = New-Text "$($w.removed)" 15 '#067647' 'SemiBold'
        $t.Margin = '8,0,0,0'
        [void]$Row.end.Children.Add($t)
    } elseif ($State -eq 'keep' -or $State -eq 'skip') { [void]$Row.end.Children.Add((New-Text $(if ($State -eq 'keep') { "$($w.kept)" } else { "$($w.skipped)" }) 15 '#667085')) }
}

# On to the next one to remove; after the last one, Done.
function Step-QacFixExtension {
    $S = $script:QS; $f = $S.fix
    foreach ($r in $f.rows) {
        if ($r.state -ne 'wait') { continue }
        if (Test-QacExtensionGone $r.item) { Set-QacFixRow $r 'gone'; continue }
        $f.now = $r
        Set-QacFixRow $r 'now'
        $r.card.BringIntoView()
        Start-QacFixShow
        return
    }
    $f.now = $null
    $S.DlgYes.Content = "$($f.words.end)"
    [void]$S.DlgYes.Focus()
    try { [void]$S.win.Activate() } catch {}
}

function Skip-QacFixExtension {
    $S = $script:QS
    if ($S.fixBusy -or -not $S.fix.now) { return }
    Set-QacFixRow $S.fix.now 'skip'
    [void]$S.DlgYes.Focus()
    Step-QacFixExtension
}

# Opens the browser on the extension's page (in the first of its profiles where it still is).
function Start-QacFixShow {
    $S = $script:QS; $f = $S.fix; $r = $f.now
    if ($S.fixBusy -or -not $r) { return }
    $at = @($r.mine | Where-Object { Test-QacExtensionThere $_ })[0]
    if (-not $at) { return }   # (the next look sees that it is gone)
    $f.place = $at
    $r.note.Text = "$($f.words.opening)".Replace('{browser}', $FixBrowsers["$($at.browser)"].short)
    Invoke-QacSay "$($r.item.name). $($r.note.Text)"
    $r.btns.IsEnabled = $false; $S.DlgYes.IsEnabled = $false
    $of = "$($at.browser)|$($at.profile)"
    Start-QacFixWork @{ do = 'show'; local = $f.person.local; sid = $f.person.sid; browser = "$($at.browser)"; profile = "$($at.profile)"; id = "$($at.id)"; window = $(if ($f.windowOf -eq $of) { $f.window } else { 0 }) } 45 { param($Answers) Complete-QacFixShow $Answers }
}

function Complete-QacFixShow($Answers) {
    $S = $script:QS; $f = $S.fix; $r = $f.now
    $r.btns.IsEnabled = $true; $S.DlgYes.IsEnabled = $true
    $b = $FixBrowsers["$($f.place.browser)"]
    $a = @($Answers | Where-Object { $_.t -eq 'shown' })[0]
    $text = $(if ($a -and $a.ok) { $f.words.shown } elseif ($b.page) { $f.words.help } else { $f.words.helpFirefox })
    $r.note.Text = "$text".Replace('{browser}', $b.short)
    Invoke-QacSay $r.note.Text
    if ($a -and $a.window) {
        $f.window = [int64]$a.window; $f.windowOf = "$($f.place.browser)|$($f.place.profile)"
        try { [void][QacApp.Taskbar]::SetForegroundWindow([IntPtr]$f.window) } catch {}
    }
}

# Every second while the box is open: an extension that is gone says so, and the next one opens.
function Update-QacFixExtensions {
    $S = $script:QS; $f = $S.fix
    if ($S.Overlay.Visibility -ne 'Visible' -or $S.dialogMode -ne 'fix' -or -not $f.ContainsKey('window')) { $S.fixLook.Stop(); return }
    if ($S.fixBusy) { return }
    foreach ($r in $f.rows) { if ('keep', 'skip' -contains $r.state -and (Test-QacExtensionGone $r.item)) { Set-QacFixRow $r 'gone' } }
    $r = $f.now
    if (-not $r) { return }
    if (Test-QacExtensionGone $r.item) {
        if ($r.btns.IsKeyboardFocusWithin) { [void]$S.DlgYes.Focus() }
        Set-QacFixRow $r 'gone'
        Invoke-QacSay "$($r.item.name): $($f.words.removed)"
        Step-QacFixExtension
    } elseif (-not (Test-QacExtensionThere $f.place)) { Start-QacFixShow }   # (still in another profile)
}

# -------------------------------------------------------------- protection --

$script:QacTamperNext = 'You turn this one on yourself. The next step takes you there.'
function Show-QacFixProtection {
    $S = $script:QS; $f = $S.fix; $w = $f.words
    # (Windows lets only the person turn on tamper protection.)
    $f.auto = @($f.items | Where-Object { $_.id -ne 'tamper' })
    $f.byHand = (@($f.items).Count -gt $f.auto.Count)
    if (-not $f.auto.Count) { Show-QacDialog "$($f.fix.title)" "$($w.tamper)" "$($w.open)" 'Cancel' { [void](Open-QacSecurityPage) } 'fix'; return }
    $yes = $(if (@($f.auto | Where-Object { $_.id -ne 'signatures' }).Count) { "$($f.fix.yes)" } else { "$($w.update)" })
    Show-QacDialog "$($f.fix.title)" '' $yes 'Cancel' { Start-QacFixProtection } 'fix'
    $p = Open-QacFixItems '0,14,0,0'
    $lines = "$($f.fix.title): $(Join-QacNames @($f.auto | ForEach-Object { $_.name }))"
    foreach ($it in @($f.auto) + @($f.items | Where-Object { $_.id -eq 'tamper' })) {
        $g = New-Object Windows.Controls.Grid
        $g.Margin = '0,0,0,12'
        Add-QacColumns $g @('Auto', '*')
        $d = New-QacDot 'attention' 22
        $d.VerticalAlignment = 'Top'
        [void]$g.Children.Add($d)
        $sp = New-Object Windows.Controls.StackPanel
        $sp.Margin = '12,0,0,0'
        [Windows.Controls.Grid]::SetColumn($sp, 1)
        [void]$sp.Children.Add((New-QacWrapText "$($it.name)" 16 '#101828' 'SemiBold'))
        if ($it.id -eq 'tamper') {
            $t = New-QacWrapText $script:QacTamperNext 14 '#667085'
            $t.Margin = '0,3,0,0'
            [void]$sp.Children.Add($t)
            $lines += ". $($it.name): $($script:QacTamperNext)"
        }
        [void]$g.Children.Add($sp)
        [void]$p.Children.Add($g)
    }
    [Windows.Automation.AutomationProperties]::SetHelpText($S.DlgYes, $lines)
}

function Start-QacFixProtection {
    $S = $script:QS; $f = $S.fix
    $ids = @($f.auto | ForEach-Object { "$($_.id)" })
    Show-QacFixBusy $(if ($ids -contains 'signatures') { "$($f.words.updating)" } else { "$($f.words.busy)" })
    Start-QacFixWork @{ do = 'settings'; ids = $ids } $(if ($ids -contains 'signatures') { 420 } else { 120 }) { param($Answers) Complete-QacFixProtection $Answers }
}

function Get-QacProtectionDone($Items) {
    $w = $script:QS.fix.words
    $names = @($Items | Where-Object { $_.id -ne 'signatures' } | ForEach-Object { "$($_.name)" })
    if ($names.Count) { "$($w.done)".Replace('{names}', (Join-QacNames $names)) }
    if (@($Items | Where-Object { $_.id -eq 'signatures' }).Count) { "$($w.updated)" }
}

function Complete-QacFixProtection($Answers) {
    $S = $script:QS; $f = $S.fix; $w = $f.words
    $on = @($Answers | Where-Object { $_.t -eq 'setting' -and $_.ok } | ForEach-Object { "$($_.id)" })
    $now = @($f.auto | Where-Object { $on -contains $_.id })
    $rows = @(Get-QacProtectionDone $now | ForEach-Object { , @('good', $_) })
    $not = @($f.auto | Where-Object { $on -notcontains $_.id } | ForEach-Object { "$($_.name)" })
    if ($not.Count) { $rows += , @('attention', "$($w.failed)".Replace('{names}', (Join-QacNames $not))) }
    if ($now.Count) {
        # (What was turned on before, from the same report, stays in the words.)
        $keys = @(if ($S.fixDone[$f.id]) { $S.fixDone[$f.id].keys }) + @($now | ForEach-Object { Get-QacFixKey $_ })
        Set-QacFixDone (@(Get-QacProtectionDone @($f.every | Where-Object { $keys -contains (Get-QacFixKey $_) })) -join ' ') $keys
    }
    if ($f.byHand) {
        $rows += , @('attention', "$($w.tamper)")
        Show-QacFixEnd $rows "$($w.open)" 'Close' { [void](Open-QacSecurityPage) }
    } else { Show-QacFixEnd $rows }
}

# Windows Security, on the page with Tamper Protection. Explorer opens it, as the person at the screen.
function Get-QacSecurityStart {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path ([Environment]::GetFolderPath('Windows')) 'explorer.exe'
    $psi.Arguments = '"windowsdefender://threatsettings/"'
    $psi.UseShellExecute = $false
    return $psi
}
function Open-QacSecurityPage {
    try { $p = [Diagnostics.Process]::Start((Get-QacSecurityStart)); if ($p) { $p.Dispose() }; return $true } catch { return $false }
}

# ---------------------------------------------------------------- pictures --

# For pictures of the boxes (-Preview fix-...): made-up websites and extensions, and nothing is done.
function Set-QacFixPreview([string]$Which) {
    $S = $script:QS
    $scan = $S.data.checks[1].scan
    $at = @{ browser = 'Google Chrome'; user = 'Pat'; profile = 'Default' }
    $scan['software']['browserProfiles'] = @(@{ browser = 'Google Chrome'; user = 'Pat'; profile = 'Default'; search = 'Google'; searchHost = 'www.google.com'; notifications = @('news.example', 'prize-winner.example', 'fast-updates.example', 'video-now.example') },
        @{ browser = 'Microsoft Edge'; user = 'Pat'; profile = 'Default'; search = 'Bing'; searchHost = 'www.bing.com'; notifications = @('news.example', 'daily-deals.example') })
    $scan['software']['extensions'] = @((@{ id = ('a' * 32); name = 'Easy Search Helper'; version = '1'; enabled = $true; overrides = @('search'); icon = $null } + $at), (@{ id = ('b' * 32); name = 'New Tab Pictures'; version = '1'; enabled = $false; overrides = @('newtab'); icon = $null } + $at), (@{ id = ('c' * 32); name = 'Coupon Search'; version = '1'; enabled = $true; overrides = @('search'); icon = $null } + $at))
    $scan['security']['antivirus'] = @(@{ name = 'Windows Defender'; enabled = $true; upToDate = $true })
    foreach ($k in @{ antivirusEnabled = $true; realtime = $true; signatureAgeDays = 0; tamperProtected = $false; puaProtection = 0 }.GetEnumerator()) { $scan['security']['defender'][$k.Key] = $k.Value }
    if ($Which -eq 'websites-kept' -or $Which -eq 'kept') {
        # (kept: all of them, so the check is fine, with a way to change it in the full report)
        $script:QacPreviewKept = @(foreach ($h in $(if ($Which -eq 'kept') { 'news.example', 'prize-winner.example', 'fast-updates.example', 'video-now.example', 'daily-deals.example' } else { 'news.example' })) { foreach ($b in 'Google Chrome', 'Microsoft Edge') { @{ kind = 'website'; name = $h; browser = $b; user = 'Pat'; at = '2026-01-01T10:00:00Z' } } })
        function script:Get-QacKept { return $script:QacPreviewKept }
    }
    $S.model = Get-QacModelFor $S.data.checks $S.data.updates
    function script:Get-QacScreenPerson { return @{ sid = ''; user = 'Pat'; local = [IO.Path]::GetTempPath() } }
    function script:Test-QacBrowserOpen([string]$Browser) { return $true }
    function script:Test-QacExtensionThere($Place) { return ("$($Place.id)" -ne ('a' * 32) -or -not $script:QS.fixLookGone) }
    function script:Start-QacFixWork($Ask, [int]$Seconds, [scriptblock]$Then) { }
    if ($Which -eq 'cards') { $S.fixDone['browser-notifications'] = @{ text = '5 websites can no longer show notifications.'; all = $true } }
    Show-Page 'overview'
    Show-QacOverviewPage $S.ReportPanel $S.model
    switch ($Which) {
        { $_ -like 'websites*' } { Show-QacFix 'browser-notifications' }
        'extensions' { Show-QacFix 'browser-addons' }
        'extensions-2' {
            Show-QacFix 'browser-addons'; Start-QacFixExtensions
            $S.fixLookGone = $true; Update-QacFixExtensions
            Complete-QacFixShow @(@{ t = 'shown'; ok = $true; window = 0 })
        }
        'protection' { Show-QacFix 'defender-extras' }
        'busy' { Show-QacFix 'browser-notifications'; Show-QacFixBusy "$($S.fix.words.busy)" }
    }
}
