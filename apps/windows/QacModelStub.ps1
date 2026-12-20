# QAC Computer Guardian (Windows): a small stand-in for Get-QacReportModel (QacEngine.ps1, written by
# the model session) that builds a report model of the same shape from the saved scans. The app
# uses the real one when QacEngine.ps1 exists, and this one until then. Also a sample for pictures
# and tests (Pat Smith's laptop). Pure ASCII. Dot-sourced by QacApp.ps1.

function Get-QacVal($Obj, [string]$Path) {
    $cur = $Obj
    foreach ($k in $Path.Split('.')) {
        if ($null -eq $cur) { return $null }
        if ($cur -is [System.Collections.IDictionary]) { if ($cur.Contains($k)) { $cur = $cur[$k] } else { return $null } }
        else { return $null }
    }
    return $cur
}

function Get-QacGradeFor([int]$Score) {
    if ($Score -ge 90) { return 'A' }
    if ($Score -ge 80) { return 'B' }
    if ($Score -ge 70) { return 'C' }
    if ($Score -ge 60) { return 'D' }
    return 'F'
}

function New-QacItem([string]$Status, [string]$Title, [string]$Detail, [string]$Action = '', [string]$Explain = '') {
    if ($Status -ne 'warn' -and $Status -ne 'fail') { $Action = '' }
    $id = ($Title.ToLower() -replace '[^a-z0-9]+', '-').Trim('-')
    return @{ id = $id; status = $Status; title = $Title; detail = $Detail; explain = $Explain; action = $Action }
}

# One scan, as a report model without the history and changes.
function Get-QacModelOne($Scan, [string]$At) {
    $thisPc = @(); $security = @(); $updates = @()
    $osName = "$(Get-QacVal $Scan 'os.name') $(Get-QacVal $Scan 'os.displayVersion')".Trim()
    if ($osName) { $thisPc += (New-QacItem 'info' 'Windows' $osName) }
    if ((Get-QacVal $Scan 'os.activated') -eq $false) { $thisPc += (New-QacItem 'warn' 'Windows is not activated' 'Windows says it has not been activated.' 'Ask the person who set up this computer to activate Windows.') }
    $free = Get-QacVal $Scan 'storage.system.freeGB'
    $size = Get-QacVal $Scan 'storage.system.sizeGB'
    if ($null -ne $free -and $null -ne $size) {
        if ($free -lt 15 -or $free -lt ($size * 0.1)) { $thisPc += (New-QacItem 'warn' 'Your drive is nearly full' ('Only ' + $free + ' GB are free of ' + $size + ' GB.') 'Remove files and programs you no longer need.') }
        else { $thisPc += (New-QacItem 'pass' 'Plenty of free space' ($free.ToString() + ' GB are free of ' + $size + ' GB.')) }
    }
    $avs = @(Get-QacVal $Scan 'security.antivirus')
    $avOn = @($avs | Where-Object { $_ -is [System.Collections.IDictionary] -and $_['enabled'] })
    if ($avs.Count -gt 0 -and $avOn.Count -gt 0) { $security += (New-QacItem 'pass' 'Antivirus is on' ([string]$avOn[0]['name'])) }
    elseif ($avs.Count -gt 0) { $security += (New-QacItem 'fail' 'Antivirus is turned off' 'Nothing is protecting this computer from viruses right now.' 'Open Windows Security and turn on virus protection.') }
    $fw = Get-QacVal $Scan 'security.firewall.enabled'
    if ($fw -eq $true) { $security += (New-QacItem 'pass' 'Firewall is on' 'Windows is blocking unwanted connections.') }
    elseif ($fw -eq $false) { $security += (New-QacItem 'fail' 'Firewall is turned off' 'Unwanted connections are not being blocked.' 'Open Windows Security and turn the firewall on.') }
    $enc = Get-QacVal $Scan 'security.encryption.enabled'
    $optional = @()
    if ($enc -eq $true) { $security += (New-QacItem 'pass' 'Drive encryption is on' 'Your files are scrambled if the computer is lost or stolen.') }
    elseif ($enc -eq $false) {
        # Optional, as in the real engine: shown as an extra step, never scored.
        $security += (New-QacItem 'info' 'Drive encryption is off' 'Anyone who gets this computer could read your files.')
        $optional += @{ id = 'encryption'; title = 'Disk encryption (BitLocker)'; detail = 'Off'; explain = 'Scrambles the files so nobody can read them if the computer is lost or stolen.'; action = 'Turn on drive encryption (BitLocker or Device Encryption in Settings, under Privacy and security) so your files stay private if the computer is lost or stolen. Keep the recovery key somewhere safe.' }
    }
    if ((Get-QacVal $Scan 'updates.scanned') -eq $true) {
        $n = @(Get-QacVal $Scan 'updates.pending').Count
        if ($n -gt 0) { $updates += (New-QacItem 'warn' 'Windows updates are waiting' ($(if ($n -eq 1) { '1 update is' } else { "$n updates are" }) + ' waiting. Updates fix security problems and bugs.') 'Press Update now.') }
        else { $updates += (New-QacItem 'pass' 'Windows is up to date' 'No updates are waiting.') }
    } else { $updates += (New-QacItem 'info' 'Windows updates were not checked' 'The check could not reach Windows Update.') }
    # The real model's id for it (Home reads it).
    foreach ($u in $updates) { $u.id = 'updates-pending' }
    $sections = @(
        @{ key = 'computer'; title = 'This computer'; items = @($thisPc) }
        @{ key = 'security'; title = 'Security'; items = @($security) }
        @{ key = 'updates'; title = 'Updates'; items = @($updates) }
    ) | Where-Object { @($_.items).Count -gt 0 }
    $att = @()
    foreach ($want in @('fail', 'warn')) {
        foreach ($s in $sections) { foreach ($i in $s.items) { if ($i.status -eq $want) { $att += @{ id = $i.id; status = $i.status; title = $i.title; detail = $i.detail; explain = $i.explain; action = $i.action } } } }
    }
    $score = 100
    foreach ($a in $att) { if ($a.status -eq 'fail') { $score -= 15 } else { $score -= 7 } }
    if ($score -lt 0) { $score = 0 }
    # As the real engine: the condition follows the grade; the headline the grade and what is left.
    $grade = Get-QacGradeFor $score
    $cond = 'good'; $head = 'Your computer is in good shape'
    if ($grade -eq 'A') { $head = 'Your computer is in great shape' }
    if ($grade -eq 'A' -and $att.Count) { $head = 'Your computer is in great shape: a few things can make it even better' }
    elseif ($grade -eq 'B' -and $att.Count) { $head = 'Your computer is in good shape: a few things can make it better' }
    elseif ($grade -eq 'C') { $cond = 'fair'; $head = 'Your computer is in fair shape: a few things need attention' }
    elseif ($grade -eq 'D' -or $grade -eq 'F') { $cond = 'poor'; $head = 'Your computer has some important problems' }
    $counts = @{ pass = 0; warn = 0; fail = 0; info = 0; unknown = 0 }
    foreach ($s in $sections) { foreach ($i in $s.items) { $counts[$i.status] = [int]$counts[$i.status] + 1 } }
    $model = "$(Get-QacVal $Scan 'device.manufacturer') $(Get-QacVal $Scan 'device.model')".Trim()
    $name = "$(Get-QacVal $Scan 'device.computerName')"
    return @{
        version = 1; platform = 'windows'; counts = $counts
        programs = @{ total = 0; flagged = @(); leftAlone = @() }  # the real engine fills this in
        score = $score; grade = $grade; headline = $head; condition = $cond
        heldDownBy = @($att | Select-Object -First 2 | ForEach-Object { $_.title })
        lastChecked = $At; computer = @{ name = $name; model = $model; os = $osName }
        attention = @($att); optional = @($optional); sections = @($sections); changes = $null; history = @()
    }
}

