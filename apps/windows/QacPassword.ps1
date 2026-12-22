# Guard & Guide (Windows): the password checker, the same as app/password.js (see
# apps/shared/PASSWORD.md). Get-QacPasswordCheck -Text <string> returns what QacPasswordCheck.check
# returns, and test/password.test.js checks that the two always agree. The word lists are
# ..\shared\password.json (node tools/export-password.js). The page's wording, lessons and examples
# are Get-QacPasswordPage. Nothing typed is kept, logged or written anywhere: the result only
# says what was found. Pure ASCII.

$script:QpwDict = $null
$script:QpwL2 = [Math]::Log10(2)
$script:QpwSize = @{ lower = 26; upper = 26; digit = 10; symbol = 33; other = 100 }
# The keyboard's rows, then its columns, also shifted (!QAZ) and without the number (qazwsx).
$script:QpwRows = @('1234567890-=', '!@#$%^&*()_+', 'qwertyuiop[]\', 'asdfghjkl;''', 'zxcvbnm,./'
    '1qaz', '2wsx', '3edc', '4rfv', '5tgb', '6yhn', '7ujm'
    '!qaz', '@wsx', '#edc', '$rfv', '%tgb', '^yhn', '&ujm'
    'qaz', 'wsx', 'edc', 'rfv', 'tgb', 'yhn', 'ujm')
# Guess times are for about a trillion guesses a second (see app/password.js). Levels by guess
# time: under a second, a day, a year, 100 years, then more.
$script:QpwRateLog = 12
$script:QpwLevelAt = @(12, 16.94, 19.5, 21.5)
$script:QpwLabels = @('Very weak', 'Weak', 'Fair', 'Strong', 'Very strong')
$script:QpwColors = @('red', 'orange', 'yellow', 'green', 'teal')
$script:QpwFound = @{ common = 'a very common password'; phrase = 'a well-known phrase'; word = 'a common word or name'; wordlike = 'a word or name'
    year = 'a year'; sequence = 'letters or numbers in order'; keyboard = 'keys next to each other on the keyboard'
    repeat = 'the same thing repeated' }
$script:QpwFoundMany = @{ word = 'common words or names'; wordlike = 'words or names' }
$script:QpwPatterns = @{ year = $true; sequence = $true; keyboard = $true; repeat = $true }
$script:QpwMaxScan = 64      # only the first 64 characters are looked at (the boxes take no more)
$script:QpwMaxWord = 16
$script:QpwExampleTexts = @('password', 'Fluffy2015', 'P@ssw0rd!', 'sunny-garden-42', 'maple-rocket-whisper-canyon-tulip', 'Moon!Kettle7-Grape-Socks')

# Rounded so that this file and app/password.js add up exactly the same numbers.
function Get-QpwR6([double]$X) { return [Math]::Floor($X * 1e6 + 0.5) / 1e6 }
function Get-QpwR2([double]$X) { return [Math]::Floor($X * 100 + 0.5) / 100 }

# Loads the word lists once: word -> @{ log; common }, the guesses (log10) to reach it in a list;
# the well-known phrases; and the plain letter for each accented one, U+00C0 to U+017F (a dot: none).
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
    $script:QpwPhrases = [string[]]@($lists.phrases)
    $script:QpwFold = [string]$lists.fold
    $script:QpwDict = $d
}

function Get-QpwKind([int]$C) {
    if ($C -ge 97 -and $C -le 122) { return 'lower' }
    if ($C -ge 65 -and $C -le 90) { return 'upper' }
    if ($C -ge 48 -and $C -le 57) { return 'digit' }
    if ($C -ge 32 -and $C -le 126) { return 'symbol' }
    return 'other'
}

# Every guessable piece: @{ i; j (end, not included); log; kind }, in the same order as password.js.
function Get-QpwMatches([string]$Pw, [string]$Lower, [string]$Unleet) {
    # Inlined arithmetic and look-up tables instead of small functions: this runs as you type.
    $out = [System.Collections.ArrayList]::new()
    $n = [Math]::Min($Pw.Length, $script:QpwMaxScan)
    $L2 = $script:QpwL2
    $m = $Lower.Length
    $L = [int[]]::new($m)
    $isLet = [bool[]]::new($m); $isAln = [bool[]]::new($m); $isUp = [bool[]]::new($m); $isFor = [bool[]]::new($m)
    $uLet = [bool[]]::new($m); $uVow = [bool[]]::new($m)
    $UPc = [int[]]::new($m + 1); $LWc = [int[]]::new($m + 1); $SUBc = [int[]]::new($m + 1)
    for ($k = 0; $k -lt $m; $k++) {
        $c = [int]$Lower[$k]; $L[$k] = $c
        $o = [int]$Pw[$k]; $u = [int]$Unleet[$k]
        $isLet[$k] = ($c -ge 97 -and $c -le 122)
        $isAln[$k] = ($isLet[$k] -or ($c -ge 48 -and $c -le 57))
        $isUp[$k] = ($o -ge 65 -and $o -le 90)
        # A letter of another alphabet (Greek, Cyrillic, Arabic, Korean...).
        $isFor[$k] = (($c -ge 0x180 -and $c -lt 0x2000) -or ($c -ge 0x3040 -and $c -lt 0xD800))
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
    # Well-known phrases, by their letters alone (To be, or not to be).
    $sb = [System.Text.StringBuilder]::new($n)
    $at = [int[]]::new($n)
    for ($k = 0; $k -lt $n; $k++) { if ($isLet[$k]) { $at[$sb.Length] = $k; [void]$sb.Append($Lower[$k]) } }
    $letters = $sb.ToString()
    foreach ($p in $script:QpwPhrases) {
        $k = $letters.IndexOf($p, [StringComparison]::Ordinal)
        if ($k -ge 0) { [void]$out.Add(@{ i = $at[$k]; j = $at[$k + $p.Length - 1] + 1; log = 5.0; kind = 'phrase' }) }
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
    # Keys next to each other on the keyboard: qwer, asdf, !@#$, 1qaz.
    for ($i = 0; $i + 3 -le $n; $i++) {
        foreach ($row in $script:QpwRows) {
            $p = $row.IndexOf([char]$L[$i])
            if ($p -lt 0) { continue }
            foreach ($dir in @(1, -1)) {
                $len = 1
                while ($i + $len -lt $n -and $p + $len * $dir -ge 0 -and $p + $len * $dir -lt $row.Length -and $L[$i + $len] -eq [int]$row[$p + $len * $dir]) { $len++ }
                for ($k = [Math]::Min(4, $row.Length); $k -le $len; $k++) { [void]$out.Add(@{ i = $i; j = $i + $k; log = (Get-QpwR6 ([Math]::Log10(40 * $k))); kind = 'keyboard' }) }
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
    # A piece repeated: abab, 123123, a password typed twice. The first copy costs what it is made
    # of, the ones after it only how many there are; the last may lack the space or symbol between
    # them (maple-maple). Counted from where the repeating starts; a piece that is itself a repeat
    # (one character over and over, abab) is not counted again.
    for ($u = 2; 2 * $u - 1 -le $n; $u++) {
        for ($i = 0; $i + 2 * $u - 1 -le $n; $i++) {
            $end = $i + $u
            while ($end -lt $n -and $L[$end] -eq $L[$end - $u]) { $end++ }
            $c = $L[$i + $u - 1]
            $cut = ($u -gt 3 -and ($end - $i) % $u -eq $u - 1 -and $c -ge 32 -and $c -le 126 -and -not $isAln[$i + $u - 1])
            if ($end -lt $i + 2 * $u -and -not $cut) { continue }
            $unit = $Lower.Substring($i, $u)
            if (($i -ge $u -and [string]::CompareOrdinal($Lower, $i - $u, $unit, 0, $u) -eq 0) -or ($unit + $unit).IndexOf($unit, 1, [StringComparison]::Ordinal) -lt $u) { continue }
            for ($j = $i + 2 * $u; $j -le $end; $j += $u) { [void]$out.Add(@{ i = $i + $u; j = $j; log = (Get-QpwR6 ([Math]::Log10(($j - $i) / $u))); kind = 'repeat' }) }
            if ($cut) { [void]$out.Add(@{ i = $i + $u; j = $end; log = (Get-QpwR6 ([Math]::Log10(($end - $i + 1) / $u))); kind = 'repeat' }) }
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
    # A word or a name in another alphabet: no list here has it, so it is priced by its length.
    for ($i = 0; $i -lt $n; $i++) {
        $top = [Math]::Min($n, $i + 10)
        for ($j = $i + 1; $j -le $top -and $isFor[$j - 1]; $j++) {
            if ($j - $i -ge 3) { [void]$out.Add(@{ i = $i; j = $j; log = (Get-QpwR6 (3.2 + ($j - $i) / 3)); kind = 'wordlike' }) }
        }
    }
    # A short word that is not on the lists (a, to, the), on its own between spaces, hyphens,
    # underscores or dots: there are few.
    for ($i = 0; $i -lt $n; $i++) {
        $j = $i; $v = 0
        while ($j -lt $n -and $j - $i -lt 4 -and $isLet[$j]) { if ($uVow[$j]) { $v++ }; $j++ }
        if ($v -eq 0 -or $j - $i -gt 3 -or ($i -eq 0 -and $j -eq $n)) { continue }
        $sep = $L[$j]; if ($i -gt 0) { $sep = $L[$i - 1] }
        if (' -_.'.IndexOf([char]$sep) -lt 0 -or ($j -lt $n -and $L[$j] -ne $sep) -or $Lower.IndexOf([char]$sep) -eq $Lower.LastIndexOf([char]$sep)) { continue }
        if ($dict.ContainsKey($Lower.Substring($i, $j - $i))) { continue }
        $up = $UPc[$j] - $UPc[$i]
        if ($up -eq 0) { $cl = 0.0 } elseif (($LWc[$j] - $LWc[$i]) -eq 0 -or ($up -eq 1 -and $isUp[$i])) { $cl = $L2 } else { $cl = $L2 * (1 + [Math]::Min($up, 5)) }
        $kind = 'word'; if ($j - $i -lt 3) { $kind = 'short' }
        [void]$out.Add(@{ i = $i; j = $j; log = (Get-QpwR6 ($j - $i + $cl)); kind = $kind })
    }
    # The same space or symbol again between words (maple-rocket-whisper): once the first is
    # known, the rest are guessed with it.
    $seenSep = @{}
    $sepLog = Get-QpwR6 $L2
    for ($i = 0; $i -lt $n; $i++) {
        if ($isAln[$i] -or $isFor[$i]) { continue }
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
        # The small, plain letter: A and a with an accent are both a.
        $l = $c
        if ($c -ge 65 -and $c -le 90) { $l = $c + 32 }
        elseif ($c -ge 0xC0 -and $c -le 0x17F -and $script:QpwFold[$c - 0xC0] -cne [char]'.') { $l = [int]$script:QpwFold[$c - 0xC0] }
        [void]$lo.Append([char]$l)
        if ($unleetMap.ContainsKey($l)) { [void]$ul.Append($unleetMap[$l]) } else { [void]$ul.Append([char]$l) }
    }
    $lower = $lo.ToString(); $unleet = $ul.ToString()
    $card = 0
    foreach ($t in @('lower', 'upper', 'digit', 'symbol', 'other')) { if ($classes[$t]) { $card += $script:QpwSize[$t] } }
    $bf = Get-QpwR6 ([Math]::Log10($card))
    $pieces = Get-QpwMatches $pw $lower $unleet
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
    # The common passwords and phrases that, with all their copies, are at least half of it.
    $known = [System.Collections.ArrayList]::new()
    foreach ($m in $pieces) {
        if ($m.kind -ne 'common' -and $m.kind -ne 'phrase') { continue }
        $copies = $lower.Split([string[]]@($lower.Substring($m.i, $m.j - $m.i)), [StringSplitOptions]::None).Length - 1
        if ($copies * ($m.j - $m.i) * 2 -ge $n) { [void]$known.Add($m) }
    }
    # What was found, for people: a common password that is only a small part of it is just a
    # common word, and words that follow each other are named together.
    $log10 = Get-QpwR2 ([Math]::Max(0.0, $best[$n]))
    $level = 0
    while ($level -lt 4 -and $log10 -ge $script:QpwLevelAt[$level]) { $level++ }
    # In a strong password, words are just what it is made of (a passphrase): not flagged.
    $parts = [System.Collections.ArrayList]::new(); $words = 0
    foreach ($m in $path) {
        if ($m.kind -eq 'separator' -or $m.kind -eq 'short') { continue }
        $kind = $m.kind
        if ($kind -eq 'common' -and -not $known.Contains($m) -and [regex]::IsMatch($lower.Substring($m.i, $m.j - $m.i), '\A[a-z]+\z')) { $kind = 'word' }
        if ($level -ge 3 -and ($kind -eq 'word' -or $kind -eq 'wordlike')) { continue }
        for ($k = $m.i; $k -lt $m.j; $k++) { $weak[$k] = $true }
        if ($kind -eq 'word') { $words++ }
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
    # Judged from every piece, not only the cheapest ones: 123456 is a common password and a pattern.
    $hasKnown = ($known.Count -gt 0); $isListed = $false; $isPhrase = $true
    foreach ($m in $known) { if ($m.kind -eq 'common') { $isPhrase = $false; if ($m.j - $m.i -eq $n) { $isListed = $true } } }
    $built = 'It is built on one of the passwords people use most.'; $advice = ' Choose something nobody else would.'
    if ($isPhrase) { $built = 'It is built on a phrase many people know.'; $advice = ' Choose words that do not belong together.' }
    $hasPattern = $false
    foreach ($f in $found) { if ($script:QpwPatterns.ContainsKey($f.kind)) { $hasPattern = $true } }
    # A pattern inside a common password counts too (hello123), but not a chance one in a word (banana).
    $commons = [System.Collections.ArrayList]::new()
    foreach ($m in $known) { if ($m.kind -eq 'common') { [void]$commons.Add($m) } }
    foreach ($m in $path) { if ($m.kind -eq 'common') { [void]$commons.Add($m) } }
    foreach ($c in $commons) {
        if ($hasPattern) { break }
        foreach ($m in $pieces) {
            if (-not $script:QpwPatterns.ContainsKey($m.kind) -or $m.i -lt $c.i -or $m.j -gt $c.j) { continue }
            if (($m.j - $m.i) * 2 -ge $c.j - $c.i -or -not [regex]::IsMatch($lower.Substring($m.i, $m.j - $m.i), '\A[a-z]+\z')) { $hasPattern = $true; break }
        }
    }
    $commonDetail = 'It is not on the lists of passwords people use most.'
    if ($isListed) { $commonDetail = 'It is one of the passwords people use most, so it is guessed first.' } elseif ($hasKnown) { $commonDetail = $built }
    $lenDetail = "$n characters. A good length."
    if ($n -lt 12) { $w = ' characters'; if ($n -eq 1) { $w = ' character' }; $lenDetail = "$n" + $w + '. Add ' + (12 - $n) + ' more.' }
    $checks = @(
        [ordered]@{ id = 'length'; ok = ($n -ge 12); title = '12 characters or more'; detail = $lenDetail }
        [ordered]@{ id = 'common'; ok = (-not $hasKnown); title = 'Not a common password'; detail = $commonDetail }
        [ordered]@{ id = 'pattern'; ok = (-not $hasPattern); title = 'No easy patterns'
            detail = $(if ($hasPattern) { 'Patterns like 1234, qwerty, aaa or a year are guessed early.' } else { 'No 1234, qwerty, repeated letters or years.' }) }
        # A long passphrase needs no mix: its length already makes it hard to guess.
        [ordered]@{ id = 'mix'; ok = ($kindCount -ge 3 -or $n -ge 16); title = 'A mix of characters, or extra length'
            detail = $(if ($kindCount -ge 3) { 'A good mix.' } elseif ($n -ge 16) { 'Long enough that a mix is not needed.' } else { 'Capitals, numbers or symbols help a little. Length helps more.' }) }
    )
    if ($isListed) { $tip = 'This is one of the most used passwords. Choose something nobody else would.' }
    elseif ($hasKnown -and $level -lt 3) { $tip = $built + $advice }
    elseif ($n -lt 8) { $tip = 'Make it longer. Aim for 12 characters or more.' }
    elseif ($hasPattern -and $level -lt 3) { $tip = 'Avoid patterns like 1234, qwerty, aaa or a year. They are guessed first.' }
    elseif ($n -lt 12) { $tip = 'Make it longer: add another word.' }
    elseif ($level -lt 3 -and $words -gt 1) { $tip = 'These are very common words. Add one or two less common ones.' }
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
            privacy = 'This app does not save or send what you type, and it is cleared when you leave this page. On a work or school computer, try a password like yours, not the real one.'
            placeholder = 'Type a password'; show = 'Show'; hide = 'Hide'
            meterTitle = 'Strength'; crackTitle = 'Time to guess'; checksTitle = 'Checklist'
            foundTitle = 'What makes it easier to guess'; lessonsTitle = 'Good password habits'; examplesTitle = 'Examples'
            examplesNote = 'Select one to see how it rates. These are only examples: do not use them.'
        }
        lessons = @(
            [ordered]@{ id = 'long'; title = 'Length matters most'; text = 'Each extra character multiplies the guesses needed. Aim for at least 12. Swapping o for 0 adds very little.' }
            [ordered]@{ id = 'phrase'; title = 'Use a passphrase'; text = 'Five or more unrelated words, such as maple-rocket-whisper-canyon-tulip (not that one), are long, easy to remember and hard to guess. Do not use a saying, a quote or a song.' }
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
            [ordered]@{ text = 'maple-rocket-whisper-canyon-tulip'; note = 'Five random words: long and easy to remember.' }
            [ordered]@{ text = 'Moon!Kettle7-Grape-Socks'; note = 'Random words with a twist: very strong.' }
        )
    }
}
