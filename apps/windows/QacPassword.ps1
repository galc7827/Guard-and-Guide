# QAC Computer Guardian (Windows): the password checker, the same as app/password.js (see
# apps/shared/PASSWORD.md). Get-QacPasswordCheck -Text <string> returns what QacPasswordCheck.check
# returns, and test/password.test.js checks that the two always agree. The word lists are
# ..\shared\password.json (node tools/export-password.js). The page's wording, lessons and examples
# are Get-QacPasswordPage. Nothing typed is kept, logged or written anywhere: the result only
# says what was found. Pure ASCII.

$script:QpwDict = $null
$script:QpwL2 = [Math]::Log10(2)
$script:QpwSize = @{ lower = 26; upper = 26; digit = 10; symbol = 33; other = 100 }
$script:QpwRows = @('1234567890-=', '!@#$%^&*()_+', 'qwertyuiop[]\', 'asdfghjkl;''', 'zxcvbnm,./')
# Guess times are for about a trillion guesses a second (see app/password.js). Levels by guess
# time: under a second, a day, a year, 100 years, then more.
$script:QpwRateLog = 12
$script:QpwLevelAt = @(12, 16.94, 19.5, 21.5)
$script:QpwLabels = @('Very weak', 'Weak', 'Fair', 'Strong', 'Very strong')
$script:QpwColors = @('red', 'orange', 'yellow', 'green', 'teal')
$script:QpwFound = @{ common = 'a very common password'; word = 'a common word or name'; wordlike = 'a word or name'
    year = 'a year'; sequence = 'letters or numbers in order'; keyboard = 'keys next to each other on the keyboard'
    repeat = 'the same thing repeated' }
$script:QpwFoundMany = @{ word = 'common words or names'; wordlike = 'words or names' }
$script:QpwMaxScan = 64      # only the first 64 characters are looked at (the boxes take no more)
$script:QpwMaxWord = 16
$script:QpwExampleTexts = @('password', 'Fluffy2015', 'P@ssw0rd!', 'sunny-garden-42', 'maple-rocket-whisper-canyon', 'Moon!Kettle7-Grape-Socks')

# Rounded so that this file and app/password.js add up exactly the same numbers.
function Get-QpwR6([double]$X) { return [Math]::Floor($X * 1e6 + 0.5) / 1e6 }
function Get-QpwR2([double]$X) { return [Math]::Floor($X * 100 + 0.5) / 100 }

# Loads the word lists once: word -> @{ log; common }, the guesses (log10) to reach it in a list.
function Initialize-QacPassword([string]$Path = '') {
    if ($script:QpwDict) { return }
    if ($Path -eq '') { $Path = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'shared') 'password.json' }
    $lists = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $d = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $i = 0
    foreach ($w in @($lists.common)) {
        $i++
        if ($w -and -not $d.ContainsKey($w)) { $d[$w] = @{ log = (Get-QpwR6 ([Math]::Log10($i))); common = $true } }
    }
    foreach ($list in @(, @($lists.words)) + @(, @($lists.names))) {
        $i = 0
        foreach ($w in $list) {
            $i++
            if (-not $w) { continue }
            $log = Get-QpwR6 ([Math]::Log10(1000 + 20 * $i))
            if (-not $d.ContainsKey($w) -or (-not $d[$w].common -and $log -lt $d[$w].log)) { $d[$w] = @{ log = $log; common = $false } }
        }
    }
    $script:QpwDict = $d
}

function Get-QpwKind([int]$C) {
    if ($C -ge 97 -and $C -le 122) { return 'lower' }
    if ($C -ge 65 -and $C -le 90) { return 'upper' }
    if ($C -ge 48 -and $C -le 57) { return 'digit' }
    if ($C -ge 32 -and $C -le 126) { return 'symbol' }
    return 'other'
}

# Extra guesses for capital letters in a word: none, the first or all (x2), or mixed.
function Get-QpwCaseLog([string]$Piece) {
    $up = 0; $low = 0
    foreach ($ch in $Piece.ToCharArray()) { $t = Get-QpwKind ([int]$ch); if ($t -eq 'upper') { $up++ } elseif ($t -eq 'lower') { $low++ } }
    if ($up -eq 0) { return 0.0 }
    if ($low -eq 0 -or ($up -eq 1 -and (Get-QpwKind ([int]$Piece[0])) -eq 'upper')) { return $script:QpwL2 }
    return $script:QpwL2 * (1 + [Math]::Min($up, 5))
}

function Test-QpwWordLike([string]$W) {
    if ($W -cnotmatch '\A[a-z]+\z') { return $false }
    $v = 0; $run = 0
    foreach ($ch in $W.ToCharArray()) {
        if ('aeiouy'.IndexOf($ch) -ge 0) { $v++; $run = 0 } else { $run++; if ($run -ge 4) { return $false } }
    }
    return ($v -ge 1 -and $v * 4 -ge $W.Length)
}

function Test-QpwLetter([int]$C) { return ($C -ge 97 -and $C -le 122) }
function Test-QpwDigit([int]$C) { return ($C -ge 48 -and $C -le 57) }

# Every guessable piece: @{ i; j (end, not included); log; kind }, in the same order as password.js.
function Get-QpwMatches([string]$Pw, [string]$Lower, [string]$Unleet, [int]$Card) {
    # Inlined arithmetic and look-up tables instead of small functions: this runs as you type.
    $out = [System.Collections.ArrayList]::new()
    $n = [Math]::Min($Pw.Length, $script:QpwMaxScan)
    $L2 = $script:QpwL2
    $m = $Lower.Length
    $L = [int[]]::new($m)
    $isLet = [bool[]]::new($m); $isAln = [bool[]]::new($m); $isUp = [bool[]]::new($m)
    $uLet = [bool[]]::new($m); $uVow = [bool[]]::new($m)
    $UPc = [int[]]::new($m + 1); $LWc = [int[]]::new($m + 1); $SUBc = [int[]]::new($m + 1)
    for ($k = 0; $k -lt $m; $k++) {
        $c = [int]$Lower[$k]; $L[$k] = $c
        $o = [int]$Pw[$k]; $u = [int]$Unleet[$k]
        $isLet[$k] = ($c -ge 97 -and $c -le 122)
        $isAln[$k] = ($isLet[$k] -or ($c -ge 48 -and $c -le 57))
        $isUp[$k] = ($o -ge 65 -and $o -le 90)
        $uLet[$k] = ($u -ge 97 -and $u -le 122)
        $uVow[$k] = ('aeiouy'.IndexOf([char]$u) -ge 0)
        $UPc[$k + 1] = $UPc[$k] + [int]$isUp[$k]
        $LWc[$k + 1] = $LWc[$k] + [int]($o -ge 97 -and $o -le 122)
        $SUBc[$k + 1] = $SUBc[$k] + [int]($u -ne $c)
    }
    $dict = $script:QpwDict
    # Words and common passwords, also with letters swapped for look-alikes (p@ssw0rd).
    for ($i = 0; $i -lt $n; $i++) {
        $top = [Math]::Min($n, $i + $script:QpwMaxWord)
        for ($j = $i + 3; $j -le $top; $j++) {
            $up = $UPc[$j] - $UPc[$i]
            if ($up -eq 0) { $cl = 0.0 } elseif (($LWc[$j] - $LWc[$i]) -eq 0 -or ($up -eq 1 -and $isUp[$i])) { $cl = $L2 } else { $cl = $L2 * (1 + [Math]::Min($up, 5)) }
            $plain = $Lower.Substring($i, $j - $i)
            if ($dict.ContainsKey($plain)) {
                $hit = $dict[$plain]
                $kind = 'word'; if ($hit.common) { $kind = 'common' }
                [void]$out.Add(@{ i = $i; j = $j; log = ([Math]::Floor(($hit.log + $cl) * 1e6 + 0.5) / 1e6); kind = $kind })
            }
            $subs = $SUBc[$j] - $SUBc[$i]
            if ($subs -gt 0) {
                $un = $Unleet.Substring($i, $j - $i)
                if ($dict.ContainsKey($un)) {
                    $h = $dict[$un]
                    $kind = 'word'; if ($h.common) { $kind = 'common' }
                    [void]$out.Add(@{ i = $i; j = $j; log = ([Math]::Floor(($h.log + $cl + $L2 * [Math]::Min($subs, 4)) * 1e6 + 0.5) / 1e6); kind = $kind })
                }
            }
        }
    }
    # Years, 1900 to 2039.
    $yearLog = Get-QpwR6 ([Math]::Log10(140))
    for ($i = 0; $i + 4 -le $n; $i++) {
        $a = $L[$i]; $b = $L[$i + 1]; $c = $L[$i + 2]; $e = $L[$i + 3]
        if ($c -ge 48 -and $c -le 57 -and (($a -eq 49 -and $b -eq 57 -and $e -ge 48 -and $e -le 57) -or ($a -eq 50 -and $b -eq 48 -and $c -le 51 -and $e -ge 48 -and $e -le 57))) {
            [void]$out.Add(@{ i = $i; j = $i + 4; log = $yearLog; kind = 'year' })
        }
    }
    # Letters or numbers in order: abc, 4321.
    for ($i = 0; $i + 3 -le $n; $i++) {
        $c0 = $L[$i]
        $isD = ($c0 -ge 48 -and $c0 -le 57)
        if (-not $isD -and -not $isLet[$i]) { continue }
        $d = $L[$i + 1] - $c0
        if ($d -ne 1 -and $d -ne -1) { continue }
        $end = $i + 1
        while ($end -lt $n) {
            $c = $L[$end]
            if ($isD) { $same = ($c -ge 48 -and $c -le 57) } else { $same = $isLet[$end] }
            if ($same -and ($c - $L[$end - 1]) -eq $d) { $end++ } else { break }
        }
        $base = 26; if ('az019'.IndexOf([char]$c0) -ge 0) { $base = 4 } elseif ($isD) { $base = 10 }
        $dirF = 1; if ($d -lt 0) { $dirF = 2 }
        for ($j = $i + 3; $j -le $end; $j++) { [void]$out.Add(@{ i = $i; j = $j; log = (Get-QpwR6 ([Math]::Log10($base * ($j - $i) * $dirF))); kind = 'sequence' }) }
    }
    # Keys next to each other on the keyboard: qwer, asdf, !@#$.
    for ($i = 0; $i + 4 -le $n; $i++) {
        foreach ($row in $script:QpwRows) {
            $p = $row.IndexOf([char]$L[$i])
            if ($p -lt 0) { continue }
            foreach ($dir in @(1, -1)) {
                $len = 1
                while ($i + $len -lt $n -and $p + $len * $dir -ge 0 -and $p + $len * $dir -lt $row.Length -and $L[$i + $len] -eq [int]$row[$p + $len * $dir]) { $len++ }
                for ($k = 4; $k -le $len; $k++) { [void]$out.Add(@{ i = $i; j = $i + $k; log = (Get-QpwR6 ([Math]::Log10(40 * $k))); kind = 'keyboard' }) }
            }
        }
    }
    # The same character again and again: aaaa, 1111.
    for ($i = 0; $i + 3 -le $n; $i++) {
        if ($i -gt 0 -and $L[$i - 1] -eq $L[$i]) { continue }
        $end = $i + 1
        while ($end -lt $n -and $L[$end] -eq $L[$i]) { $end++ }
        if ($end - $i -lt 3) { continue }
        $size = $script:QpwSize[(Get-QpwKind $L[$i])]
        for ($j = $i + 3; $j -le $end; $j++) { [void]$out.Add(@{ i = $i; j = $j; log = (Get-QpwR6 ([Math]::Log10($size * ($j - $i)))); kind = 'repeat' }) }
    }
    # A piece repeated: abab, 123123, a word typed twice. Counted from where the repeating starts;
    # a piece that is one character over and over is a plain repeat (above).
    $cardLog = [Math]::Log10($Card)
    for ($u = 2; $u -le 8; $u++) {
        for ($i = 0; $i + 2 * $u -le $n; $i++) {
            $unit = $Lower.Substring($i, $u)
            if ($i -ge $u -and $Lower.Substring($i - $u, $u) -ceq $unit) { continue }
            if ($unit.Replace([string]$unit[0], '').Length -eq 0) { continue }
            $reps = 1
            while ($i + ($reps + 1) * $u -le $n -and $Lower.Substring($i + $reps * $u, $u) -ceq $unit) { $reps++ }
            for ($r = 2; $r -le $reps; $r++) { [void]$out.Add(@{ i = $i; j = $i + $r * $u; log = (Get-QpwR6 ($u * $cardLog + [Math]::Log10($r))); kind = 'repeat' }) }
        }
    }
    # Something that reads like a word or a name, even if it is not on the lists: letters, and
    # digits standing in for letters (tr0ub4dor), starting and ending with a letter, with a vowel
    # in every four and never four consonants in a row. A longer piece can only fail where a
    # shorter one did, so each start stops at the first character that rules it out.
    $l26 = [Math]::Log10(26)
    for ($i = 0; $i -lt $n; $i++) {
        if (-not $isLet[$i]) { continue }
        $top = [Math]::Min($n, $i + 10)
        $v = 0; $run = 0
        for ($k = $i; $k -lt $top; $k++) {
            if (-not $isAln[$k] -or -not $uLet[$k]) { break }
            if ($uVow[$k]) { $v++; $run = 0 } else { $run++; if ($run -ge 4) { break } }
            $j = $k + 1; $len = $j - $i
            if ($len -lt 4 -or -not $isLet[$k] -or $v -lt 1 -or $v * 4 -lt $len) { continue }
            $subs = $SUBc[$j] - $SUBc[$i]
            if ($subs * 2 -gt $len) { continue }
            $up = $UPc[$j] - $UPc[$i]
            if ($up -eq 0) { $cl = 0.0 } elseif (($LWc[$j] - $LWc[$i]) -eq 0 -or ($up -eq 1 -and $isUp[$i])) { $cl = $L2 } else { $cl = $L2 * (1 + [Math]::Min($up, 5)) }
            $log = [Math]::Min($len * $l26, 3.2 + $len / 3) + $cl + $L2 * [Math]::Min($subs, 4)
            [void]$out.Add(@{ i = $i; j = $j; log = ([Math]::Floor($log * 1e6 + 0.5) / 1e6); kind = 'wordlike' })
        }
    }
    # The same space or symbol again between words (maple-rocket-whisper): once the first is
    # known, the rest are guessed with it.
    $seenSep = @{}
    $sepLog = Get-QpwR6 $L2
    for ($i = 0; $i -lt $n; $i++) {
        $t = Get-QpwKind ([int]$Pw[$i])
        if ($t -ne 'symbol' -and $t -ne 'other') { continue }
        $key = [int]$Pw[$i]
        if ($seenSep.ContainsKey($key)) { [void]$out.Add(@{ i = $i; j = $i + 1; log = $sepLog; kind = 'separator' }) }
        $seenSep[$key] = $true
    }
    return , $out
}

function Get-QpwCrack([double]$SecLog) {
    if ($SecLog -lt 0) { return 'Instantly' }
    $s = [Math]::Pow(10, $SecLog)
    $about = { param([double]$V, [string]$Unit) $k = [Math]::Max(1.0, [Math]::Floor($V + 0.5)); $p = 's'; if ($k -eq 1) { $p = '' }; 'About ' + $k + ' ' + $Unit + $p }
    if ($s -lt 60) { return (& $about $s 'second') }
    if ($s -lt 3600) { return (& $about ($s / 60) 'minute') }
    if ($s -lt 86400) { return (& $about ($s / 3600) 'hour') }
    if ($s -lt 2629800) { return (& $about ($s / 86400) 'day') }
    if ($s -lt 31557600) { return (& $about ($s / 2629800) 'month') }
    $y = $s / 31557600
    if ($y -lt 100) { return (& $about $y 'year') }
    # Beyond that a number means little: computers get faster every year.
    return 'Over 100 years'
}

function Get-QpwCompare([double]$SecLog) {
    if ($SecLog -lt 0) { return 'Guessing software would find it almost at once.' }
    $s = [Math]::Pow(10, $SecLog)
    if ($s -lt 3600) { return 'Guessing software would find it in under an hour.' }
    if ($s -lt 86400) { return 'Guessing software would find it within a day.' }
    $y = $s / 31557600
    if ($y -lt 1) { return 'Guessing software would find it within a year.' }
    if ($y -lt 100) { return 'Guessing software would need years to find it.' }
    return 'Very hard to guess, even for criminals with powerful computers.'
}

function Get-QacPasswordCheck([string]$Text) {
    Initialize-QacPassword
    if ($null -eq $Text) { $Text = '' }
    $pw = $Text
    if ($pw.Length -gt $script:QpwMaxScan) { $pw = $pw.Substring(0, $script:QpwMaxScan) }
    $n = $pw.Length
    $classes = [ordered]@{ lower = $false; upper = $false; digit = $false; symbol = $false; other = $false }
    if ($n -eq 0) {
        return [ordered]@{ empty = $true; length = 0; classes = $classes; bricks = @(); log10 = 0; level = -1; label = ''; color = ''
            crack = ''; compare = ''; checks = @(); found = @(); tip = 'Type a password to see how strong it is.' }
    }
    $unleetMap = @{ 64 = 'a'; 52 = 'a'; 51 = 'e'; 49 = 'i'; 33 = 'i'; 48 = 'o'; 36 = 's'; 53 = 's'; 55 = 't'; 43 = 't' }
    $lo = [System.Text.StringBuilder]::new($n)
    $ul = [System.Text.StringBuilder]::new($n)
    $kinds = [string[]]::new($n)
    for ($k = 0; $k -lt $n; $k++) {
        $c = [int]$pw[$k]
        $t = Get-QpwKind $c
        $kinds[$k] = $t
        $classes[$t] = $true
        $l = $c; if ($c -ge 65 -and $c -le 90) { $l = $c + 32 }
        [void]$lo.Append([char]$l)
        if ($unleetMap.ContainsKey($l)) { [void]$ul.Append($unleetMap[$l]) } else { [void]$ul.Append([char]$l) }
    }
    $lower = $lo.ToString(); $unleet = $ul.ToString()
    $card = 0
    foreach ($t in @('lower', 'upper', 'digit', 'symbol', 'other')) { if ($classes[$t]) { $card += $script:QpwSize[$t] } }
    $bf = Get-QpwR6 ([Math]::Log10($card))
    $pieces = Get-QpwMatches $pw $lower $unleet $card
    $byEnd = [object[]]::new($n + 1)
    for ($j = 0; $j -le $n; $j++) { $byEnd[$j] = [System.Collections.ArrayList]::new() }
    foreach ($m in $pieces) { [void]$byEnd[$m.j].Add($m) }
    # Fewest guesses to reach each position: brute force one character, or end a piece here.
    $best = [double[]]::new($n + 1)
    $back = [object[]]::new($n + 1)
    for ($j = 1; $j -le $n; $j++) {
        $best[$j] = Get-QpwR6 ($best[$j - 1] + $bf)
        foreach ($m in $byEnd[$j]) {
            $c = Get-QpwR6 ($best[$m.i] + $m.log)
            if ($c -lt $best[$j]) { $best[$j] = $c; $back[$j] = $m }
        }
    }
    $path = [System.Collections.ArrayList]::new()
    $j = $n
    while ($j -gt 0) { $m = $back[$j]; if ($m) { $path.Insert(0, $m); $j = $m.i } else { $j-- } }
    $weak = [bool[]]::new($n)
    # What was found, for people: a common password that is only a small part of it is just a
    # common word, and words that follow each other are named together.
    $log10 = Get-QpwR2 ([Math]::Max(0.0, $best[$n]))
    $level = 0
    while ($level -lt 4 -and $log10 -ge $script:QpwLevelAt[$level]) { $level++ }
    # In a strong password, words are just what it is made of (a passphrase): not flagged.
    $parts = [System.Collections.ArrayList]::new()
    foreach ($m in $path) {
        if ($m.kind -eq 'separator') { continue }
        if ($level -ge 3 -and ($m.kind -eq 'word' -or $m.kind -eq 'wordlike' -or ($m.kind -eq 'common' -and ($m.j - $m.i) * 2 -lt $n))) { continue }
        for ($k = $m.i; $k -lt $m.j; $k++) { $weak[$k] = $true }
        $kind = $m.kind
        if ($kind -eq 'common' -and ($m.j - $m.i) * 2 -lt $n) { $kind = 'word' }
        $last = $null; if ($parts.Count -gt 0) { $last = $parts[$parts.Count - 1] }
        if ($last -and $last.j -eq $m.i -and $last.kind -eq $kind -and $script:QpwFoundMany.ContainsKey($kind)) { $last.j = $m.j; $last.many = $true }
        else { [void]$parts.Add(@{ i = $m.i; j = $m.j; kind = $kind; many = $false }) }
    }
    $found = [System.Collections.ArrayList]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($p in $parts) {
        $text = $script:QpwFound[$p.kind]; if ($p.many) { $text = $script:QpwFoundMany[$p.kind] }
        $shown = $text + ' ("' + $pw.Substring($p.i, $p.j - $p.i) + '")'
        if (-not $seen.Add($shown)) { continue }
        [void]$found.Add([ordered]@{ kind = $p.kind; shown = $shown; hidden = $text })
    }
    $secLog = $log10 - $script:QpwRateLog
    # Plain loops, not pipelines: no command is ever handed anything from the password.
    $kindCount = 0
    foreach ($t in @('lower', 'upper', 'digit', 'symbol', 'other')) { if ($classes[$t]) { $kindCount++ } }
    $hasCommon = $false; $hasPattern = $false
    foreach ($f in $found) {
        if ($f.kind -eq 'common') { $hasCommon = $true }
        if ($f.kind -eq 'year' -or $f.kind -eq 'sequence' -or $f.kind -eq 'keyboard' -or $f.kind -eq 'repeat') { $hasPattern = $true }
    }
    $lenDetail = "$n characters. A good length."
    if ($n -lt 12) { $w = ' characters'; if ($n -eq 1) { $w = ' character' }; $lenDetail = "$n" + $w + '. Add ' + (12 - $n) + ' more.' }
    $checks = @(
        [ordered]@{ id = 'length'; ok = ($n -ge 12); title = '12 characters or more'; detail = $lenDetail }
        [ordered]@{ id = 'common'; ok = (-not $hasCommon); title = 'Not a common password'
            detail = $(if ($hasCommon) { 'It is one of the passwords people use most, so it is guessed first.' } else { 'It is not on the lists of passwords people use most.' }) }
        [ordered]@{ id = 'pattern'; ok = (-not $hasPattern); title = 'No easy patterns'
            detail = $(if ($hasPattern) { 'Patterns like 1234, qwerty, aaa or a year are guessed early.' } else { 'No 1234, qwerty, repeated letters or years.' }) }
        # A long passphrase needs no mix: its length already makes it hard to guess.
        [ordered]@{ id = 'mix'; ok = ($kindCount -ge 3 -or $n -ge 16); title = 'A mix of characters, or extra length'
            detail = $(if ($kindCount -ge 3) { 'A good mix.' } elseif ($n -ge 16) { 'Long enough that a mix is not needed.' } else { 'Capitals, numbers or symbols help a little. Length helps more.' }) }
    )
    if ($hasCommon) { $tip = 'This is one of the most used passwords. Choose something nobody else would.' }
    elseif ($n -lt 8) { $tip = 'Make it longer. Aim for 12 characters or more.' }
    elseif ($hasPattern -and $level -lt 3) { $tip = 'Avoid patterns like 1234, qwerty, aaa or a year. They are guessed first.' }
    elseif ($n -lt 12) { $tip = 'Make it longer: add another word.' }
    elseif ($level -lt 3) { $tip = 'Add another word, or put a number or symbol somewhere unexpected.' }
    elseif ($level -eq 3) { $tip = 'Strong. One more word would make it very strong.' }
    else { $tip = 'Very strong. Use it for one account only, let a password manager remember it, and turn on 2-step verification.' }
    if ($level -ge 2 -and $script:QpwExampleTexts -ccontains $pw) { $tip = 'This is an example from this page, so do not use it. Make up your own the same way.' }
    $bricks = [System.Collections.ArrayList]::new()
    for ($k = 0; $k -lt $n; $k++) { [void]$bricks.Add([ordered]@{ kind = $kinds[$k]; weak = $weak[$k] }) }
    return [ordered]@{
        empty = $false; length = $n; classes = $classes; bricks = $bricks.ToArray()
        log10 = $log10; level = $level; label = $script:QpwLabels[$level]; color = $script:QpwColors[$level]
        crack = (Get-QpwCrack $secLog); compare = (Get-QpwCompare $secLog); checks = $checks; found = $found.ToArray(); tip = $tip
    }
}

# The page's fixed wording, lessons and examples (the same as QacPasswordCheck.page, .lessons and
# .examples in app/password.js; test/password.test.js checks they agree).
function Get-QacPasswordPage {
    return [ordered]@{
        page = [ordered]@{
            title = 'How strong is your password?'
            intro = 'Type a password to see how long criminals with powerful computers could take to guess it, and what would make it stronger.'
            privacy = 'Nothing you type here is saved or sent anywhere, and it is cleared when you leave this page. If you prefer, try a password similar to yours instead of the real one.'
            placeholder = 'Type a password'; show = 'Show'; hide = 'Hide'
            meterTitle = 'Strength'; crackTitle = 'Time to guess'; checksTitle = 'Checklist'
            foundTitle = 'What makes it easier to guess'; lessonsTitle = 'Good password habits'; examplesTitle = 'Examples'
            examplesNote = 'Select one to see how it rates. These are only examples: do not use them.'
        }
        lessons = @(
            [ordered]@{ id = 'long'; title = 'Length matters most'; text = 'Each extra character multiplies the guesses needed. Aim for at least 12. Swapping o for 0 adds very little.' }
            [ordered]@{ id = 'phrase'; title = 'Use a passphrase'; text = 'Four or more unrelated words, such as maple-rocket-whisper-canyon (not that one), are long, easy to remember and hard to guess.' }
            [ordered]@{ id = 'unique'; title = 'A different password for each account'; text = 'Many passwords are stolen, not guessed: leaked by a website or typed into a fake sign-in page, then tried on other sites. A different password for each account keeps the damage to one.' }
            [ordered]@{ id = 'manager'; title = 'Use a password manager'; text = 'The one built into your phone or web browser can create and remember a strong password for every account.' }
            [ordered]@{ id = 'secret'; title = 'Never share it'; text = 'Banks and other companies never ask for your password by email, text or phone. Anyone who does is trying to steal it.' }
            [ordered]@{ id = 'personal'; title = 'Avoid personal details'; text = 'Names, birthdays, pets and favourite teams are easy to find on social media.' }
        )
        mfa = [ordered]@{
            title = 'Turn on 2-step verification wherever you can'
            text = 'Even a very strong password can be stolen, by a fake sign-in page or a website''s data leak. 2-step verification, also called multi-factor authentication (MFA), means signing in also needs your phone, so a stolen password alone is much harder to use.'
            points = @(
                'Turn it on for every account that offers it, starting with your email and your bank.'
                'Look for it in each account''s security settings. It may be called 2-step verification, two-factor authentication or MFA.'
                'A code from an authenticator app is safer than a code by text message, but any 2-step verification is much better than none.'
                'Never read a code out to someone who contacted you.'
            )
            note = 'A 2023 Microsoft study found that it lowered the risk of an account being taken over by more than 99 percent.'
        }
        examples = @(
            [ordered]@{ text = 'password'; note = 'One of the most guessed passwords there is.' }
            [ordered]@{ text = 'Fluffy2015'; note = 'A pet''s name and a year: easy to find out.' }
            [ordered]@{ text = 'P@ssw0rd!'; note = 'Swapping letters for symbols barely helps.' }
            [ordered]@{ text = 'sunny-garden-42'; note = 'Words and a number: better, but short.' }
            [ordered]@{ text = 'maple-rocket-whisper-canyon'; note = 'Four random words: long and easy to remember.' }
            [ordered]@{ text = 'Moon!Kettle7-Grape-Socks'; note = 'Random words with a twist: very strong.' }
        )
    }
}