# Same inputs as the real one: Checks = @( @{ at = ISO; scan = <scan> } ) oldest first, the last one
# is the check the report is about; Updates = the update runs. Returns the report model.
function Get-QacReportModelStub($Checks, $Updates, $Opts = $null) {
    $list = @($Checks)
    if ($list.Count -eq 0) { return $null }
    $cur = $list[$list.Count - 1]
    $m = Get-QacModelOne $cur.scan $cur.at
    if ($list.Count -gt 1) {
        $prev = $list[$list.Count - 2]
        $pm = Get-QacModelOne $prev.scan $prev.at
        $before = @($pm.attention | ForEach-Object { $_.title }); $now = @($m.attention | ForEach-Object { $_.title })
        $m.changes = @{ from = $prev.at; afterUpdate = $false; scoreBefore = $pm.score; scoreAfter = $m.score; gradeBefore = $pm.grade; gradeAfter = $m.grade; stillOpen = @($now | Where-Object { $before -contains $_ }).Count
            fixed = @($before | Where-Object { $now -notcontains $_ }); newProblems = @($now | Where-Object { $before -notcontains $_ }); updated = @() }
    }
    $hist = @()
    foreach ($c in $list) { $o = Get-QacModelOne $c.scan $c.at; $hist += @{ kind = 'check'; at = $c.at; score = $o.score; grade = $o.grade; summary = $o.headline } }
    foreach ($r in @($Updates)) {
        if ($r -is [System.Collections.IDictionary] -and $r['dryRun'] -ne $true) {
            $at = "$($r['finishedAt'])"; if (-not $at) { $at = "$($r['startedAt'])" }
            if ($at) { $hist += @{ kind = 'update'; at = $at; summary = 'Updates were run' } }
        }
    }
    $m.history = @($hist | Sort-Object { $_.at } -Descending)
    return $m
}

# Two made-up scans of "Pat's laptop" (the second after updates), for pictures and tests.
function Get-QacSampleChecks {
    $base = {
        param($fw, $pending, $free)
        @{ schema = 'checkup/1'; platform = 'windows'
           device = @{ computerName = "Pat's laptop"; manufacturer = 'Dell Inc.'; model = 'Inspiron 15'; chassis = 'laptop' }
           os = @{ name = 'Windows 10 Home'; displayVersion = '22H2'; activated = $true }
           storage = @{ system = @{ freeGB = $free; sizeGB = 476 } }
           security = @{ antivirus = @(@{ name = 'Microsoft Defender Antivirus'; enabled = $true }); firewall = @{ enabled = $fw }; encryption = @{ enabled = $false } }
           updates = @{ scanned = $true; pending = @(1..$pending | ForEach-Object { @{ title = "Update $_" } }) } }
    }
    $one = & $base $false 3 11
    $two = & $base $true 0 14
    return @(
        @{ at = (Get-Date).AddDays(-31).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); scan = $one }
        @{ at = (Get-Date).AddDays(-3).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); scan = $two }
    )
}
