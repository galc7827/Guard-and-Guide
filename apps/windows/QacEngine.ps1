# QAC apps: the report model in PowerShell 5.1. A port of reportModel() in apps/core/app/engine.js; test/qac-model.test.js proves it gives the identical structure.
# Use:  . QacEngine.ps1 ; $m = Get-QacReportModelFromDataDir $dataDir   (or Get-QacReportModel -Checks ... -Updates ...)
# Pure ASCII. Reads the rules from ..\shared\kb.json (Initialize-QacEngine loads them once).

# ================================================================ core
# ---------------------------------------------------------------- core helpers
# Conventions for the whole port (see apps/shared/MODEL.md for the model it builds):
#  * JSON in -> Q-FromJson: objects become [ordered] dictionaries (a missing key reads as $null,
#    keys compared without case), arrays become [object[]], every number a [double], null stays $null.
#    ALWAYS read with the indexer: $o['key'] (never $o.key: a key named "count" or "keys" would clash).
#  * JS objects built by the port: [ordered]@{ ... } with the JS property names, in the JS order.
#  * Arrays: always [object[]]. A function that returns an array returns it as ,$result (comma first)
#    so the pipeline does not unroll it; callers assign it directly ($x = f ...) and NEVER wrap the call
#    in @( ) (that would nest it). Use Q-Arr $x when a value may be $null, a single item or an array.
#  * Dates are [DateTime] in local time or $null (Q-Date is JS toDate). Times compared with Q-Ms.
#  * Truthiness: JS "if (x)" is Q-True $x ($null, '', 0, NaN, $false are false; arrays and objects true).
#  * Rounding: Q-Round (JS Math.round: halves go up), never [Math]::Round.
#  * Pure ASCII source.

$script:Inv = [System.Globalization.CultureInfo]::InvariantCulture
$script:KB = $null
$script:Epoch = New-Object DateTime 1970, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc)

function Q-FromJson([string]$Text) {
  Add-Type -AssemblyName System.Web.Extensions
  $ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
  $ser.MaxJsonLength = [int]::MaxValue
  $ser.RecursionLimit = 200
  return Q-Convert ($ser.DeserializeObject($Text))
}
function Q-Convert($v) {
  if ($null -eq $v) { return $null }
  if ($v -is [string] -or $v -is [double] -or $v -is [bool]) { return $v }
  if ($v -is [System.Collections.IDictionary]) {
    $o = [ordered]@{}
    foreach ($e in $v.GetEnumerator()) {
      $k = $e.Key; $x = $e.Value
      # Plain values are kept as they are, without a call each.
      if ($null -eq $x -or $x -is [string] -or $x -is [double] -or $x -is [bool]) { $o[[string]$k] = $x } else { $o[[string]$k] = Q-Convert $x }
    }
    return $o
  }
  if ($v -is [System.Array] -or $v -is [System.Collections.IList]) {
    $list = New-Object System.Collections.ArrayList
    foreach ($x in $v) {
      if ($null -eq $x -or $x -is [string] -or $x -is [double] -or $x -is [bool]) { [void]$list.Add($x) } else { [void]$list.Add((Q-Convert $x)) }
    }
    return ,($list.ToArray())
  }
  if ($v -is [string] -or $v -is [bool]) { return $v }
  if ($v -is [int] -or $v -is [long] -or $v -is [decimal] -or $v -is [double] -or $v -is [single] -or $v -is [int16] -or $v -is [byte]) { return [double]$v }
  return $v
}
function Q-LoadKb([string]$Path) {
  $script:KB = Q-FromJson ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8))
}

# ---- JS-like basics
function Q-Arr($x) { if ($null -eq $x) { return ,@() } if ($x -is [object[]]) { return ,$x } return ,@($x) }
function Q-Obj($x) { if ($x -is [System.Collections.IDictionary]) { return $x } return [ordered]@{} }
# JS toLowerCase: as .NET's, but the dotted capital I (U+0130) becomes "i" and a combining dot, as in JS.
$script:QacDotI = [string][char]0x130
$script:QacDotILc = 'i' + [string][char]0x307
function Q-Lc($s) {
  if ($null -eq $s) { return '' }
  $t = [string]$s
  if ($t.IndexOf([char]0x130) -ge 0) { $t = $t.Replace($script:QacDotI, $script:QacDotILc) }
  return $t.ToLowerInvariant()
}
function Q-Str($v) {
  if ($null -eq $v) { return '' }
  if ($v -is [bool]) { if ($v) { return 'true' } return 'false' }
  if ($v -is [double]) { return Q-NumStr $v }
  return [string]$v
}
function Q-NumStr([double]$d) {
  if ([double]::IsNaN($d)) { return 'NaN' }
  if ($d -eq [math]::Floor($d) -and [math]::Abs($d) -lt 1e15) { return ([int64]$d).ToString($script:Inv) }
  return $d.ToString('R', $script:Inv)
}
# JS num(): a number, or $null for null, '', booleans and anything that is not a finite number.
function Q-Num($x) {
  if ($null -eq $x -or $x -is [bool]) { return $null }
  if ($x -is [double]) { if ([double]::IsNaN($x) -or [double]::IsInfinity($x)) { return $null } return $x }
  if ($x -is [string]) {
    if ($x -eq '') { return $null }
    $m = [regex]::Match($x, '^\s*[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?')   # JS parseFloat
    if (-not $m.Success) { return $null }
    return [double]::Parse($m.Value.Trim(), $script:Inv)
  }
  return $null
}
function Q-True($x) {
  if ($null -eq $x) { return $false }
  if ($x -is [bool]) { return $x }
  if ($x -is [string]) { return $x.Length -gt 0 }
  if ($x -is [double]) { return -not ($x -eq 0 -or [double]::IsNaN($x)) }
  return $true
}
function Q-Round([double]$x) { return [math]::Floor($x + 0.5) }
function Q-Has($o, [string]$k) { return ($o -is [System.Collections.IDictionary]) -and $o.Contains($k) }
# JS Array.prototype.indexOf for strings.
function Q-IndexOf($list, $item) { $i = 0; foreach ($x in (Q-Arr $list)) { if ($x -ceq $item) { return $i }; $i++ } return -1 }
function Q-Slice($list, [int]$from, [int]$to) {
  $a = Q-Arr $list; $n = $a.Count
  if ($from -lt 0) { $from = [math]::Max(0, $n + $from) }
  if ($to -lt 0) { $to = [math]::Max(0, $n + $to) }
  $to = [math]::Min($to, $n)
  $out = New-Object System.Collections.ArrayList
  for ($i = $from; $i -lt $to; $i++) { [void]$out.Add($a[$i]) }
  return ,($out.ToArray())
}
# Stable sort: $Less is a scriptblock ($a,$b) returning a number (<0, 0, >0), like a JS comparator.
function Q-Sort($list, [scriptblock]$Cmp) {
  $a = Q-Arr $list
  $n = $a.Count
  $idx = New-Object 'int[]' $n
  for ($i = 0; $i -lt $n; $i++) { $idx[$i] = $i }
  # insertion sort on indexes: stable, fine for the short lists here
  for ($i = 1; $i -lt $n; $i++) {
    $j = $i
    while ($j -gt 0) {
      $c = & $Cmp $a[$idx[$j - 1]] $a[$idx[$j]]
      if ($c -gt 0) { $t = $idx[$j - 1]; $idx[$j - 1] = $idx[$j]; $idx[$j] = $t; $j-- } else { break }
    }
  }
  $out = New-Object System.Collections.ArrayList
  foreach ($i in $idx) { [void]$out.Add($a[$i]) }
  return ,($out.ToArray())
}
# JS String.prototype.replace / test with a JS-style pattern string; flags: 'i' ignore case.
# Ignoring case the same way on every Windows, as JS does: by default .NET uses the PC's language,
# and on a Turkish Windows "I" is then not the capital of "i" (so "LogMeIn" would not match "logmein").
function Q-Rx([string]$Pattern, [string]$Flags = '') {
  $opt = [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
  if ($Flags -match 'i') { $opt = $opt -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase }
  return New-Object System.Text.RegularExpressions.Regex $Pattern, $opt
}
# Runs a scriptblock with the invariant culture (for what has no culture option of its own: an
# ECMAScript-mode Regex, PowerShell's -match and -like), then puts the PC's own culture back.
function Q-Invariant([scriptblock]$Do) {
  $th = [System.Threading.Thread]::CurrentThread
  $was = $th.CurrentCulture
  try { $th.CurrentCulture = $script:Inv; return (& $Do) } finally { $th.CurrentCulture = $was }
}
$script:RxCache = @{}
function Q-Test([string]$Pattern, $Text, [string]$Flags = 'i') {
  $key = $Flags + '|' + $Pattern
  $rx = $script:RxCache[$key]
  if ($null -eq $rx) { $rx = Q-Rx $Pattern $Flags; $script:RxCache[$key] = $rx }
  return $rx.IsMatch([string](Q-Str $Text))
}

# ---- dates (JS toDate and friends; local time)
$script:MONTHS = @('January','February','March','April','May','June','July','August','September','October','November','December')
$script:MON = @('Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec')
function Q-Date($s) {
  if ($null -eq $s -or $s -eq '' -or ($s -is [bool])) { return $null }
  if ($s -is [DateTime]) { return $s }
  if ($s -is [double]) {
    if ([double]::IsNaN($s)) { return $null }
    return $script:Epoch.AddMilliseconds($s).ToLocalTime()
  }
  $t = [string]$s
  $m = [regex]::Match($t, '^(\d{4})-(\d{2})-(\d{2})$')
  if ($m.Success) {
    try { return New-Object DateTime ([int]$m.Groups[1].Value), ([int]$m.Groups[2].Value), ([int]$m.Groups[3].Value), 0, 0, 0, ([DateTimeKind]::Local) } catch { return $null }
  }
  $dto = [DateTimeOffset]::MinValue
  if ([DateTimeOffset]::TryParse($t, $script:Inv, [System.Globalization.DateTimeStyles]::AssumeLocal, [ref]$dto)) { return $dto.LocalDateTime }
  return $null
}
function Q-Ms([DateTime]$d) { return ($d.ToUniversalTime() - $script:Epoch).TotalMilliseconds }
function Q-LocalDay($s) {
  $d = Q-Date $s
  if ($null -eq $d) { return '' }
  return $d.ToString('yyyy-MM-dd', $script:Inv)
}
# endOf('2026-10') -> the last second of that month (UTC); endOf('2026-10-12') -> that day 23:59:59 UTC.
function Q-EndOf($spec) {
  if (-not (Q-True $spec)) { return $null }
  $m = [regex]::Match([string]$spec, '^(\d{4})-(\d{2})$')
  if ($m.Success) {
    $y = [int]$m.Groups[1].Value; $mo = [int]$m.Groups[2].Value
    $first = New-Object DateTime $y, $mo, 1, 0, 0, 0, ([DateTimeKind]::Utc)
    return $first.AddMonths(1).AddDays(-1).AddHours(23).AddMinutes(59).AddSeconds(59)
  }
  $dto = [DateTimeOffset]::MinValue
  if ([DateTimeOffset]::TryParse(([string]$spec + 'T23:59:59Z'), $script:Inv, [System.Globalization.DateTimeStyles]::AssumeUniversal, [ref]$dto)) { return $dto.UtcDateTime }
  return $null
}
function Q-FmtEnd($spec, [bool]$Short = $false) {
  $d = Q-EndOf $spec
  if ($null -eq $d) { return '' }
  $names = $script:MONTHS; if ($Short) { $names = $script:MON }
  if ([regex]::IsMatch([string]$spec, '^\d{4}-\d{2}$')) { return $names[$d.Month - 1] + ' ' + $d.Year }
  return $names[$d.Month - 1] + ' ' + $d.Day + ', ' + $d.Year
}
function Q-FmtLongDay($d) { $d = Q-Date $d; if ($null -eq $d) { return '' } return $script:MONTHS[$d.Month - 1] + ' ' + $d.Day + ', ' + $d.Year }
function Q-FmtDay($d) { $d = Q-Date $d; if ($null -eq $d) { return '' } return $script:MON[$d.Month - 1] + ' ' + $d.Day + ', ' + $d.Year }
# " (3 months ago)", for after a date. Nothing in the first weeks: the report is also read later, and
# "yesterday" would be wrong then.
function Q-Ago($d, $ref) {
  $n = Q-Round (Q-DaysBetween $ref $d)
  if ($n -lt 46) { return '' }
  if ($n -lt 548) { return ' (' + (Q-NumStr (Q-Round ($n / 30.4))) + ' months ago)' }
  return ' (' + (Q-NumStr (Q-Round ($n / 365))) + ' years ago)'
}
# Days between two dates as JS (ref - d) / DAY (fractional).
function Q-DaysBetween($ref, $d) { return ((Q-Ms $ref) - (Q-Ms $d)) / 86400000.0 }

# ---- versions, lists, text
function Q-CmpVer($a, $b) {
  # The numbers in each, compared in turn (a missing one is 0). Loops, not a pipeline: this is asked
  # for many times per check.
  $sa = [regex]::Split((Q-Str $a), '[^0-9]+'); $sb = [regex]::Split((Q-Str $b), '[^0-9]+')
  $i = 0; $j = 0
  while ($true) {
    while ($i -lt $sa.Length -and $sa[$i].Length -eq 0) { $i++ }
    while ($j -lt $sb.Length -and $sb[$j].Length -eq 0) { $j++ }
    if ($i -ge $sa.Length -and $j -ge $sb.Length) { return 0 }
    $x = 0.0; if ($i -lt $sa.Length) { $x = [double]$sa[$i]; $i++ }
    $y = 0.0; if ($j -lt $sb.Length) { $y = [double]$sb[$j]; $j++ }
    if ($x -ne $y) { if ($x -lt $y) { return -1 } else { return 1 } }
  }
}
function Q-Uniq($items) {
  $seen = @{}
  $out = New-Object System.Collections.ArrayList
  foreach ($x in (Q-Arr $items)) {
    $k = Q-Lc $x
    if (-not (Q-True $x) -or $seen.ContainsKey($k)) { continue }
    $seen[$k] = $true
    [void]$out.Add($x)
  }
  return ,($out.ToArray())
}
function Q-JoinList($items, $max = 5) {
  $items = Q-Uniq $items
  if (-not (Q-True $max)) { $max = 5 }
  if ($items.Count -gt $max) { return ((Q-Slice $items 0 $max) -join ', ') + ' and ' + ($items.Count - $max) + ' more' }
  if ($items.Count -le 2) { return ($items -join ' and ') }
  return ((Q-Slice $items 0 -1) -join ', ') + ' and ' + $items[$items.Count - 1]
}
function Q-Plural($n, [string]$one, [string]$many = '') {
  if ($many -eq '') { $many = $one + 's' }
  if ($n -eq 1) { return (Q-NumStr $n) + ' ' + $one }
  return (Q-NumStr $n) + ' ' + $many
}
function Q-Gb($x) {
  $n = Q-Num $x
  if ($null -eq $n) { return '?' }
  if ($n -ge 100) { return Q-NumStr (Q-Round $n) }
  return Q-NumStr ((Q-Round ($n * 10)) / 10)
}
# JS list.find(x => rx.test(x)) over strings: the first match or $null.
function Q-AnyMatch($list, [string]$Pattern, [string]$Flags = 'i') {
  foreach ($x in (Q-Arr $list)) { if (Q-Test $Pattern $x $Flags) { return $x } }
  return $null
}

# ---- JSON out (own writer: stable key order, JS-like numbers)
function Q-ToJson($v, [System.Text.StringBuilder]$sb) {
  if ($null -eq $v) { [void]$sb.Append('null'); return }
  if ($v -is [bool]) { if ($v) { [void]$sb.Append('true') } else { [void]$sb.Append('false') }; return }
  if ($v -is [double] -or $v -is [int] -or $v -is [long]) {
    $d = [double]$v
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d)) { [void]$sb.Append('null') } else { [void]$sb.Append((Q-NumStr $d)) }
    return
  }
  if ($v -is [string]) {
    [void]$sb.Append('"')
    foreach ($ch in $v.ToCharArray()) {
      $c = [int]$ch
      if ($ch -eq '"') { [void]$sb.Append('\"') }
      elseif ($ch -eq '\') { [void]$sb.Append('\\') }
      elseif ($c -eq 10) { [void]$sb.Append('\n') }
      elseif ($c -eq 13) { [void]$sb.Append('\r') }
      elseif ($c -eq 9) { [void]$sb.Append('\t') }
      elseif ($c -lt 32 -or $c -gt 126) { [void]$sb.Append('\u' + $c.ToString('x4')) }
      else { [void]$sb.Append($ch) }
    }
    [void]$sb.Append('"'); return
  }
  if ($v -is [System.Collections.IDictionary]) {
    [void]$sb.Append('{'); $first = $true
    foreach ($k in $v.Keys) {
      if (-not $first) { [void]$sb.Append(',') }
      $first = $false
      Q-ToJson ([string]$k) $sb; [void]$sb.Append(':'); Q-ToJson $v[$k] $sb
    }
    [void]$sb.Append('}'); return
  }
  if ($v -is [System.Collections.IEnumerable]) {
    [void]$sb.Append('['); $first = $true
    foreach ($x in $v) { if (-not $first) { [void]$sb.Append(',') }; $first = $false; Q-ToJson $x $sb }
    [void]$sb.Append(']'); return
  }
  if ($v -is [DateTime]) { Q-ToJson $v.ToUniversalTime().ToString('o') $sb; return }
  Q-ToJson ([string]$v) $sb
}
function Q-JsonText($v) { $sb = New-Object System.Text.StringBuilder; Q-ToJson $v $sb; return $sb.ToString() }

# ================================================================ os
# ---------------------------------------------------------------- os.ps1: prepare, macOS, Windows support, battery, vendor, device name
# Port of apps/core/app/engine.js (prepare, macKey..macModel, supportState..supportText, batteryHealth, vendor, deviceSummary.name/modelId).

function Q-DeepCopy($v) {
  if ($null -eq $v) { return $null }
  if ($v -is [System.Collections.IDictionary]) {
    $o = [ordered]@{}
    foreach ($k in $v.Keys) { $o[[string]$k] = Q-DeepCopy $v[$k] }
    return $o
  }
  if ($v -is [object[]]) {
    $list = New-Object System.Collections.ArrayList
    foreach ($x in $v) { [void]$list.Add((Q-DeepCopy $x)) }
    return ,($list.ToArray())
  }
  return $v
}
# JS typeof x === 'object' && x (non-null): a dictionary or an array.
function Q-IsObjectLike($x) { return ($x -is [System.Collections.IDictionary]) -or ($x -is [object[]]) }
# JS x || ''
function Q-OrEmpty($x) { if (Q-True $x) { return $x } return '' }
# JS toISOString()
function Q-IsoStr([DateTime]$d) { return $d.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", $script:Inv) }
# JS String(a).localeCompare(String(b)) for plain keys: ignoring case first, then lower before upper.
function Q-LocaleCmp($a, $b) {
  $x = Q-Str $a; $y = Q-Str $b
  $c = [string]::CompareOrdinal((Q-Lc $x), (Q-Lc $y))
  if ($c -ne 0) { if ($c -lt 0) { return -1 } else { return 1 } }
  $n = [math]::Min($x.Length, $y.Length)
  for ($i = 0; $i -lt $n; $i++) {
    if ($x[$i] -cne $y[$i]) { if ([char]::IsLower($x[$i])) { return -1 } else { return 1 } }
  }
  return 0
}
function Q-NamedDicts($list, [bool]$NeedName) {
  $l = New-Object System.Collections.ArrayList
  foreach ($a in (Q-Arr $list)) { if (($a -is [System.Collections.IDictionary]) -and ((-not $NeedName) -or (Q-True $a['name']))) { [void]$l.Add($a) } }
  return ,($l.ToArray())
}

function QacPrepare($raw) {
  if (-not (Q-IsObjectLike $raw)) { return $null }
  # A fresh copy in the port's own types (ordered dictionaries, [object[]], every number a [double]):
  # the app reads its files with JavaScriptSerializer, whose numbers are Int32 or Decimal.
  $s = Q-Convert $raw
  if ($s -isnot [System.Collections.IDictionary]) { return $s }
  if ($s['platform'] -ceq 'macos') { $s['platform'] = 'macos' } else { $s['platform'] = 'windows' }
  $s['device'] = Q-Obj $s['device']
  $s['os'] = Q-Obj $s['os']
  $s['storage'] = Q-Obj $s['storage']
  $s['storage']['system'] = Q-Obj $s['storage']['system']
  $s['storage']['disks'] = Q-Arr $s['storage']['disks']
  $s['storage']['volumes'] = Q-Arr $s['storage']['volumes']
  $s['battery'] = Q-Obj $s['battery']
  $s['updates'] = Q-Obj $s['updates']
  $s['updates']['pending'] = Q-Arr $s['updates']['pending']
  $s['updates']['recent'] = Q-Arr $s['updates']['recent']
  $s['updates']['recentInstalls'] = Q-Arr $s['updates']['recentInstalls']
  $s['updates']['autoUpdate'] = Q-Obj $s['updates']['autoUpdate']
  $s['security'] = Q-Obj $s['security']
  foreach ($k in @('encryption', 'firewall', 'autoLogin', 'remoteAccess', 'uac', 'tpm', 'defender')) { $s['security'][$k] = Q-Obj $s['security'][$k] }
  $s['security']['antivirus'] = Q-Arr $s['security']['antivirus']
  $s['security']['firewall']['profiles'] = Q-Obj $s['security']['firewall']['profiles']
  $s['security']['firewall']['products'] = Q-Arr $s['security']['firewall']['products']
  $s['accounts'] = Q-NamedDicts $s['accounts'] $true
  $s['software'] = Q-Obj $s['software']
  foreach ($k in @('apps', 'browsers', 'startup', 'launchItems', 'plugins', 'extensions', 'browserProfiles')) { $s['software'][$k] = Q-Arr $s['software'][$k] }
  $s['software']['apps'] = Q-NamedDicts $s['software']['apps'] $true
  $s['software']['extensions'] = Q-NamedDicts $s['software']['extensions'] $true
  $l = New-Object System.Collections.ArrayList
  foreach ($a in $s['software']['browserProfiles']) { if (Q-IsObjectLike $a) { [void]$l.Add($a) } }
  $s['software']['browserProfiles'] = $l.ToArray()
  if (-not (Q-IsObjectLike $s['software']['appUpdates'])) { $s['software']['appUpdates'] = $null }
  $s['backup'] = Q-Obj $s['backup']
  $s['backup']['timeMachine'] = Q-Obj $s['backup']['timeMachine']
  if (-not (Q-IsObjectLike $s['network'])) { $s['network'] = $null }
  $s['win11'] = Q-Obj $s['win11']
  $s['win11']['indicators'] = Q-Arr $s['win11']['indicators']
  $s['errors'] = Q-Arr $s['errors']
  $s['ignored'] = [object[]]@()
  $s['kept'] = @{}; $s['keptNow'] = @{}
  $s['isMac'] = ($s['platform'] -ceq 'macos')

  $st = $s['storage']['system']
  if ($null -eq (Q-Num $st['sizeGB']) -and $null -ne (Q-Num $st['sizeKB'])) { $st['sizeGB'] = (Q-Num $st['sizeKB']) / 1048576 }
  if ($null -eq (Q-Num $st['freeGB']) -and $null -ne (Q-Num $st['freeKB'])) { $st['freeGB'] = (Q-Num $st['freeKB']) / 1048576 }
  if ($null -eq (Q-Num $st['diskSizeGB']) -and $null -ne (Q-Num $st['diskBytes'])) { $st['diskSizeGB'] = (Q-Num $st['diskBytes']) / 1e9 }

  $l = New-Object System.Collections.ArrayList
  # Not the virus list: a new one comes several times a day and installs by itself.
  $virusList = 'KB2267602|Definition Updates'
  foreach ($p in $s['updates']['pending']) {
    $n = [ordered]@{}
    if ($p -is [string]) { $n['title'] = $p; if (-not (Q-Test $virusList $p)) { [void]$l.Add($n) }; continue }
    $t = $null
    if ($p -is [System.Collections.IDictionary]) {
      foreach ($k in $p.Keys) { $n[[string]$k] = $p[$k] }
      $t = $p['title']
      if (-not (Q-True $t)) { $t = $p['label'] }
    }
    elseif ($p -is [object[]]) { for ($i = 0; $i -lt $p.Count; $i++) { $n[[string]$i] = $p[$i] } }
    if (-not (Q-True $t)) { $t = '' }
    $n['title'] = $t
    if (Q-Test $virusList ((Q-Str $t) + ' ' + (Q-Str $n['kb']) + ' ' + (Q-Str $n['categories']))) { continue }
    [void]$l.Add($n)
  }
  $s['updates']['pending'] = $l.ToArray()

  if ($s['isMac']) {
    $l = New-Object System.Collections.ArrayList
    foreach ($p in $s['updates']['pending']) {
      $m = [regex]::Match((Q-Str $p['title']), '^(?:Title: )?([^\n\r\u2028\u2029]+?), Version: ([^,]+)')
      if ($m.Success) {
        $n = [ordered]@{}
        foreach ($k in $p.Keys) { $n[[string]$k] = $p[$k] }
        $n['title'] = $m.Groups[1].Value
        if (Q-True $p['version']) { $n['version'] = $p['version'] } else { $n['version'] = $m.Groups[2].Value.Trim() }
        [void]$l.Add($n)
      } else { [void]$l.Add($p) }
    }
    $cur = QacMacKey $s['os']['version']
    $f = New-Object System.Collections.ArrayList
    foreach ($p in $l) {
      $v = $p['version']
      if (-not (Q-True $v)) {
        $vm = [regex]::Match((Q-Str $p['title']), '([0-9]+(?:\.[0-9]+)+)\s*$')
        if ($vm.Success) { $v = $vm.Groups[1].Value } else { $v = '' }
      }
      $k = $null
      if ((Q-Test '^macOS\b' $p['title'] 'i') -and (Q-True $v)) { $k = QacMacKey $v }
      if ((Q-True $k) -and (Q-True $cur) -and (Q-CmpVer $k $cur) -gt 0) { continue }
      [void]$f.Add($p)
    }
    $s['updates']['pending'] = $f.ToArray()

    $il = New-Object System.Collections.ArrayList
    foreach ($x in $s['updates']['recentInstalls']) { if (($x -is [System.Collections.IDictionary]) -and (Q-True $x['title'])) { [void]$il.Add($x) } }
    $installs = $il.ToArray()
    $sys = New-Object System.Collections.ArrayList
    foreach ($x in $installs) {
      if ((Q-Lc $x['contentType']) -cne 'config-data' -and ((Q-Test 'softwareupdate|software update|installer|storedownload' (Q-OrEmpty $x['process']) 'i') -or (Q-Test 'security update|macos|os x|supplemental|safari' $x['title'] 'i'))) { [void]$sys.Add($x) }
    }
    $last = $null
    foreach ($x in $sys) {
      $d = Q-Date $x['date']
      if ($null -ne $d -and (Q-Test 'security update|macos|os x|supplemental|combo' $x['title'] 'i') -and ($null -eq $last -or (Q-Ms $d) -gt (Q-Ms $last))) { $last = $d }
    }
    if (-not (Q-True $s['updates']['lastInstalled']) -and $null -ne $last) { $s['updates']['lastInstalled'] = Q-IsoStr $last }
    $xp = Q-Date $s['security']['xprotectFileDate']
    foreach ($x in $installs) {
      $d = Q-Date $x['date']
      if ($null -ne $d -and (Q-Test 'xprotect' $x['title'] 'i') -and ($null -eq $xp -or (Q-Ms $d) -gt (Q-Ms $xp))) { $xp = $d }
    }
    if ($null -ne $xp) { $s['security']['xprotectUpdated'] = Q-IsoStr $xp }
    if ($s['updates']['recent'].Count -eq 0) {
      $r = New-Object System.Collections.ArrayList
      foreach ($x in $installs) {
        if ((Q-Lc $x['contentType']) -cne 'config-data') {
          $t = Q-Str $x['title']
          if (Q-True $x['version']) { $t = $t + ' ' + (Q-Str $x['version']) }
          $e = [ordered]@{}
          $e['title'] = $t
          $e['date'] = $x['date']
          [void]$r.Add($e)
        }
      }
      $s['updates']['recent'] = $r.ToArray()
    }
  }
  return $s
}

# ---------------------------------------------------------------- macOS
function QacMacKey($ver) {
  $p = (Q-Str (Q-OrEmpty $ver)).Split([char]'.')
  if ($p[0] -eq '') { return $null }
  if ($p[0] -ceq '10') {
    $q = '0'
    if ($p.Count -gt 1 -and $p[1] -ne '') { $q = $p[1] }
    return '10.' + $q
  }
  return $p[0]
}
function QacMacRel($key) {
  if ($null -eq $key) { return $null }
  foreach ($r in (Q-Arr $script:KB['macos'])) { if ($r['v'] -ceq $key) { return $r } }
  return $null
}
function QacMacPrefix($key) {
  if ((Q-CmpVer $key '10.12') -ge 0) { return 'macOS' }
  if ((Q-CmpVer $key '10.8') -ge 0) { return 'OS X' }
  return 'Mac OS X'
}
function QacMacName($key, $version) {
  $r = QacMacRel $key
  $v = $version
  if (-not (Q-True $v)) { $v = $key }
  $t = (QacMacPrefix $key) + ' ' + (Q-Str $v)
  if ($null -ne $r) { $t = $t + ' ' + (Q-Str $r['name']) }
  return $t
}
function QacMacShort($key) {
  $r = QacMacRel $key
  if ($null -ne $r) { return (QacMacPrefix $key) + ' ' + (Q-Str $r['name']) }
  return (QacMacPrefix $key) + ' ' + (Q-Str $key)
}
function QacIsAppleSilicon($s) {
  $d = $s['device']
  $id = Q-Str (Q-OrEmpty $d['modelId'])
  $cpu = Q-Str (Q-OrEmpty $d['cpu'])
  return ($d['arch'] -ceq 'arm64') -or (Q-Test '\bApple M[0-9]' $cpu 'i') -or (Q-Test '^Mac[0-9]+,[0-9]+\z' $id '') -or (Q-Test '^(MacBookAir10|MacBookPro1[78]|iMac21|Macmini9),' $id '')
}
function QacMacModel($s) {
  $d = $s['device']
  $id = Q-Str (Q-OrEmpty $d['modelId'])
  $m = $null
  if ($script:KB['macModels'].Contains($id)) { $m = $script:KB['macModels'][$id] }
  $fallback = $d['marketingName']
  if (-not (Q-True $fallback)) { $fallback = $d['model'] }
  if (-not (Q-True $fallback)) { $fallback = 'Mac' }
  if ($null -ne $m) {
    $name = $d['marketingName']
    if (-not (Q-True $name)) { $name = $m[0] }
    $note = $null
    if ($m.Count -gt 2 -and (Q-True $m[2])) { $note = $m[2] }
    # A Mac already on the newer macOS it runs only with other parts ($m[3]) is on its newest.
    $max = $m[1]; if ($m.Count -gt 3 -and (QacMacKey $s['os']['version']) -ceq $m[3]) { $max = $m[3] }
    return [ordered]@{ id = $id; name = $name; maxOS = $max; note = $note; appleSilicon = $false }
  }
  if (QacIsAppleSilicon $s) { return [ordered]@{ id = $id; name = $fallback; maxOS = $script:KB['macCurrent']; appleSilicon = $true } }
  return [ordered]@{ id = $id; name = $fallback; maxOS = $null; appleSilicon = $false }
}

function QacSupportState($endSpec, $ref, $approx) {
  if (-not (Q-True $endSpec)) { return [ordered]@{ state = 'yes'; text = '' } }
  $end = Q-EndOf $endSpec
  $text = (Q-FmtEnd $endSpec)
  if (Q-True $approx) { $text = $text + ' (expected)' }
  $endMs = 0.0; if ($null -ne $end) { $endMs = Q-Ms $end }
  $refMs = Q-Ms $ref
  if ($refMs -gt $endMs) { return [ordered]@{ state = 'no'; end = $end; text = (Q-FmtEnd $endSpec) } }
  $st = 'yes'
  if (($endMs - $refMs) / 86400000.0 -le 183) { $st = 'ending' }
  return [ordered]@{ state = $st; end = $end; text = $text }
}

# ---------------------------------------------------------------- Windows
function QacWinRel($s) {
  $build = Q-Num $s['os']['build']
  if ($null -eq $build) { return $null }
  if ($null -eq $script:WinSorted -or -not [object]::ReferenceEquals($script:WinSortedSrc, $script:KB)) {
    $script:WinSorted = Q-Sort $script:KB['windows'] { param($a, $b) $a['build'] - $b['build'] }
    $script:WinSortedSrc = $script:KB
  }
  $list = $script:WinSorted
  $rel = $null
  foreach ($r in $list) { if ($r['build'] -eq $build) { $rel = $r; break } }
  $newer = $false
  if ($null -eq $rel) {
    $lower = $null
    foreach ($r in $list) { if ($r['build'] -lt $build) { $lower = $r } }
    $rel = $lower
    if ($null -eq $rel) { $rel = $list[0] }
    if ($build -gt $list[$list.Count - 1]['build']) { $newer = $true }
  }
  $ed = Q-Lc ((Q-Str (Q-OrEmpty $s['os']['edition'])) + ' ' + (Q-Str (Q-OrEmpty $s['os']['name'])))
  $ltsc = Q-Test 'ltsc|ltsb|enterprises\b' $ed ''
  # Pro Education has the dates of Home and Pro.
  $ent = (-not $ltsc) -and (Q-Test 'enterprise|education' $ed '') -and -not (Q-Test 'pro(fessional)? ?education' $ed '')
  $isHome = (Q-Test '\bhome\b|^core' $ed '')
  $endSpec = $rel['end']
  if ($ltsc -and (Q-True $rel['iotLtscEnd']) -and (Q-Test 'iot' $ed '')) { $endSpec = $rel['iotLtscEnd'] }
  elseif ($ltsc -and (Q-True $rel['ltscEnd'])) { $endSpec = $rel['ltscEnd'] }
  elseif ($ent -and (Q-True $rel['entEnd'])) { $endSpec = $rel['entEnd'] }
  return [ordered]@{ rel = $rel; newer = $newer; ltsc = $ltsc; ent = $ent; home = $isHome; endSpec = $endSpec; build = $build }
}

function QacCpuWin11($cpu) {
  $c = Q-Lc $cpu
  $c = [regex]::Replace($c, ('\(r\)|\(tm\)|' + [char]0xAE + '|' + [char]0x2122), '')
  $c = [regex]::Replace($c, '\s+', ' ')
  if ($c -eq '') { return $null }
  # Microsoft's list starts at the Snapdragon 850.
  if (Q-Test 'snapdragon 835' $c '') { return $false }
  if (Q-Test 'core ultra|snapdragon|ryzen ai|qualcomm|apple m[0-9]' $c '') { return $true }
  if ((Q-Test 'intel.*core [3579] [0-9]{3}[a-z]' $c '') -or (Q-Test '\b(n100|n200|n95|n97|n150|n250|n300|n305|n355)\b' $c '')) { return $true }
  # The Core X desktop processors of the 7th generation (i7-7800X, i9-7980XE) are on the list too.
  if (Q-Test 'core i[79]-7[89][0-9][0-9]x' $c '') { return $true }
  $m = [regex]::Match($c, 'core i[3579]-([0-9]{3,5})')
  if ($m.Success) {
    $n = $m.Groups[1].Value
    if ($n.Length -eq 3) { $gen = 1 }
    elseif ($n.Length -eq 5) { $gen = [int]$n.Substring(0, 2) }
    elseif ($n[0] -eq '1') { $gen = [int]$n.Substring(0, 2) }
    else { $gen = [int]$n.Substring(0, 1) }
    return ($gen -ge 8)
  }
  if (Q-Test 'core i[3579] cpu|core2|core 2|pentium (dual|d |4)|celeron m|athlon (ii|64)|phenom|opteron|sempron|turion|\bfx-|\ba[0-9]{1,2}-[0-9]{4}|\be[0-9]-[0-9]{4}' $c '') { return $false }
  $m = [regex]::Match($c, 'ryzen.*?\b([0-9])[0-9]{3}([a-z]*)\b')
  # Of the 2000 series, those with built-in graphics (2400G, 2500U) are not on Microsoft's list.
  if ($m.Success) { return ([int]$m.Groups[1].Value -ge 2 -and -not ($m.Groups[1].Value -eq '2' -and (Q-Test '^(ge?|u|h)\z' $m.Groups[2].Value ''))) }
  return $null
}

$script:RED_REASONS = @{
  'tpmversion' = 'no TPM 2.0 security chip'; 'tpm' = 'no TPM 2.0 security chip'
  'cpufms' = "processor is not on Microsoft's supported list"; 'cpumodel' = "processor is not on Microsoft's supported list"
  'cpucores' = 'processor has too few cores'; 'cpuspeed' = 'processor is too slow'; 'processor' = 'processor is not supported'
  'uefisecureboot' = 'Secure Boot / UEFI not turned on'; 'secureboot' = 'Secure Boot / UEFI not turned on'
  'securebootcapable' = 'Secure Boot / UEFI not turned on'; 'uefi' = 'Secure Boot / UEFI not turned on'
  'memory' = 'less than 4 GB of memory'; 'systemdrivesize' = 'drive smaller than 64 GB'; 'directx' = 'graphics not supported'; 'wddm' = 'graphics not supported'
}

# JS indicatorRank: Windows' readiness results are ordered by release, not by their codenames as text.
function QacIndicatorRank($key) {
  $k = (Q-Str $key).ToUpperInvariant()
  if ($k -ceq 'UNV') { return 10000.0 }
  $m = [regex]::Match($k, '^[A-Z]{2}([0-9][0-9])H([12])\z')
  if ($m.Success) { return [double]([int]$m.Groups[1].Value * 10 + [int]$m.Groups[2].Value) }
  return 0.0
}
$script:TPM_OFF_TEXT = 'no TPM 2.0 security chip found (it may be turned off in the startup settings)'

# Windows' own readiness result for its newest release, if it ran (as engine.js win11Latest).
function QacWin11Latest($s) {
  $indl = New-Object System.Collections.ArrayList
  foreach ($i in (Q-Arr $s['win11']['indicators'])) { if (($i -is [System.Collections.IDictionary]) -and ((Q-True $i['upgEx']) -or (Q-True $i['redReason']))) { [void]$indl.Add($i) } }
  if ($indl.Count -eq 0) { return $null }
  $sorted = Q-Sort $indl.ToArray() { param($a, $b) $x = (QacIndicatorRank $a['key']) - (QacIndicatorRank $b['key']); if ($x -ne 0) { return $x }; Q-LocaleCmp $a['key'] $b['key'] }
  return $sorted[$sorted.Count - 1]
}
# No TPM found on a processor Windows 11 supports, and Windows' own check does not say otherwise (as engine.js tpmMaybeOff).
function QacTpmMaybeOff($s) {
  $tp = $s['security']['tpm']['present']
  if (-not (QacIsFalse $tp) -or -not (QacIsTrue (QacCpuWin11 $s['device']['cpu']))) { return $false }
  $latest = QacWin11Latest $s
  if ($null -eq $latest -or -not (Q-Test 'red' $latest['upgEx'] 'i')) { return $true }
  foreach ($r in [regex]::Split((Q-Str (Q-OrEmpty $latest['redReason'])), '[\s,;]+')) {
    if ($script:RED_REASONS.ContainsKey((Q-Lc $r)) -and (Q-Test 'processor' $script:RED_REASONS[(Q-Lc $r)] '')) { return $false }
  }
  return $true
}
function QacWin11Eligibility($s) {
  $blockers = New-Object System.Collections.ArrayList
  $fixable = New-Object System.Collections.ArrayList
  $notes = New-Object System.Collections.ArrayList
  $windowsSays = $null
  $tpm = $s['security']['tpm']
  $tv = $tpm['version']
  $cpu = QacCpuWin11 $s['device']['cpu']
  $cpuFalse = ($cpu -is [bool]) -and (-not $cpu)
  $cpuTrue = ($cpu -is [bool]) -and $cpu
  $tpm2 = (QacIsTrue $tpm['present']) -and (Q-Test '^2' (Q-Str (QacOr $tv '')) '')
  $noTpm = 'no TPM 2.0 security chip'
  if (QacTpmMaybeOff $s) { $noTpm = $script:TPM_OFF_TEXT }
  $latest = QacWin11Latest $s
  if ($null -ne $latest) {
    if (Q-Test 'red' $latest['upgEx'] 'i') { $windowsSays = 'red' }
    elseif (Q-Test 'green|yellow' $latest['upgEx'] 'i') { $windowsSays = 'green' }
    foreach ($r in [regex]::Split((Q-Str (Q-OrEmpty $latest['redReason'])), '[\s,;]+')) {
      if ($r -eq '' -or (Q-Lc $r) -ceq 'none') { continue }
      $text = $r
      if ($script:RED_REASONS.ContainsKey((Q-Lc $r))) { $text = $script:RED_REASONS[(Q-Lc $r)] }
      # A reason this check's own findings rule out is from an older run of Windows' check.
      if (Q-Test 'TPM' $text '') { if ($tpm2) { continue }; $text = $noTpm }
      if (Q-Test 'secure boot' $text 'i') { if (-not (QacIsTrue $s['security']['secureBoot'])) { [void]$fixable.Add($text) } } else { [void]$blockers.Add($text) }
    }
  }
  if (($tpm['present'] -is [bool]) -and (-not $tpm['present'])) { [void]$blockers.Add($noTpm) }
  elseif ((Q-True $tv) -and -not (Q-Test '^2' $tv '')) { [void]$blockers.Add('TPM is version ' + (Q-Str $tv) + ' (2.0 needed)') }
  if ($s['device']['firmwareMode'] -ceq 'Legacy BIOS') { [void]$fixable.Add('running in legacy BIOS mode (UEFI with Secure Boot needed)') }
  $ram = Q-Num $s['device']['ramGB']
  if ($null -ne $ram -and $ram -lt 3.8) { [void]$blockers.Add('less than 4 GB of memory') }
  $disk = Q-Num $s['storage']['system']['diskSizeGB']
  if (-not (Q-True $disk)) { $disk = Q-Num $s['storage']['system']['sizeGB'] }
  # A drive sold as 64 GB is 58 to 60 here (in units of 1024). Windows' own "ready" goes before both rules.
  if ($null -ne $disk -and $disk -lt 55 -and $windowsSays -cne 'green') { [void]$blockers.Add('drive smaller than 64 GB') }
  if ($cpuFalse -and $windowsSays -cne 'green') {
    $has = $false
    foreach ($b in $blockers) { if (Q-Test 'processor' $b '') { $has = $true; break } }
    if (-not $has) { [void]$blockers.Add('processor (' + (Q-Str $s['device']['cpu']) + ") is not on Microsoft's supported list") }
  }
  if ($null -eq $cpu -and $windowsSays -cne 'green') { [void]$notes.Add('processor support could not be confirmed') }

  $verdict = 'unknown'
  if ($blockers.Count -gt 0) { $verdict = 'no' }
  elseif ($fixable.Count -gt 0) { $verdict = 'fixable' }
  elseif ($windowsSays -ceq 'green' -or ($cpuTrue -and (Q-True $tv) -and (Q-Test '^2' $tv ''))) { $verdict = 'yes' }
  $bu = Q-Uniq $blockers.ToArray()
  $fu = Q-Uniq $fixable.ToArray()
  return [ordered]@{ verdict = $verdict; blockers = $bu; fixable = $fu; notes = $notes.ToArray() }
}

# ---------------------------------------------------------------- OS overview
function QacOsInfo($s, $ref) {
  if (Q-True $s['isMac']) {
    $key = QacMacKey $s['os']['version']
    $rel = QacMacRel $key
    if (Q-True $key) { $label = QacMacName $key $s['os']['version'] }
    else { $label = $s['os']['name']; if (-not (Q-True $label)) { $label = 'macOS' } }
    if ($null -ne $rel) { $support = QacSupportState $rel['end'] $ref $rel['approx'] }
    elseif ((Q-True $key) -and (Q-CmpVer $key $script:KB['macCurrent']) -gt 0) { $support = [ordered]@{ state = 'yes'; text = '' } }
    else { $support = [ordered]@{ state = 'unknown'; text = '' } }
    $model = QacMacModel $s
    $up = [ordered]@{ known = (Q-True $model['maxOS']); model = $model }
    if (Q-True $model['maxOS']) {
      $up['target'] = $model['maxOS']
      $up['targetName'] = QacMacShort $model['maxOS']
      $up['atNewest'] = ((Q-CmpVer $key $model['maxOS']) -ge 0)
      $tr = QacMacRel $model['maxOS']
      if ($null -ne $tr) { $up['targetSupport'] = QacSupportState $tr['end'] $ref $tr['approx'] }
      else { $up['targetSupport'] = [ordered]@{ state = 'yes'; text = '' } }
    }
    $short = $label; if (Q-True $key) { $short = QacMacShort $key }
    return [ordered]@{ family = 'macos'; key = $key; label = $label; short = $short; support = $support; upgrade = $up }
  }

  $w = QacWinRel $s
  $name = $s['os']['name']
  if (-not (Q-True $name)) { if ($null -ne $w) { $name = $w['rel']['product'] } else { $name = 'Windows' } }
  $ver = $s['os']['displayVersion']
  if (-not (Q-True $ver)) { if ($null -ne $w) { $ver = $w['rel']['version'] } else { $ver = '' } }
  $nameS = Q-Str $name; $verS = Q-Str $ver
  $label = $nameS
  if ((Q-True $ver) -and $nameS.IndexOf($verS, [StringComparison]::Ordinal) -lt 0) { $label = $nameS + ' ' + $verS }
  $label = $label.Trim()
  if ($null -eq $w) { return [ordered]@{ family = 'windows'; label = $label; short = $name; support = [ordered]@{ state = 'unknown'; text = '' }; upgrade = [ordered]@{ known = $false } } }
  $rel = $w['rel']
  if ($w['newer']) { $support = [ordered]@{ state = 'yes'; text = ''; newer = $true } }
  else {
    $support = QacSupportState $w['endSpec'] $ref $rel['approx']
    $lics = New-Object System.Collections.ArrayList
    foreach ($l in (Q-Arr $s['os']['esuLicenses'])) { if (($l -is [System.Collections.IDictionary]) -and (Q-True $l['licensed'])) { [void]$lics.Add($l) } }
    if ($support['state'] -ceq 'no' -and (Q-True $rel['esuEnd'])) {
      $esuEnd = [string]$rel['esuEnd']
      $company = $w['ent'] -or $w['ltsc'] -or $lics.Count -gt 0
      # A company's licence is for the year in its name. Home cannot have one: signed up, it is until esuEnd.
      $until = ''
      foreach ($l in $lics) {
        $e = $esuEnd
        $m = (Q-Rx 'year ?([123])' 'i').Match((Q-Str $l['name']))
        if (-not $w['home'] -and $m.Success) { $e = [string]$rel['esuYears'][[int]$m.Groups[1].Value - 1] }
        if ([string]::CompareOrdinal($e, $until) -gt 0) { $until = $e }
      }
      # Without one that still runs, what the others do not get tells: a newer build, or a newer monthly update
      # that waits, or is installed and waits for the restart. Never a date alone: the others get updates too.
      $from = $rel['lastFree']; if ($company) { $from = $rel['lastYear1'] }
      $newer = (Q-Num $s['os']['ubr']) -gt $from['ubr']
      $given = Q-Arr $s['updates']['pending']
      if (Q-True $s['updates']['rebootPending']) { $given = $given + (Q-Arr $s['updates']['recent']) }
      foreach ($u in $given) {
        $m = [regex]::Match((Q-Str (Q-Obj $u)['title']), '^(20[0-9][0-9]-[0-9][0-9]) (?:Cumulative Update for Windows |Security Update \(KB|.*\([0-9]{5}\.[0-9]+\)\z)')
        if ($m.Success -and [string]::CompareOrdinal($m.Groups[1].Value, [string]$from['month']) -gt 0) { $newer = $true }
      }
      if ($newer -and [string]::CompareOrdinal($until, $esuEnd) -lt 0) { $until = $esuEnd }
      if ($until -ne '' -and (Q-Ms $ref) -le (Q-Ms (Q-EndOf $until))) { $support = [ordered]@{ state = 'esu'; text = (Q-FmtEnd $rel['end']); esuText = (Q-FmtEnd $until) } }
      elseif (-not $company -and (Q-Ms $ref) -le (Q-Ms (Q-EndOf $esuEnd))) { $support['esuAvailable'] = $true }
    }
  }
  $up = [ordered]@{ known = $true }
  $build = $w['build']
  $isWin10 = ($rel['product'] -ceq 'Windows 10')
  $isOld = ($build -lt 10240)
  if ($isOld -or $isWin10) {
    $up['elig'] = QacWin11Eligibility $s
    $up['target'] = 'Windows 11'
    $up['targetName'] = 'Windows 11'
    $up['atNewest'] = $false
    $up['possible'] = ($up['elig']['verdict'] -ceq 'yes' -or $up['elig']['verdict'] -ceq 'fixable')
  } else {
    $latest = $null
    foreach ($r in $script:KB['windows']) { if ($r['product'] -ceq $script:KB['winLatest']['product'] -and $r['version'] -ceq $script:KB['winLatest']['version']) { $latest = $r; break } }
    $up['target'] = $script:KB['winLatest']['product'] + ' ' + $script:KB['winLatest']['version']
    $up['targetName'] = $up['target']
    $up['atNewest'] = ($w['newer'] -or $build -ge $latest['build'] -or $rel['version'] -ceq '26H1')
    $up['possible'] = $true
  }
  return [ordered]@{ family = 'windows'; label = $label; short = $rel['product']; rel = $rel; edition = $w; support = $support; upgrade = $up }
}

function QacSupportText($o) {
  $sp = $o['support']
  switch ($sp['state']) {
    'yes' { if ($sp['newer']) { return 'newer than this app knows (assumed supported)' } if (Q-True $sp['text']) { return 'supported until ' + $sp['text'] } return 'supported' }
    'ending' { return 'support ends ' + $sp['text'] }
    'esu' { return 'main support ended ' + $sp['text'] + '; getting extended updates until ' + $sp['esuText'] }
    'no' { return 'support ended ' + $sp['text'] }
    default { return 'support status unknown' }
  }
}

# ---------------------------------------------------------------- battery
function QacBatteryHealth($b) {
  $design = Q-Num $b['designCapacity']
  $full = Q-Num $b['fullChargeCapacity']
  if ($null -eq $full) {
    $raw = Q-Num $b['rawMaxCapacity']
    $mc = Q-Num $b['maxCapacity']
    if ($null -ne $raw -and $raw -gt 100) { $full = $raw }
    elseif ($null -ne $mc -and $mc -gt 100) { $full = $mc }
    else { $full = $null }
  }
  $pct = Q-Num $b['maxCapacityPct']
  if ($null -eq $pct -and $null -ne $full -and (Q-True $design)) { $pct = Q-Round (($full / $design) * 100) }
  if ($null -eq $pct -and $null -ne (Q-Num $b['maxCapacity']) -and (Q-Num $b['maxCapacity']) -le 100) { $pct = Q-Num $b['maxCapacity'] }
  if ($null -ne $pct) { $pct = [math]::Min(100.0, [math]::Max(0.0, [double]$pct)) }
  $cond = $b['condition']; if (-not (Q-True $cond)) { $cond = $null }
  return [ordered]@{ pct = $pct; cycles = (Q-Num $b['cycleCount']); condition = $cond }
}

# ---------------------------------------------------------------- vendor, device name
function QacVendor($m) {
  $v = (Q-Str (Q-OrEmpty $m)).Trim()
  $known = @(@('^dell', 'Dell'), @('hewlett|^hp\b', 'HP'), @('lenovo', 'Lenovo'), @('asus', 'ASUS'), @('^acer', 'Acer'),
    @('micro-star|^msi\b', 'MSI'), @('^microsoft', 'Microsoft'), @('samsung', 'Samsung'), @('toshiba', 'Toshiba'), @('gigabyte', 'Gigabyte'))
  foreach ($k in $known) { if (Q-Test $k[0] $v 'i') { return $k[1] } }
  if (Q-Test 'system manufacturer|to be filled|default string|^o\.?e\.?m|^(none|n\/a)$' $v 'i') { return '' }
  return ([regex]::Replace($v, ',?\s+(inc\.?|corporation|corp\.?|co\.,? ?ltd\.?|ltd\.?|llc)$', '', 'IgnoreCase')).Trim()
}
# The `name` field of deviceSummary.
function QacDeviceName($s, $ref) {
  if (Q-True $s['isMac']) { return (QacMacModel $s)['name'] }
  $mk = QacVendor $s['device']['manufacturer']
  # A PC put together from parts can have the maker's placeholder here.
  $md = (Q-Str (Q-OrEmpty $s['device']['model'])).Trim()
  if (Q-Test '^(system product name|system version|to be filled.*|default string|o\.?e\.?m\.?|none|n\/a)$' $md 'i') { $md = '' }
  if ((Q-True $mk) -and (Q-Lc $md).IndexOf((Q-Lc $mk), [StringComparison]::Ordinal) -ne 0) { $n = $mk + ' ' + $md }
  elseif (Q-True $md) { $n = $md }
  else { $n = $mk }
  $n = $n.Trim()
  if ($n -eq '') { return 'PC' }
  return $n
}
function QacModelId($s) {
  $m = $s['device']['modelId']
  if (Q-True $m) { return $m }
  return ''
}

# ================================================================ apps
# ---------------------------------------------------------------- apps (port of engine.js: program lists and reviews)

# Fast regex helpers (plain loops, one cached Regex per pattern): the review runs thousands of tests.
$script:QacRxs = New-Object 'System.Collections.Generic.Dictionary[string,System.Text.RegularExpressions.Regex]'
function QacRegex([string]$p, [string]$flags = 'i') {
  $key = $flags + '|' + $p
  $rx = $null
  if (-not $script:QacRxs.TryGetValue($key, [ref]$rx)) { $rx = Q-Rx $p $flags; $script:QacRxs[$key] = $rx }
  return $rx
}
# JS list.find((x) => new RegExp(p, 'i').test(x)): the first matching item or $null.
function QacFirst($list, [string]$p) {
  $rx = QacRegex $p 'i'
  foreach ($x in $list) {
    if ($x -is [string]) { if ($rx.IsMatch($x)) { return $x } }
    elseif ($rx.IsMatch([string](Q-Str $x))) { return $x }
  }
  return $null
}
$script:QacAppUpdTools = @{ homebrew = 'Homebrew'; index = "Homebrew's public app list"; winget = 'winget' }

# The last results, for the same lists (the scan and its copy without the Ignore choices share them).
$script:QacNamesMemo = New-Object System.Collections.ArrayList
function QacAllNames($s) {
  $sw = Q-Obj $s['software']
  $la = $sw['apps']; $ll = $sw['launchItems']; $ls = $sw['startup']
  foreach ($m in $script:QacNamesMemo) {
    if ([object]::ReferenceEquals($la, $m.A) -and [object]::ReferenceEquals($ll, $m.L) -and [object]::ReferenceEquals($ls, $m.S)) { return ,$m.Out }
  }
  $r = QacAllNamesCore $s
  $script:QacNamesMemo.Insert(0, @{ A = $la; L = $ll; S = $ls; Out = $r })
  while ($script:QacNamesMemo.Count -gt 4) { $script:QacNamesMemo.RemoveAt(4) }
  return ,$r
}
function QacAllNamesCore($s) {
  $out = New-Object System.Collections.ArrayList
  $sw = Q-Obj $s['software']
  foreach ($a in (Q-Arr $sw['apps'])) { $n = $a['name']; if ($n -is [string]) { if ($n.Length -gt 0) { [void]$out.Add($n) } } elseif (Q-True $n) { [void]$out.Add($n) } }
  foreach ($x in (Q-Arr $sw['launchItems'])) {
    $v = $null
    if ($x -is [System.Collections.IDictionary]) { $v = $x['name']; if (-not (Q-True $v)) { $v = '[object Object]' } }
    else { $v = $x }
    if (Q-True $v) { [void]$out.Add($v) }
  }
  foreach ($x in (Q-Arr $sw['startup'])) {
    $v = ''
    if ($x -is [System.Collections.IDictionary]) { $v = $x['name'] }
    if (Q-True $v) { [void]$out.Add($v) }
  }
  return ,($out.ToArray())
}
# The items that one of the definitions' patterns finds, in their order: each pattern's first match is among
# them, so the patterns are then tried on these few (the same list and definitions give the same answer).
$script:QacCandMemo = New-Object System.Collections.ArrayList
function QacCands($list, $defs) {
  foreach ($m in $script:QacCandMemo) { if ([object]::ReferenceEquals($list, $m.L) -and [object]::ReferenceEquals($defs, $m.D)) { return ,$m.C } }
  $pats = New-Object System.Collections.ArrayList
  foreach ($d in (Q-Arr $defs)) { [void]$pats.Add($d[1]) }
  $any = QacAnyRx $pats
  $c = New-Object System.Collections.ArrayList
  if ($null -ne $any) {
    foreach ($x in $list) {
      if ($x -is [string]) { if ($any.IsMatch($x)) { [void]$c.Add($x) } }
      elseif ($any.IsMatch([string](Q-Str $x))) { [void]$c.Add($x) }
    }
  }
  $r = $c.ToArray()
  $script:QacCandMemo.Insert(0, @{ L = $list; D = $defs; C = $r })
  while ($script:QacCandMemo.Count -gt 8) { $script:QacCandMemo.RemoveAt(8) }
  return ,$r
}
function QacFindDefs($s, $defs) {
  $names = QacAllNames $s
  $cn = QacCands $names $defs
  $out = New-Object System.Collections.ArrayList
  foreach ($d in (Q-Arr $defs)) { if ($null -ne (QacFirst $cn $d[1])) { [void]$out.Add($d[0]) } }
  return ,($out.ToArray())
}
# Remote-control apps found, without those the person chose to leave as they are (as engine.js remoteTools):
# { name, leftover }, leftover when no installed program has it (only what starts with the computer).
function QacRemoteTools($s) {
  $names = QacAllNames $s
  $cn = QacCands $names $script:KB['remoteTools']
  $apps = Q-Arr (Q-Obj $s['software'])['apps']
  $out = New-Object System.Collections.ArrayList
  foreach ($d in (Q-Arr $script:KB['remoteTools'])) {
    if ($null -eq (QacFirst $cn $d[1])) { continue }
    $app = $null
    $rx = QacRegex ([string]$d[1]) 'i'
    foreach ($a in $apps) { $n = $a['name']; if (-not ($n -is [string])) { $n = [string](Q-Str $n) }; if ($rx.IsMatch($n)) { $app = $a; break } }
    $nm = $d[0]; if ($null -ne $app) { $nm = $app['name'] }
    if (-not (QacIsIgnored $s ([ordered]@{ name = $nm }))) { [void]$out.Add([ordered]@{ name = $d[0]; leftover = ($null -eq $app) }) }
  }
  return ,($out.ToArray())
}

# The last two results (the scan, and the scan without the person's Ignore choices, are asked for in turn).
$script:QacOldMemo = New-Object System.Collections.ArrayList
function QacOldSoftware($s) {
  foreach ($m in $script:QacOldMemo) {
    if ([object]::ReferenceEquals($s, $m.For) -and [object]::ReferenceEquals($s['ignored'], $m.Ign)) { return ,$m.Out }
  }
  $r = QacOldSoftwareCore $s
  $script:QacOldMemo.Insert(0, @{ For = $s; Ign = $s['ignored']; Out = $r })
  while ($script:QacOldMemo.Count -gt 2) { $script:QacOldMemo.RemoveAt(2) }
  return ,$r
}
# "Any of these KB patterns" as one regular expression (JS list.some((p) => new RegExp(p, 'i').test(x))):
# with many programs, each is tested once, and only the ones it finds are tested pattern by pattern.
function QacAnyRx($patterns) {
  $parts = New-Object System.Collections.ArrayList
  foreach ($p in $patterns) { [void]$parts.Add('(?:' + [string]$p + ')') }
  if ($parts.Count -eq 0) { return $null }
  return (QacRegex ($parts.ToArray() -join '|') 'i')
}
function QacOldSoftwareCore($s) {
  $found = New-Object System.Collections.ArrayList
  $sw = Q-Obj $s['software']
  $apps = Q-Arr $sw['apps']
  $defs = New-Object System.Collections.ArrayList
  foreach ($def in (Q-Arr $script:KB['oldSoftware'])) { if ((Q-True $def['platform']) -and $def['platform'] -ne $s['platform']) { continue }; [void]$defs.Add($def) }
  $pats = New-Object System.Collections.ArrayList; foreach ($def in $defs) { [void]$pats.Add($def['re']) }
  $any = QacAnyRx $pats
  # The programs one of the patterns finds, in their order (each pattern's first match is among them).
  $cand = New-Object System.Collections.ArrayList
  if ($null -ne $any) { foreach ($a in $apps) { $n = $a['name']; if (-not ($n -is [string])) { $n = [string](Q-Str $n) }; if ($any.IsMatch($n)) { [void]$cand.Add($a) } } }
  foreach ($def in $defs) {
    $app = $null
    foreach ($a in $cand) {
      if (QacHit $def['re'] $a['name']) {
        if ((-not (Q-True $def['minVersion'])) -or ((Q-True $a['version']) -and (Q-CmpVer $a['version'] $def['minVersion']) -lt 0 -and (Q-CmpVer $a['version'] $def['fromVersion']) -ge 0)) { $app = $a; break }
      }
    }
    if ($null -ne $app) {
      $ver = ''; if (Q-True $app['version']) { $ver = $app['version'] }
      # keep: not on a macOS that no longer opens it (Office 2011 on 10.15 and later).
      $keep = (Q-True $def['keep']) -and -not ((Q-True $def['worksBelow']) -and (Q-CmpVer $s['os']['version'] $def['worksBelow']) -ge 0)
      [void]$found.Add([ordered]@{ name = $def['name']; app = $app['name']; version = $ver; why = $def['why']; keep = $keep })
    }
  }
  $plug = New-Object System.Collections.ArrayList
  foreach ($p in (Q-Arr $sw['plugins'])) { [void]$plug.Add((Q-Str $p)) }
  $plug = $plug.ToArray()
  $hasFound = {
    param($rx)
    foreach ($f in $found) { if (Q-Test $rx $f['name'] 'i') { return $true } }
    return $false
  }
  if (($null -ne (QacFirst $plug 'flash player')) -and -not (& $hasFound 'flash')) {
    [void]$found.Add([ordered]@{ name = 'Adobe Flash Player'; app = 'Flash Player browser plug-in'; why = 'discontinued in 2020 and no longer safe' })
  }
  if (($null -ne (QacFirst $plug 'silverlight')) -and -not (& $hasFound 'silverlight')) {
    [void]$found.Add([ordered]@{ name = 'Microsoft Silverlight'; app = 'Silverlight browser plug-in'; why = 'support ended in October 2021' })
  }
  if ($null -ne (QacFirst $plug 'javaappletplugin')) {
    [void]$found.Add([ordered]@{ name = 'Java browser plug-in'; app = 'JavaAppletPlugin'; why = 'browser Java plug-ins are a common attack route and no browser supports them' })
  }
  $out = New-Object System.Collections.ArrayList
  foreach ($o in $found) {
    if (-not (QacIsIgnored $s ([ordered]@{ name = $o['app'] })) -and -not (QacIsIgnored $s ([ordered]@{ name = $o['name'] }))) { [void]$out.Add($o) }
  }
  return ,($out.ToArray())
}
# Programs the person chose to leave as they are: the same program, but not another major version
# under the same base name ("Python 3.12" left as it is says nothing about "Python 2"), as engine.js.
function QacVerMajor($name) {
  $t = Q-Replace (Q-Str (Q-OrEmpty $name)) '\s*\(.*?\)\s*' ' '
  $m = (QacRegex '\b(?:version\s+)?v?([0-9]+)(?:\.[0-9]+)+\b' 'i').Match($t)
  if (-not $m.Success) { $m = (QacRegex '\s([0-9]+)\s*\z' '').Match($t) }
  if ($m.Success) { return $m.Groups[1].Value }
  return $null
}
function QacIsIgnored($s, $x) {
  foreach ($i in (Q-Arr $s['ignored'])) {
    if (-not (QacSameProgram $x $i)) { continue }
    if ((Q-True $x['id']) -and (Q-True $i['id']) -and (Q-Lc $x['id']) -ceq (Q-Lc $i['id'])) { return $true }
    $va = QacVerMajor $x['name']; $vb = QacVerMajor $i['name']
    if ($null -eq $va -or $null -eq $vb -or $va -ceq $vb) { return $true }
  }
  return $false
}

function QacBackupApps($s) {
  $sw = Q-Obj $s['software']
  $names = New-Object System.Collections.ArrayList
  foreach ($a in (Q-Arr $sw['apps'])) { [void]$names.Add($a['name']) }
  $names = $names.ToArray()
  $any = QacAnyRx (Q-Arr $script:KB['backupApps'])
  $cn = New-Object System.Collections.ArrayList
  if ($null -ne $any) { foreach ($x in $names) { if ($x -is [string]) { if ($any.IsMatch($x)) { [void]$cn.Add($x) } } elseif ($any.IsMatch([string](Q-Str $x))) { [void]$cn.Add($x) } } }
  $cn = $cn.ToArray()
  $out = New-Object System.Collections.ArrayList
  foreach ($re in (Q-Arr $script:KB['backupApps'])) {
    $m = QacFirst $cn $re
    if (Q-True $m) { [void]$out.Add($m) }
  }
  return ,($out.ToArray())
}

function QacIsSystemApp($a) {
  # Apple's own apps (as engine.js isSystemApp).
  $b = $a['bundleId']
  if ($b -is [string]) { if ($b.StartsWith('com.apple.', [StringComparison]::Ordinal)) { return $true } }
  elseif ((Q-True $b) -and ([string](Q-Str $b)).StartsWith('com.apple.', [StringComparison]::Ordinal)) { return $true }
  return ($a['signer'] -is [string] -and $a['signer'] -ceq 'Apple')
}
function Q-Str-Or($v) { if (Q-True $v) { return $v } return '' }
# "Uninstall Torch" or "Torch Uninstaller" beside Torch: part of that app (as engine.js uninstallerOf).
function QacUninstallerOf($a, $apps) {
  $m = [regex]::Match((Q-Str $a['name']).Trim(), '^(?:uninstall(?:er)?\s+(.+?)|(.+?)\s+uninstall(?:er)?)$', 'IgnoreCase')
  if (-not $m.Success) { return $null }
  $base = Q-Lc $(if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value })
  foreach ($b in $apps) { if ((-not [object]::ReferenceEquals($b, $a)) -and (Q-Lc (Q-Str $b['name'])) -ceq $base) { return $b } }
  return $null
}

# The last result is kept for the same scan object: checks and the report model both ask for it.
# The last two reviews (the scan, and the scan without the person's Ignore choices, are asked for in turn).
$script:QacReviewMemo = New-Object System.Collections.ArrayList
function QacAppReview($s) {
  foreach ($m in $script:QacReviewMemo) {
    if ([object]::ReferenceEquals($s, $m.For) -and [object]::ReferenceEquals($s['ignored'], $m.Ign)) { return ,$m.Out }
  }
  $r = QacAppReviewCore $s
  $script:QacReviewMemo.Insert(0, @{ For = $s; Ign = $s['ignored']; Out = $r })
  while ($script:QacReviewMemo.Count -gt 2) { $script:QacReviewMemo.RemoveAt(2) }
  return ,$r
}
function QacAppReviewCore($s) {
  $items = New-Object System.Collections.ArrayList
  $taken = @{}
  $sw = Q-Obj $s['software']
  $apps = Q-Arr $sw['apps']
  $isMac = Q-True $s['isMac']
  $push = {
    param($a, $name, $kind, $verdict, $why)
    $nm = $name; if ($null -ne $a) { $nm = $a['name'] }
    $key = Q-Lc $nm
    $had = $taken[$key]
    # (Office 2011's Word and Office 2016's have one name: two old copies, two items.)
    if ($null -ne $had -and -not ($null -ne $a -and $kind -ceq 'old' -and $had.kind -ceq 'old' -and -not (QacSame $had.a $a))) { return }
    $taken[$key] = @{ a = $a; kind = $kind }
    $ver = ''; if (($null -ne $a) -and (Q-True $a['version'])) { $ver = Q-Str $a['version'] }
    [void]$items.Add([ordered]@{ name = $nm; version = $ver; kind = $kind; verdict = $verdict; why = $why; leftover = ($null -eq $a) })
  }
  $appFor = {
    param($re)
    $rx = QacRegex ([string]$re) 'i'
    foreach ($a in $apps) { $n = $a['name']; if (-not ($n -is [string])) { $n = [string](Q-Str $n) }; if ($rx.IsMatch($n)) { return $a } }
    return $null
  }
  $names = QacAllNames $s
  $cnP = QacCands $names $script:KB['pups']
  $cnR = QacCands $names $script:KB['remoteTools']
  # Other programs that a remote-control pattern found here also names ("TeamViewer Host" beside "TeamViewer") are
  # part of it. Every program that an unwanted pattern finds is named (two driver updaters are two programs), except a
  # part of one: a program whose name begins the same as one named before, and on a Mac an app's own uninstaller.
  $found = New-Object System.Collections.ArrayList
  $pups = New-Object System.Collections.ArrayList
  $why = 'Many people do not want this kind of program: it may show ads, change browser settings or push paid upgrades. Keep it if you use it.'
  foreach ($d in (Q-Arr $script:KB['pups'])) {
    if ($null -eq (QacFirst $cnP $d[1])) { continue }
    $rx = QacRegex ([string]$d[1]) 'i'; $hit = $false
    foreach ($a in $apps) {
      if (-not $rx.IsMatch([string]$a['name'])) { continue }
      $hit = $true; $n = Q-Lc $a['name']
      $part = $isMac -and ($null -ne (QacUninstallerOf $a $apps))
      foreach ($p in $pups) { if ($n.StartsWith($p, [StringComparison]::Ordinal) -or $p.StartsWith($n, [StringComparison]::Ordinal)) { $part = $true; break } }
      if (-not $part) { [void]$pups.Add($n); & $push $a $d[0] 'pup' 'remove' $why }
    }
    if (-not $hit) { & $push $null $d[0] 'pup' 'remove' $why }
  }
  foreach ($d in (Q-Arr $script:KB['remoteTools'])) {
    if ($null -ne (QacFirst $cnR $d[1])) { [void]$found.Add($d[1]); & $push (& $appFor $d[1]) $d[0] 'remote' 'ask' 'Helpers and IT companies use programs like this, and so do scammers. If you do not know who put it there, uninstall it.' }
  }
  $old = QacOldSoftware $s
  foreach ($o in $old) {
    $def = $null
    foreach ($d in (Q-Arr $script:KB['oldSoftware'])) { if ($d['name'] -ceq $o['name']) { $def = $d; break } }
    # The copy that was found (Office 2011's "Microsoft Excel" 14.7, not a current Excel 16 of the same name).
    $ap = $null
    $ov = Q-Str (Q-OrEmpty $o['version'])
    foreach ($a in $apps) { if ($a['name'] -ceq $o['app'] -and (Q-Str (Q-OrEmpty $a['version'])) -ceq $ov) { $ap = $a; break } }
    $verdict = 'remove'; if (($null -ne $def) -and (Q-True $def['update'])) { $verdict = 'update' } elseif (Q-True $o['keep']) { $verdict = 'keep' }
    & $push $ap $o['name'] 'old' $verdict $o['why']
  }
  $flags = Q-Arr $script:KB['appFlags']
  $fpats = New-Object System.Collections.ArrayList; foreach ($x in $flags) { [void]$fpats.Add($x[1]) }
  $flagAny = QacAnyRx $fpats
  # The virus protection Windows Security Center names is known: not a program to ask about.
  $avNames = New-Object System.Collections.ArrayList
  if (-not $isMac) {
    foreach ($v in (Q-Arr (Q-Obj $s['security'])['antivirus'])) {
      $n = ''; if ($v -is [System.Collections.IDictionary]) { $n = (Q-Lc (Q-Str $v['name'])).Trim() }
      if ($n.Length -ge 3 -and $n.IndexOf('defender', [StringComparison]::Ordinal) -lt 0) { [void]$avNames.Add($n) }
    }
  }
  # QacSameProgram of the program and each name (a name has no id), with the names' details worked out once.
  $avInfo = New-Object System.Collections.ArrayList; foreach ($v in $avNames) { [void]$avInfo.Add((QacProgInfo @{ name = $v })) }
  $isAv = {
    param($a)
    $an = Q-Lc (Q-Str $a['name'])
    $xi = $null
    for ($vi = 0; $vi -lt $avNames.Count; $vi++) {
      if ($an.StartsWith($avNames[$vi], [StringComparison]::Ordinal)) { return $true }
      if (-not (Q-True $a['name'])) { continue }
      if ($null -eq $xi) { $xi = QacProgInfo $a }
      $oi = $avInfo[$vi]
      if (($xi.key.Length -gt 0 -and $xi.key -ceq $oi.key) -or ($xi.base.Length -ge 3 -and $xi.base -ceq $oi.base) -or ($xi.alnum.Length -ge 3 -and $xi.alnum -ceq $oi.alnum)) { return $true }
    }
    return $false
  }
  $foundRx = New-Object System.Collections.ArrayList; foreach ($p in $found) { [void]$foundRx.Add((QacRegex $p 'i')) }
  foreach ($a in $apps) {
    # (Without a bundle id or signer, as on Windows, a program is not one of Apple's.)
    if (($null -ne $a['bundleId'] -or $null -ne $a['signer']) -and (QacIsSystemApp $a)) { continue }
    if ($avNames.Count -gt 0 -and (& $isAv $a)) { continue }
    if ($isMac -and ($null -ne (QacUninstallerOf $a $apps))) { continue }
    $an = $a['name']; if (-not ($an -is [string])) { $an = [string](Q-Str $an) }
    $part = $false
    foreach ($r in $foundRx) { if ($r.IsMatch($an)) { $part = $true; break } }
    if ($pups.Count -gt 0) { $n = Q-Lc $an; foreach ($p in $pups) { if ($n.StartsWith($p, [StringComparison]::Ordinal) -or $p.StartsWith($n, [StringComparison]::Ordinal)) { $part = $true; break } } }
    if ($part) { continue }
    $f = $null
    if ($null -ne $flagAny -and $flagAny.IsMatch($an)) { foreach ($x in $flags) { if (QacHit $x[1] $a['name']) { $f = $x; break } } }
    if ($null -ne $f) { & $push $a $a['name'] 'flag' $f[2] $f[3] }
    elseif ($isMac -and $a['signer'] -ceq 'unsigned') { & $push $a $a['name'] 'unknown' 'ask' 'not signed by a known developer, so the Mac cannot check who made it' }
    elseif ($isMac -and $a['signer'] -ceq 'Developer build') { & $push $a $a['name'] 'unknown' 'ask' 'a test version, not a normal release' }
    elseif ((-not $isMac) -and $(if ($a['publisher'] -is [string]) { $a['publisher'].Trim() -eq '' } else { (Q-Str (Q-Str-Or $a['publisher'])).Trim() -eq '' }) -and -not (Q-Test '^microsoft\b' $a['name'] 'i')) { & $push $a $a['name'] 'unknown' 'ask' 'no maker is listed, so it is not clear where it came from' }
  }
  $out = New-Object System.Collections.ArrayList
  foreach ($x in $items) { if (-not (QacIsIgnored $s $x)) { [void]$out.Add($x) } }
  return ,($out.ToArray())
}

function QacUpdText($v, $max = 300) {
  if (-not (Q-True $max)) { $max = 300 }
  if (-not (($v -is [string]) -or (($v -is [double]) -and -not [double]::IsNaN($v) -and -not [double]::IsInfinity($v)))) { return '' }
  $t = Q-Str $v
  if ($t.Length -gt ($max * 4)) { $t = $t.Substring(0, [int]($max * 4)) }
  $t = Q-Replace $t '[\u0000-\u001f\u007f-\u009f\u00ad\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]' ' '
  $t = (Q-Replace $t '\s+' ' ').Trim()
  if ($t.Length -gt $max) { $t = $t.Substring(0, [int]$max) }
  return $t.Trim()
}
$script:QacRepCache = @{}
function Q-Replace([string]$Text, [string]$Pattern, [string]$With, [string]$Flags = '') {
  $key = $Flags + '|' + $Pattern
  $rx = $script:QacRepCache[$key]
  if ($null -eq $rx) { $rx = Q-Rx $Pattern $Flags; $script:QacRepCache[$key] = $rx }
  return $rx.Replace($Text, $With)
}

$script:QacAuMemo = New-Object System.Collections.ArrayList
function QacAppUpdateReview($s) {
  $u0 = (Q-Obj $s['software'])['appUpdates']
  $ign = Q-Arr $s['ignored']
  foreach ($m in $script:QacAuMemo) {
    if ([object]::ReferenceEquals($u0, $m.U) -and $s['isMac'] -eq $m.Mac -and (($ign.Count -eq 0 -and $m.Ign.Count -eq 0) -or [object]::ReferenceEquals($s['ignored'], $m.IgnRef))) { return $m.Out }
  }
  $r = QacAppUpdateReviewCore $s
  if ($null -ne $u0) {
    $script:QacAuMemo.Insert(0, @{ U = $u0; Mac = $s['isMac']; Ign = $ign; IgnRef = $s['ignored']; Out = $r })
    while ($script:QacAuMemo.Count -gt 4) { $script:QacAuMemo.RemoveAt(4) }
  }
  return $r
}
function QacAppUpdateReviewCore($s) {
  $sw = Q-Obj $s['software']
  $u = $sw['appUpdates']
  if (-not (Q-True $u)) { return $null }
  $u = Q-Obj $u
  $uTool = $u['tool']
  $mac = (Q-True $s['isMac']) -or $uTool -ceq 'homebrew' -or $uTool -ceq 'index'
  $list = New-Object System.Collections.ArrayList
  $hasIgn = ((Q-Arr $s['ignored']).Count -gt 0)
  foreach ($x in (Q-Arr $u['list'])) {
    if (-not ($x -is [System.Collections.IDictionary])) { continue }
    $xn = $x['name']
    if ($xn -is [string]) { if ($xn.Length -eq 0) { continue } } elseif (-not (Q-True $xn)) { continue }
    $id = $x['id']; if (-not (Q-True $id)) { $id = $xn }
    if ($id -isnot [string]) { $id = Q-Str $id }
    $ver = $x['version']; if ($ver -isnot [string]) { if (Q-True $ver) { $ver = Q-Str $ver } else { $ver = '' } }
    $av = $x['available']; if ($av -isnot [string]) { if (Q-True $av) { $av = Q-Str $av } else { $av = '' } }
    $kind = $null
    $xkind = $x['kind']
    if (($xkind -is [string]) -and (('formula', 'cask', 'app') -ccontains $xkind)) { $kind = $xkind }
    elseif ($mac -and $uTool -ceq 'homebrew') { $kind = 'cask' }
    if ($xn -isnot [string]) { $xn = Q-Str $xn }
    if ($xn.IndexOf([char]0x2026) -ge 0) { $xn = Q-Replace $xn '\u2026\z' '...' }
    # Microsoft's one-time tools for moving to another Windows: never an update (KB upgradeTools).
    if ((Q-Test $script:KB['upgradeTools']['re'] $xn 'i') -or (Q-IndexOf $script:KB['upgradeTools']['ids'] $id) -ge 0) { continue }
    $item = [ordered]@{ name = $xn; id = $id; version = $ver; available = $av; kind = $kind }
    if (-not ($hasIgn -and (QacIsIgnored $s $item))) { [void]$list.Add($item) }
  }
  $tool = $null
  if (($uTool -is [string]) -and (('homebrew', 'index', 'winget') -ccontains $uTool)) { $tool = $script:QacAppUpdTools[$uTool] }
  if (-not (Q-True $tool)) { if ($mac) { $tool = $script:QacAppUpdTools['homebrew'] } else { $tool = $script:QacAppUpdTools['winget'] } }
  $detail = QacUpdText $u['detail'] 200
  $reason = $null; if (Q-True $u['reason']) { $reason = Q-Str $u['reason'] }
  return [ordered]@{ tool = $tool; mac = $mac; checked = ($u['checked'] -eq $true -and $u['checked'] -is [bool]); reason = $reason; detail = $detail; list = $list.ToArray() }
}
# Each program is named under one report item only (as engine.js updateOwners): "Program updates"
# leaves out what the program review, the old programs and the web browsers name.
function QacVerParts($v) {
  $t = $v; if ($t -isnot [string]) { $t = Q-Str $t }
  $ms = [regex]::Matches($t, '[0-9]+')
  $out = New-Object object[] $ms.Count
  for ($i = 0; $i -lt $out.Length; $i++) { $out[$i] = [double]$ms[$i].Value }
  return ,$out
}
function QacSameVerStart($pa, $pb) {
  if ($pa.Count -eq 0 -or $pb.Count -eq 0) { return $false }
  for ($i = 0; $i -lt [math]::Min($pa.Count, $pb.Count); $i++) { if ($pa[$i] -ne $pb[$i]) { return $false } }
  return $true
}
# The owner's name keys are worked out once; an entry's once for all owners.
function QacOwner($name, $version, $rx, $min) {
  $key = ''; $pi = $null; if (Q-True $name) { $key = QacAppKey @{ name = $name }; $pi = QacProgInfo @{ name = $name } }
  $rxo = $null; if ($null -ne $rx) { $rxo = QacRegex ([string]$rx) 'i' }
  return @{ name = $name; has = (Q-True $name); key = $key; lname = (Q-Lc $name); ver = (QacVerParts $version); rx = $rx; rxo = $rxo; min = $min; browser = $null; pi = $pi; comb = $null }
}
function QacUpdateOwners($s, $review, $old) {
  $owners = New-Object System.Collections.ArrayList
  # Outdated programs are owned below, with their minimum version (a current copy is not theirs).
  foreach ($r in $review) {
    if ($r['kind'] -ceq 'old') { continue }
    $defs = @()
    if ($r['kind'] -ceq 'pup') { $defs = Q-Arr $script:KB['pups'] } elseif ($r['kind'] -ceq 'remote') { $defs = Q-Arr $script:KB['remoteTools'] }
    $rx = $null
    foreach ($d in $defs) { if ($d[0] -ceq $r['name'] -or (QacHit $d[1] $r['name'])) { $rx = $d[1]; break } }
    [void]$owners.Add((QacOwner $r['name'] $r['version'] $rx $null))
  }
  foreach ($o in $old) {
    $def = $null; foreach ($d in (Q-Arr $script:KB['oldSoftware'])) { if ($d['name'] -ceq $o['name']) { $def = $d; break } }
    $rx = $null; $min = $null
    if ($null -ne $def) { $rx = $def['re']; if (Q-True $def['minVersion']) { $min = $def['minVersion'] } }
    $ver = ''; if (Q-True $o['version']) { $ver = $o['version'] }
    [void]$owners.Add((QacOwner $o['app'] $ver $rx $min))
  }
  foreach ($b in (Q-Arr (Q-Obj $s['software'])['browsers'])) {
    $nm = QacBrowserName $b['name']
    $short = QacShortBrowser $nm
    [void]$owners.Add(@{ browser = [ordered]@{ name = $nm; short = $short }; bfull = (QacBrLc $nm); bshort = (QacBrLc $short); bids = $script:BROWSER_IDS[(Q-Str $nm)]; comb = $null })
  }
  # One holder shared by the owners: the owners' patterns as a single alternation, a quick "none of them" test.
  $holder = @{ done = $false; rx = $null }
  foreach ($o in $owners) { $o['comb'] = $holder }
  return ,($owners.ToArray())
}
function QacOwned($owners, $x) {
  if ($owners.Count -eq 0) { return $false }
  $xv = $null; $xi = $null
  $xnRaw = $x['name']
  $xn = $xnRaw; if ($xn -isnot [string]) { $xn = Q-Str $xn }
  $xnl = $xn; if ($xnl.IndexOf([char]0x130) -ge 0) { $xnl = $xnl.Replace($script:QacDotI, $script:QacDotILc) }
  $xnl = $xnl.ToLowerInvariant()
  $xk = $script:QacMemoKey[$xnl]
  if ($null -eq $xk) { $xk = QacAppKey $x }
  $xhas = ($xn.Length -gt 0) -or ($xnRaw -isnot [string] -and (Q-True $xnRaw))
  $cut = ''; if ($xn.EndsWith('...', [StringComparison]::Ordinal)) { $cut = (Q-Lc $xn.Substring(0, $xn.Length - 3)).Trim() }
  $xidl = $null; $tail = $null
  $holder = $owners[0]['comb']
  $anyRx = $null
  foreach ($o in $owners) {
    # As QacIsBrowserEntry, with the browser's and the entry's names worked out once.
    if ($null -ne $o.browser) {
      if ($null -eq $xidl) {
        $idv = $x['id']; if ($idv -isnot [string]) { $idv = Q-Str $idv }
        $xidl = $idv; if ($xidl.IndexOf([char]0x130) -ge 0) { $xidl = $xidl.Replace($script:QacDotI, $script:QacDotILc) }
        $xidl = $xidl.ToLowerInvariant()
      }
      $bids = $o.bids
      if ($null -ne $bids) { foreach ($bi in $bids) { if ($bi -ceq $xidl) { return $true } } }
      $bfull = $o.bfull; $bshort = $o.bshort
      if ($xnl -ceq $bfull -or $xnl -ceq $bshort -or $xnl -ceq ($bshort + ' browser')) { return $true }
      if ($xnl.StartsWith($bfull, [StringComparison]::Ordinal)) {
        if ($null -eq $tail) { $tail = QacRegex $script:QacBrowserTail '' }
        if ($tail.IsMatch($xnl.Substring($bfull.Length))) { return $true }
      }
      continue
    }
    $claim = $false
    if ($o.has) {
      if ($xk -ceq $o.key) { $claim = $true }
      elseif ($cut.Length -ge 3 -and $o.lname.StartsWith($cut, [StringComparison]::Ordinal)) { $claim = $true }
      else {
        $ov = $o.ver
        if ($ov.Count -gt 0) {
          if ($null -eq $xv) { $xv = QacVerParts $x['version'] }
          if ($xv.Count -gt 0) {
            # QacSameVerStart, then QacSameProgram of the entry and the owner (the owner has no id).
            $same = $true; $m = $xv.Count; if ($ov.Count -lt $m) { $m = $ov.Count }
            for ($i = 0; $i -lt $m; $i++) { if ($xv[$i] -ne $ov[$i]) { $same = $false; break } }
            if ($same -and $xhas) {
              if ($null -eq $xi) { $xi = QacProgInfo $x }
              $oi = $o.pi
              if ($xi.key.Length -gt 0 -and $xi.key -ceq $oi.key) { $claim = $true }
              elseif ($xi.base.Length -ge 3 -and $xi.base -ceq $oi.base) { $claim = $true }
              elseif ($xi.alnum.Length -ge 3 -and $xi.alnum -ceq $oi.alnum) { $claim = $true }
            }
          }
        }
      }
    }
    if (-not $claim -and $null -ne $o.rxo) {
      if ($null -eq $anyRx) {
        $anyRx = $true
        if ($null -ne $holder) {
          if (-not $holder.done) {
            $holder.done = $true
            $pats = New-Object System.Collections.ArrayList; $ok = $true
            foreach ($q in $owners) { if ($null -ne $q['rx']) { $ps = [string]$q['rx']; if ($ps -match '\\[1-9k]') { $ok = $false }; [void]$pats.Add('(?:' + $ps + ')') } }
            if ($ok -and $pats.Count -gt 0) { $holder.rx = QacRegex ($pats.ToArray() -join '|') 'i' }
          }
          if ($null -ne $holder.rx) { $anyRx = $holder.rx.IsMatch($xn) }
        }
      }
      if ($anyRx -and $o.rxo.IsMatch($xn)) { $claim = $true }
    }
    # An entry at or above the old program's minimum version is another, current copy (Excel 16, not Office 2011's).
    if ($claim -and -not ((Q-True $o.min) -and (Q-True $x['version']) -and (Q-CmpVer $x['version'] $o.min) -ge 0)) { return $true }
  }
  return $false
}
# A row's text with the check's detail after it, as a sentence.
function QacWithDetail($text, $detail) {
  if (-not (Q-True $detail)) { return $text }
  $d = [string]$detail
  $end = '.'; if (Q-Test '[.!?]\z' $d '') { $end = '' }
  return $text + '. ' + $d.Substring(0, 1).ToUpperInvariant() + $d.Substring(1) + $end
}

# Memo tables (name text -> result): the same names are compared over and over by the ignore check.
$script:QacMemoKey = @{}
$script:QacMemoBase = @{}
$script:QacMemoAlnum = @{}
function QacAppKey($a) {
  $n = Q-Lc $a['name']
  $k = $script:QacMemoKey[$n]
  if ($null -ne $k) { return $k }
  $k = Q-Replace $n '\s*\(.*?\)\s*' ' '
  $k = Q-Replace $k '\s+' ' '
  $k = $k.Trim()
  $script:QacMemoKey[$n] = $k
  return $k
}
# Name without version numbers, for matching renamed installs.
function QacBaseName($name) {
  $t = Q-Str $name
  $m = $script:QacMemoBase[$t]
  if ($null -ne $m) { return $m }
  $r = Q-Replace $t '\s*\(.*?\)\s*' ' '
  $r = Q-Replace $r '\b(version\s+)?v?[0-9]+(\.[0-9]+)+\b' ' ' 'i'
  $r = Q-Replace $r '\s+[0-9]+\s*\z' ' '
  $r = Q-Replace $r '\s+-\s*\z' ' '
  $r = Q-Replace $r '\s+' ' '
  $r = $r.Trim()
  $script:QacMemoBase[$t] = $r
  return $r
}
function QacAlnum($s) {
  $t = Q-Lc $s
  $m = $script:QacMemoAlnum[$t]
  if ($null -ne $m) { return $m }
  $r = Q-Replace $t '[^a-z0-9]+' ''
  $script:QacMemoAlnum[$t] = $r
  return $r
}
$script:QacInfo = New-Object 'System.Collections.Generic.Dictionary[string,object]'
# What sameProgram compares for one program (name text and id text), worked out once.
function QacProgInfo($p) {
  $name = $p['name']; $id = $p['id']
  $ns = ''; if ($name -is [string]) { $ns = $name } else { $ns = Q-Str $name }
  $ids = ''; if ($id -is [string]) { $ids = $id } elseif (Q-True $id) { $ids = Q-Str $id }
  $ck = $ns + [string][char]1 + $ids
  $info = $null
  if ($script:QacInfo.TryGetValue($ck, [ref]$info)) { return $info }
  $info = @{
    key = (QacAppKey @{ name = $ns }); base = (Q-Lc (QacBaseName $ns)); alnum = (QacAlnum $ns)
    aid = ''; lid = ''; hasId = ($ids.Length -gt 0)
  }
  if ($info.hasId) { $info.aid = QacAlnum $ids; $info.lid = Q-Lc $ids }
  $script:QacInfo[$ck] = $info
  return $info
}
function QacSameProgram($a, $p) {
  if ($null -eq $a -or $null -eq $p) { return $false }
  $an = $a['name']; $pn = $p['name']
  if ($an -is [string]) { if ($an.Length -eq 0) { return $false } } elseif (-not (Q-True $an)) { return $false }
  if ($pn -is [string]) { if ($pn.Length -eq 0) { return $false } } elseif (-not (Q-True $pn)) { return $false }
  $x = QacProgInfo $a
  $y = QacProgInfo $p
  if ($x.key.Length -gt 0 -and $x.key -ceq $y.key) { return $true }
  if ($x.base.Length -ge 3 -and $x.base -ceq $y.base) { return $true }
  if ($x.alnum.Length -ge 3 -and ($x.alnum -ceq $y.alnum -or ($y.hasId -and $x.alnum -ceq $y.aid))) { return $true }
  return ($x.hasId -and $y.hasId -and $x.lid -ceq $y.lid)
}
# JS new RegExp(p, 'i').test(text) without the generic helper's overhead.
function QacHit([string]$p, $text) {
  $rx = $null
  if (-not $script:QacRxs.TryGetValue('i|' + $p, [ref]$rx)) { $rx = Q-Rx $p 'i'; $script:QacRxs['i|' + $p] = $rx }
  if ($text -is [string]) { return $rx.IsMatch($text) }
  return $rx.IsMatch([string](Q-Str $text))
}

# ================================================================ browsers
# ---------------------------------------------------------------- browsers.ps1
# Port of engine.js: browser short names, add-on / notification / search reviews, network review
# (Wi-Fi, DNS, shares), proxy and hosts-file review, browser status and review.
# Needs core.ps1 (+ os.ps1 QacMacKey, apps.ps1 QacAppUpdateReview for QacBrowserReview).

# JS-flavoured regex (ASCII \d \w \b, ignore case optional), cached.
$script:BrRxCache = @{}
function QacBrRx([string]$Pattern, [bool]$IgnoreCase = $true) {
  $key = [string]$IgnoreCase + '|' + $Pattern
  $rx = $script:BrRxCache[$key]
  if ($null -eq $rx) {
    $opt = [System.Text.RegularExpressions.RegexOptions]::ECMAScript
    if ($IgnoreCase) { $opt = $opt -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase }
    # ECMAScript cannot be combined with CultureInvariant: the Regex keeps the culture it is made under.
    $rx = Q-Invariant { New-Object System.Text.RegularExpressions.Regex $Pattern, $opt }
    $script:BrRxCache[$key] = $rx
  }
  return $rx
}
function QacBrTest([string]$Pattern, $Text, [bool]$IgnoreCase = $true) {
  $t = [string](Q-Str $Text)
  # .NET ignore-case folds the Kelvin sign and long s onto k and s; JS does not: hide every non-ASCII character
  if ($IgnoreCase) { $t = [regex]::Replace($t, '[^\x00-\x7F]', [string][char]1) }
  return (QacBrRx $Pattern $IgnoreCase).IsMatch($t)
}
# JS String(x)
function QacBrString($x) {
  if ($null -eq $x) { return 'null' }
  if ($x -is [System.Collections.IDictionary]) { return '[object Object]' }
  if ($x -is [object[]]) { $p = New-Object System.Collections.ArrayList; foreach ($i in $x) { if ($null -eq $i) { [void]$p.Add('') } else { [void]$p.Add((QacBrString $i)) } }; return ($p.ToArray() -join ',') }
  return Q-Str $x
}
# JS (x || '') then String
function QacBrOrEmpty($x) { if (Q-True $x) { return Q-Str $x } return '' }
function QacBrLc($x) { return Q-Lc (Q-Str $x) }
# JS parseInt(str, 10): a number or NaN.
function QacBrParseInt($x) {
  $m = [regex]::Match((Q-Str $x), '^[\s]*([-+]?[0-9]+)')
  if (-not $m.Success) { return [double]::NaN }
  return [double]::Parse($m.Groups[1].Value, $script:Inv)
}

# ---------------------------------------------------------------- short names, users, where
$script:BROWSER_SHORT = @{ 'google chrome' = 'Chrome'; 'microsoft edge' = 'Edge'; 'brave' = 'Brave'; 'brave browser' = 'Brave'; 'mozilla firefox' = 'Firefox'; 'firefox' = 'Firefox' }
$script:GOOD_ENGINE_RX = '(^|\.)((google|yahoo|yandex)\.(com|[a-z]{2}|com?\.[a-z]{2})|bing\.com|duckduckgo\.com|ecosia\.org|startpage\.com|search\.brave\.com|qwant\.com|kagi\.com|baidu\.com|naver\.com|seznam\.cz)\z'
$script:ENGINE_NAME = '\b(google|bing|duckduckgo|ecosia|startpage|brave|qwant|kagi)\b'

function QacBrowserShort($b) {
  $v = $script:BROWSER_SHORT[(QacBrLc $b)]
  if (Q-True $v) { return $v }
  if (Q-True $b) { return Q-Str $b }
  return 'the browser'
}
function QacGoodEngine($h) {
  $h = Q-Str $h
  return ($h.Length -le 253) -and (QacBrTest '^[a-z0-9.-]+\z' $h) -and (QacBrTest $script:GOOD_ENGINE_RX $h)
}
function QacEngineName($n) { return QacBrTest $script:ENGINE_NAME $n }
function QacBrowserUsers($s) {
  $users = New-Object System.Collections.ArrayList
  foreach ($x in (Q-Arr $s['software']['extensions'])) { $u = $x['user']; if (Q-True $u) { [void]$users.Add($u) } }
  foreach ($x in (Q-Arr $s['software']['browserProfiles'])) { $u = $x['user']; if (Q-True $u) { [void]$users.Add($u) } }
  $r = Q-Uniq $users.ToArray()
  return ,$r
}
function QacWhereLabel($s, $x) {
  $u = QacBrowserUsers $s
  $t = ''
  if ($u.Count -gt 1 -and (Q-True $x['user'])) { $t = ', ' + (Q-Str $x['user']) }
  return (QacBrowserShort $x['browser']) + $t
}
function QacWhereText($s, $x) {
  $u = QacBrowserUsers $s
  $t = ''
  if ($u.Count -gt 1 -and (Q-True $x['user'])) { $t = (Q-Str $x['user']) + "'s " }
  return $t + (QacBrowserShort $x['browser'])
}

# ---------------------------------------------------------------- add-ons
function QacExtKey($x) {
  $id = $x['id']; if (-not (Q-True $id)) { $id = $x['name'] }
  return QacBrLc ((Q-Str $x['browser']) + '|' + (Q-Str $x['user']) + '|' + (Q-Str $x['profile']) + '|' + (Q-Str $id))
}
# Where a website or an extension was found, for the app's own fixes (KB qacFixes): the browser, the person and the profile.
function QacFixPlace($x) {
  $p = [ordered]@{}
  foreach ($k in 'browser', 'user', 'profile') { $v = ''; if (Q-True $x[$k]) { $v = Q-Str $x[$k] }; $p[$k] = $v }
  return $p
}
# The protection settings an app can turn on, by their names in KB qacFixes.
function QacFixSettings($Ids) {
  $names = $script:KB['qacFixes']['settings']['names']
  $list = New-Object System.Collections.ArrayList
  foreach ($id in $Ids) { [void]$list.Add([ordered]@{ id = $id; name = $names[$id] }) }
  return [ordered]@{ kind = 'settings'; items = $list.ToArray() }
}
# JS keptKey: a website or an extension that the person can choose to keep, by its kind, browser, person and id or name.
function QacKeptKey([string]$kind, $x, [string]$id) { $p = QacFixPlace $x; return QacBrLc ($kind + '|' + $p['browser'] + '|' + $p['user'] + '|' + $id) }
function QacByChoice([string]$names) { return 'Nothing to do (left as they are, by choice: ' + $names + ')' }
function QacRealAddons($s) {
  $out = New-Object System.Collections.ArrayList
  foreach ($e in (Q-Arr $s['software']['extensions'])) {
    if ((Q-IndexOf $script:KB['builtinExtensions'] $e['id']) -lt 0) { [void]$out.Add($e) }
  }
  return ,($out.ToArray())
}
function QacAddonReview($s) {
  $trustedPat = [string]$script:KB['trustedAddonMakers']
  $flags = New-Object System.Collections.ArrayList
  foreach ($d in ((Q-Arr $script:KB['appFlags']) + (Q-Arr $script:KB['addonFlags']))) {
    [void]$flags.Add(@{ label = $d[0]; rx = [string]$d[1]; why = $d[3] })
  }
  $items = New-Object System.Collections.ArrayList
  $seen = @{}
  $real = QacRealAddons $s
  foreach ($e in $real) {
    $name = Q-Str $e['name']
    $ov = Q-Arr $e['overrides']
    $f = $null
    foreach ($x in $flags) { if (Q-Test $x['rx'] $name 'i') { $f = $x; break } }
    $verdict = $null
    $why = ''
    $idStr = 'undefined'; if ($null -ne $e['id']) { $idStr = QacBrString $e['id'] }
    $searchOk = (Q-IndexOf $script:KB['searchAddonIds'] $idStr) -ge 0
    $hasSearch = (Q-IndexOf $ov 'search') -ge 0
    $isHard = $false
    if ($null -ne $f) { $isHard = ($f['label'] -ceq 'Toolbar or search changer') -or ($f['label'] -ceq 'Crypto miner') }
    if ($hasSearch -and -not $searchOk -and -not (QacEngineName $name)) { $verdict = 'remove'; $why = "changes the web browser's search engine, usually to one that shows more ads" }
    elseif ($hasSearch -and -not $searchOk) { $verdict = 'ask'; $why = "changes the web browser's search engine; make sure it is the real one from that search company" }
    elseif ($null -ne $f -and $isHard -and -not (Q-Test $trustedPat $name 'i')) { $verdict = 'remove'; $why = $f['why'] }
    elseif ((Q-IndexOf $ov 'homepage') -ge 0 -or (Q-IndexOf $ov 'startup') -ge 0) { $verdict = 'ask'; $why = 'changes the page the web browser opens with' }
    elseif ((Q-IndexOf $ov 'newtab') -ge 0) { $verdict = 'ask'; $why = 'replaces the page that opens with each new tab' }
    elseif ($null -ne $f -and -not (Q-Test $trustedPat $name 'i')) { $verdict = 'ask'; $why = $f['why'] }
    if ($null -eq $verdict) { continue }
    $where = QacWhereLabel $s $e
    $k = QacBrLc ($name + '|' + $where)
    $place = QacFixPlace $e; $place['id'] = ''; if (Q-True $e['id']) { $place['id'] = Q-Str $e['id'] }
    $oid = $name; if (Q-True $e['id']) { $oid = Q-Str $e['id'] }
    $own = QacKeptKey 'extension' $e $oid
    $kept = $s['kept'].ContainsKey($own); $keptNow = $s['keptNow'].ContainsKey($own)
    if ($seen.ContainsKey($k)) { $x = $seen[$k]; $x['places'] += $place; $x['kept'] = $x['kept'] -and $kept; $x['keptNow'] = $x['keptNow'] -and $keptNow; continue }
    $ver = ''; if (Q-True $e['version']) { $ver = Q-Str $e['version'] }
    $seen[$k] = [ordered]@{ name = $name; version = $ver; kind = 'addon'; verdict = $verdict; why = $why; where = $where; off = ($e['enabled'] -is [bool] -and $e['enabled'] -eq $false); key = (QacExtKey $e); places = @($place); kept = $kept; keptNow = $keptNow }
    [void]$items.Add($seen[$k])
  }
  return ,($items.ToArray())
}
function QacNotifyReview($s) {
  $knownPat = [string]$script:KB['notifyKnown']
  $out = New-Object System.Collections.ArrayList
  foreach ($p in (Q-Arr $s['software']['browserProfiles'])) {
    foreach ($h in (Q-Arr $p['notifications'])) {
      if (($h -is [string]) -and $h.Length -gt 0) {
        $own = QacKeptKey 'website' $p $h
        [void]$out.Add([ordered]@{ host = $h; where = (QacWhereLabel $s $p); browser = (QacBrowserShort $p['browser']); known = (Q-Test $knownPat $h 'i'); place = (QacFixPlace $p); kept = $s['kept'].ContainsKey($own); keptNow = $s['keptNow'].ContainsKey($own) })
      }
    }
  }
  return ,($out.ToArray())
}
function QacSearchReview($s) {
  $out = New-Object System.Collections.ArrayList
  foreach ($p in (Q-Arr $s['software']['browserProfiles'])) {
    $host_ = QacBrLc (QacBrOrEmpty $p['searchHost'])
    $name = ''; if (Q-True $p['search']) { $name = Q-Str $p['search'] }
    if ($host_.Length -gt 0) { $ok = QacGoodEngine $host_ } else { $ok = ($name.Length -eq 0) -or (QacEngineName $name) }
    [void]$out.Add([ordered]@{ where = (QacWhereText $s $p); browser = (QacBrowserShort $p['browser']); name = $name; ok = [bool]$ok; key = (QacBrLc ((Q-Str $p['browser']) + '|' + (Q-Str $p['user']) + '|' + (Q-Str $p['profile']))) })
  }
  return ,($out.ToArray())
}

# ---------------------------------------------------------------- network review
$script:KNOWN_DNS = @(
  @('Google', '^(8\.8\.8\.8|8\.8\.4\.4|2001:4860:4860::88(88|44))\z', $true),
  @('Cloudflare', '^(1\.1\.1\.[123]|1\.0\.0\.[123]|2606:4700:4700::(1111|1001|1112|1002|1113|1003))\z', $true),
  @('Quad9', '^(9\.9\.9\.(9|1[0-2])|149\.112\.112\.(112|1[0-2])|2620:fe::(fe|9|(fe:)?1[0-2]))\z', $true),
  @('OpenDNS', '^(208\.67\.(222|220)\.(222|220|123|2)|2620:119:(35|53)::(35|53|123)|2620:0:cc[cd]::2)\z', $true),
  @('AdGuard DNS', '^(94\.140\.1[45]\.(1[456]|140|141)|2a10:50c0::(b?ad)?[12]:ff)\z', $true),
  @('CIRA Canadian Shield', '^(149\.112\.12[12]\.[123]0|2620:10a:80b[bc]::[123]0)\z', $true),
  @('CleanBrowsing', '^(185\.228\.16[89]\.\d+|2a0d:2a00:[12]::[12]?)\z', $true),
  @('NextDNS', '^(45\.90\.(28|30)\.\d+|2a07:a8c[01]:[0-9a-f:]*)\z', $true),
  @('Control D', '^(76\.76\.(2|10)\.\d+|2606:1a40:[01]?:[0-9a-f:]*)\z', $true),
  @('Comodo Secure DNS', '^(8\.26\.56\.(26|10)|8\.20\.247\.[12]0)\z', $false),
  @('Level 3', '^4\.2\.2\.[1-6]\z', $false),
  @('NordVPN', '^103\.86\.(96|99)\.100\z', $false),
  @('Surfshark', '^(162\.252\.172\.57|149\.154\.159\.92|194\.169\.169\.169|2a09:a707:169::)\z', $true)
)
$script:LOCAL_IP = '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|169\.254\.|127\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.|::1\z|fe80:|f[cd][0-9a-f]{2}:)'
$script:LOOPBACK = '^(127\.|0\.0\.0\.0\z|::1?\z|0:0:0:0:0:0:0:[01]\z)'

function QacDnsName($ip) {
  foreach ($d in $script:KNOWN_DNS) { if (QacBrTest $d[1] $ip $d[2]) { return $d[0] } }
  if (QacBrTest $script:LOCAL_IP $ip $true) { return 'the local network' }
  return $null
}
function QacNetworkReview($s) {
  $n = $s['network']
  if (-not (Q-True $n)) { return $null }
  if ($n -isnot [System.Collections.IDictionary]) { $n = [ordered]@{} }
  $active = $null; if (Q-True $n['active']) { $active = Q-Str $n['active'] }
  $wb = $n['wifiBlocked']; if (-not (Q-True $wb)) { $wb = $null }
  $out = [ordered]@{ active = $active; wifi = $null; security = $null; signal = $null; dns = $null; shares = $null; wifiBlocked = $wb }
  $w = $null
  $wr = $n['wifi']
  if ($wr -is [System.Collections.IDictionary]) { $w = $wr; $out['wifi'] = $wr }
  elseif ($wr -is [object[]]) { $w = [ordered]@{}; $out['wifi'] = $wr }
  if ($null -ne $w -and (Q-True $w['security'])) {
    $raw = [regex]::Replace((Q-Str $w['security']), '-', ' ')
    $raw = [regex]::Replace($raw, '\s+', ' ').Trim()
    $t = QacBrLc ($raw + ' ' + (QacBrOrEmpty $w['cipher']))
    if ((QacBrTest '\b(open|none)\b' $t $false) -and -not (QacBrTest 'owe|enhanced' $t $false)) { $level = 'open' }
    elseif (QacBrTest 'wep|shared' $t $false) { $level = 'wep' }
    elseif ((QacBrTest 'tkip' $t $false) -or ((QacBrTest '\bwpa\b' $t $false) -and -not (QacBrTest 'wpa[23]' $t $false)) -or (QacBrTest 'wpa\/wpa2' $t $false)) { $level = 'old' }
    elseif (QacBrTest 'wpa[23]|rsna|owe|enhanced open' $t $false) { $level = 'ok' }
    else { $level = 'unknown' }
    switch -CaseSensitive ($level) {
      'open' { $value = 'No password (an open network)'; $status = 'fail' }
      'wep' { $value = 'WEP, an old type that is easy to break'; $status = 'fail' }
      'old' { $tk = ''; if (QacBrTest 'tkip' $t $false) { $tk = ' with TKIP' }; $value = $raw + $tk + ', an older, weaker type'; $status = 'warn' }
      'ok' { $value = $raw; $status = 'pass' }
      default { $value = $raw; $status = 'unknown' }
    }
    $out['security'] = [ordered]@{ level = $level; raw = $raw; value = $value; status = $status }
  }
  if ($null -ne $w) {
    $rssi = Q-Num $w['rssi']
    $pct = Q-Num $w['signal']
    if ($null -eq $pct -and $null -ne $rssi) { $pct = [math]::Min(100.0, [math]::Max(0.0, 2 * ($rssi + 100))) }
    $level = $null
    if ($null -ne $rssi) {
      if ($rssi -ge -67) { $level = 'strong' } elseif ($rssi -ge -75) { $level = 'fair' } else { $level = 'weak' }
    } elseif ($null -ne $pct) {
      if ($pct -ge 60) { $level = 'strong' } elseif ($pct -ge 40) { $level = 'fair' } else { $level = 'weak' }
    }
    if ($null -ne $level) {
      if ($null -ne $pct) { $amount = (Q-NumStr $pct) + '%' } else { $amount = (Q-NumStr $rssi) + ' dBm' }
      switch -CaseSensitive ($level) {
        'strong' { $st = 'pass'; $lab = 'Strong' }
        'fair' { $st = 'info'; $lab = 'Fair' }
        default { $st = 'warn'; $lab = 'Weak: can make the internet slow or drop out' }
      }
      $out['signal'] = [ordered]@{ level = $level; amount = $amount; status = $st; value = $lab + ' (' + $amount + ')' }
    }
  }
  $dnsIn = $n['dns']
  if ($dnsIn -is [System.Collections.IDictionary] -or $dnsIn -is [object[]]) {
    if ($dnsIn -is [object[]]) { $dnsIn = [ordered]@{} }
    $man = New-Object System.Collections.ArrayList
    foreach ($x in (Q-Arr $dnsIn['manual'])) {
      $t = (QacBrString $x).Trim()
      if ($t.Length -gt 0 -and -not (QacBrTest '^(::1|127\.0\.0\.1)\z' $t $false)) { [void]$man.Add($t) }
    }
    $manual = Q-Uniq $man.ToArray()
    $sv = New-Object System.Collections.ArrayList
    foreach ($x in (Q-Arr $dnsIn['servers'])) { [void]$sv.Add((QacBrString $x)) }
    $servers = Q-Uniq $sv.ToArray()
    $odd = New-Object System.Collections.ArrayList
    $known = New-Object System.Collections.ArrayList
    foreach ($ip in $manual) { if (Q-True (QacDnsName $ip)) { [void]$known.Add($ip) } else { [void]$odd.Add($ip) } }
    $out['dns'] = [ordered]@{ servers = $servers; manual = $manual; odd = $odd.ToArray(); known = $known.ToArray() }
  }
  if (-not (Q-True $s['isMac']) -and ($n['shares'] -is [object[]])) {
    $list = New-Object System.Collections.ArrayList
    $risky = New-Object System.Collections.ArrayList
    foreach ($x in $n['shares']) {
      if (($x -is [System.Collections.IDictionary]) -and (Q-True $x['name'])) {
        $item = [ordered]@{ name = (Q-Str $x['name']); path = (QacBrOrEmpty $x['path']) }
        [void]$list.Add($item)
        if ((QacBrTest '^[a-z]:\\?\z' $item['path']) -or (QacBrTest '^[a-z]:\\users\\?\z' $item['path'])) { [void]$risky.Add($item) }
      }
    }
    $out['shares'] = [ordered]@{ list = $list.ToArray(); risky = $risky.ToArray() }
  }
  return $out
}
function QacRedirectReview($s) {
  $net = $s['network']
  if (-not (Q-True $net)) { return $null }
  if ($net -isnot [System.Collections.IDictionary]) { $net = [ordered]@{} }
  $px = Q-Obj $net['proxy']
  $h = Q-Obj $net['hosts']
  $entries = New-Object System.Collections.ArrayList
  foreach ($e in (Q-Arr $h['entries'])) { if (($e -is [System.Collections.IDictionary]) -and (Q-True $e['host'])) { [void]$entries.Add($e) } }
  $redirects = New-Object System.Collections.ArrayList
  $local = 0.0
  foreach ($e in $entries) {
    $ip = (QacBrOrEmpty $e['ip']).Trim()
    if (QacBrTest $script:LOOPBACK $ip $false) { continue }
    if (QacBrTest $script:LOCAL_IP $ip $true) { $local += 1 } else { [void]$redirects.Add($e) }
  }
  $total = Q-Num $h['total']
  if ($null -eq $total) { $total = [double]$entries.Count }
  # A value of only spaces is no value (as engine.js redirectReview).
  $pxVal = { param($v) if ($v -is [string]) { return ($v -replace '^[ \t\r\n]+|[ \t\r\n]+$', '') } elseif (Q-True $v) { return (Q-Str $v) } else { return '' } }
  $pxServer = & $pxVal $px['server']
  $pxPac = & $pxVal $px['autoConfigUrl']
  # Switched on without an address (what a removed program can leave): nothing is sent anywhere else.
  $proxy = $null
  if ($px['enabled'] -is [bool] -and $px['enabled'] -and $pxServer -ne '') { $proxy = $pxServer } elseif ($pxPac -ne '') { $proxy = $pxPac }
  $known = ($null -ne $px['enabled']) -or ($null -ne $px['autoConfigUrl']) -or ($null -ne $h['total']) -or ($entries.Count -gt 0)
  return [ordered]@{ proxy = $proxy; known = [bool]$known; redirects = $redirects.ToArray(); local = $local; blocked = [math]::Max(0.0, $total - $redirects.Count - $local) }
}

# ---------------------------------------------------------------- browser status and review
function QacBrowserName($n) {
  $s = QacBrLc $n
  if ($s.Contains('safari')) { return 'Safari' }
  if ($s.Contains('chrome')) { return 'Google Chrome' }
  if ($s.Contains('edge')) { return 'Microsoft Edge' }
  if ($s.Contains('firefox')) { return 'Mozilla Firefox' }
  if ($s.Contains('brave')) { return 'Brave' }
  if ($s.Contains('opera')) { return 'Opera' }
  if ($s.Contains('vivaldi')) { return 'Vivaldi' }
  return $n
}
function QacShortBrowser($n) { return [regex]::Replace((Q-Str $n), '^(Google|Microsoft|Mozilla) ', '') }
function QacIsFirefoxEsr($b) {
  if ((QacBrLc $b['channel']) -ceq 'esr') { return $true }
  $v = QacBrOrEmpty $b['version']
  if (Q-Test 'esr' $v 'i') { return $true }
  $p = $v.Split('.')
  $n = [double]::NaN
  if ($p.Count -gt 1) { $n = QacBrParseInt $p[1] }
  if ([double]::IsNaN($n)) { $n = 0 }
  return $n -gt 0
}
function QacBrowserStatus($s, $b, $ref, $os) {
  $name = QacBrowserName $b['name']
  $version = QacBrOrEmpty $b['version']
  $major = QacBrParseInt $version
  $short = QacShortBrowser $name
  $out = [ordered]@{ name = $name; short = $short; version = $version; state = 'ok'; note = '' }
  if ($name -ceq 'Safari') {
    # Its fixes can end before those of macOS itself (KB safari).
    $rel = QacMacRel $os['key']
    if ((Q-Str $os['support']['state']) -ceq 'no' -or ($null -ne $rel -and (Q-True $rel['safari']) -and (Q-Ms $ref) -gt (Q-Ms (Q-EndOf $rel['safari'])))) { $out['state'] = 'frozen'; $out['note'] = 'no longer updated on ' + (Q-Str $os['short']) }
    return $out
  }
  $isMac = Q-True $s['isMac']
  if ($isMac) { $plat = 'macos' } else { $plat = 'windows' }
  $limits = $null
  if ($null -ne $name) {
    $limits = $script:KB['browserLimits'][$plat][$name]
    if (-not (Q-True $limits)) {
      if ((Q-IndexOf $script:KB['chromiumBrowsers'] $name) -ge 0) { $limits = $script:KB['browserLimits'][$plat]['Google Chrome'] } else { $limits = $null }
    }
  }
  if ($isMac) { $osv = QacMacKey $s['os']['version'] } else { $osv = Q-Num $s['os']['build'] }
  $lim = $null
  if ($null -ne $limits -and $null -ne $osv) {
    foreach ($row in $limits) {
      if ($isMac) { $hit = (Q-CmpVer $osv $row[0]) -le 0 } else { $hit = $osv -le $row[0] }
      if ($hit) { $lim = $row; break }
    }
  }
  if ($null -ne $lim) {
    $extra = $lim[3]
    # One older than the last version for this system can still get that one. (Opera and Vivaldi count their
    # versions in another way than Chrome, whose limits they have.)
    if ($major -lt (QacBrParseInt $lim[1]) -and $name -cne 'Opera' -and $name -cne 'Vivaldi') {
      $out['state'] = 'old'
      $out['note'] = 'update to ' + $short + ' ' + (Q-Str $lim[1]) + ', the last version for this system'
      return $out
    }
    if (($extra -is [System.Collections.IDictionary]) -and (Q-True $extra['esr'])) {
      $until = Q-EndOf $extra['until']
      if ($null -ne $until -and (Q-Ms $ref) -le (Q-Ms $until)) {
        if ($major -ge (QacBrParseInt $extra['esr'])) {
          $out['state'] = 'ok'
          $out['esr'] = $true
          $out['note'] = 'last version for this system; security fixes until about ' + (Q-FmtEnd $extra['until'] $true)
        } else {
          $out['state'] = 'old'
          $out['note'] = 'update to Firefox ' + (Q-Str $extra['esr']) + ' ESR, the last version for this system'
        }
        $out['until'] = $extra['until']
        return $out
      }
      $out['state'] = 'frozen'
      $out['note'] = 'no security fixes for this system since ' + (Q-FmtEnd $extra['until'] $true)
      return $out
    }
    $out['state'] = 'frozen'
    if (Q-True $lim[1]) { $out['note'] = $short + ' ' + (Q-Str $lim[1]) + ' was the last version for ' + (Q-Str $os['short']) + '; no more security fixes' }
    else { $out['note'] = 'not supported on ' + (Q-Str $os['short']) }
    return $out
  }
  $cad = $null
  if ($null -ne $name) { $cad = $script:KB['browserCadence'][$name] }
  if (($cad -is [System.Collections.IDictionary]) -and -not (Q-True $cad['skip']) -and -not [double]::IsNaN($major) -and -not [double]::IsInfinity($major)) {
    $steps = [math]::Max(0.0, [math]::Floor((Q-DaysBetween $ref (Q-EndOf $cad['date'])) / [double]$cad['days']))
    $expected = [double]$cad['version'] + $steps
    $behind = $expected - $major
    if (($name -ceq 'Mozilla Firefox') -and (QacIsFirefoxEsr $b)) {
      $out['esr'] = $true
      $line = $null
      foreach ($x in (Q-Arr $script:KB['firefoxEsr'])) { if ([double]$x[0] -ge $major) { $line = $x; break } }
      if ($null -ne $line -and ([double]$line[0] -gt $major -or (Q-Ms $ref) -gt (Q-Ms (Q-EndOf $line[1])))) { $out['state'] = 'old'; $out['note'] = 'this ESR version gets no more security fixes; update it' }
    } elseif ($behind -gt 3) {
      $out['state'] = 'old'
      $out['note'] = 'about ' + (Q-NumStr $behind) + ' versions behind (current is about ' + (Q-NumStr $expected) + ')'
    }
  }
  return $out
}

$script:BROWSER_IDS = @{ 'Google Chrome' = @('google.chrome', 'google-chrome'); 'Microsoft Edge' = @('microsoft.edge', 'microsoft-edge');
  'Mozilla Firefox' = @('mozilla.firefox', 'mozilla.firefox.esr', 'firefox', 'firefox@esr'); 'Brave' = @('brave.brave', 'brave-browser') }
# A name that a KB unwanted program or a KB.appFlags program to remove has (as engine.js unwantedName).
function QacUnwantedName($n) {
  $t = Q-Str (Q-OrEmpty $n)
  foreach ($d in (Q-Arr $script:KB['pups'])) { if (QacHit $d[1] $t) { return $true } }
  foreach ($d in (Q-Arr $script:KB['appFlags'])) { if ($d[2] -ceq 'remove' -and (QacHit $d[1] $t)) { return $true } }
  return $false
}
# Whether the update list has an old program: its KB pattern below its minimum version, or the same program (as engine.js oldListed).
function QacOldListed($o, $list) {
  $d = $null; foreach ($x in (Q-Arr $script:KB['oldSoftware'])) { if ($x['name'] -ceq $o['name']) { $d = $x; break } }
  foreach ($x in (Q-Arr $list)) {
    if ($null -ne $d -and (QacHit $d['re'] $x['name']) -and -not ((Q-True $d['minVersion']) -and (Q-True $x['version']) -and (Q-CmpVer $x['version'] $d['minVersion']) -ge 0)) { return $true }
    if (QacSameProgram $x ([ordered]@{ name = $o['app'] })) { return $true }
  }
  return $false
}
function QacIsBrowserEntry($b, $x) {
  $n = QacBrLc $x['name']; $full = QacBrLc $b['name']; $short = QacBrLc $b['short']
  $ids = $script:BROWSER_IDS[(Q-Str $b['name'])]
  if ($null -ne $ids -and (Q-IndexOf $ids (QacBrLc $x['id'])) -ge 0) { return $true }
  if ($n -ceq $full -or $n -ceq $short -or $n -ceq ($short + ' browser')) { return $true }
  # After the browser's name only a version, "ESR" or words in brackets (as engine.js BROWSER_TAIL).
  if ($n.StartsWith($full, [StringComparison]::Ordinal)) {
    if ((QacRegex $script:QacBrowserTail '').IsMatch($n.Substring($full.Length))) { return $true }
  }
  return $false
}
$script:QacJsSpace = '[\t\n\v\f\r \u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]'
# JS String.prototype.trim (its white space, not .NET's).
function Q-JsTrim($t) { return Q-Replace (Q-Str $t) ('^' + $script:QacJsSpace + '+|' + $script:QacJsSpace + '+\z') '' }
$script:QacBrowserTail = '^(' + $script:QacJsSpace + '+([0-9][A-Za-z0-9_.-]*|\([^)]*\)|esr))*' + $script:QacJsSpace + '*\z'
function QacBrowserUpdate($b, $list, $nl = $null, $il = $null) {
  # Brave has Chromium's main number in front of its own version (158.1.100.120); Homebrew's list does not (1.101.68.0).
  $bv = (Q-Str $b['version']).Split(' ')[0]; $own = $bv -replace '^[0-9]+\.(?=[0-9]+\.[0-9]+\.[0-9]+\z)', ''
  # As QacIsBrowserEntry, with the browser's names worked out once.
  $full = QacBrLc $b['name']; $short = QacBrLc $b['short']; $ids = $script:BROWSER_IDS[(Q-Str $b['name'])]
  $tail = QacRegex $script:QacBrowserTail ''
  $shortB = $short + ' browser'
  $ix = -1
  foreach ($x in (Q-Arr $list)) {
    $ix++
    if ($null -ne $nl) { $n = $nl[$ix]; $idl = $il[$ix] } else { $n = QacBrLc $x['name']; $idl = QacBrLc $x['id'] }
    $hit = $false
    if ($null -ne $ids) { foreach ($bi in $ids) { if ($bi -ceq $idl) { $hit = $true; break } } }
    if (-not $hit) { $hit = $n -ceq $full -or $n -ceq $short -or $n -ceq $shortB -or ($n.StartsWith($full, [StringComparison]::Ordinal) -and $tail.IsMatch($n.Substring($full.Length))) }
    if ($hit -and (Q-True $x['available']) -and (QacBrTest '^\d' $x['available'] $false) -and ((Q-CmpVer $x['available'] $(if ($idl -ceq 'brave-browser') { $own } else { $bv })) -gt 0)) { return $x }
  }
  return $null
}
function QacBrowserReview($s, $ref, $os) {
  $s2 = [ordered]@{}
  foreach ($k in $s.Keys) { $s2[$k] = $s[$k] }
  $s2['ignored'] = [object[]]@()
  $au = QacAppUpdateReview $s2
  $res = New-Object System.Collections.ArrayList
  # The update list's lower-cased names and ids, worked out once for all browsers.
  $lcN = $null; $lcI = $null
  if ($null -ne $au -and ($au['checked'] -eq $true)) {
    $lcN = New-Object System.Collections.ArrayList; $lcI = New-Object System.Collections.ArrayList
    foreach ($x in (Q-Arr $au['list'])) { [void]$lcN.Add((QacBrLc $x['name'])); [void]$lcI.Add((QacBrLc $x['id'])) }
    $lcN = $lcN.ToArray(); $lcI = $lcI.ToArray()
  }
  foreach ($b in (Q-Arr $s['software']['browsers'])) {
    $out = QacBrowserStatus $s $b $ref $os
    $up = $null
    if (($out['state'] -ceq 'ok') -and $null -ne $au -and ($au['checked'] -eq $true)) { $up = QacBrowserUpdate $out $au['list'] $lcN $lcI }
    if ($null -ne $up) { $out['state'] = 'update'; $out['note'] = 'version ' + (Q-Str $up['available']) + ' is ready to install' }
    # A browser the person chose to leave as it is: ignored, with the state it would have.
    if ($out['state'] -cne 'ok') {
      foreach ($i in (Q-Arr $s['ignored'])) { if (QacIsBrowserEntry $out $i) { $out['ignored'] = $true; break } }
    }
    [void]$res.Add($out)
  }
  return ,($res.ToArray())
}

# ================================================================ checks
# ---------------------------------------------------------------- checks (port of engine.js checks/score/adminReview)
# Needs core.ps1 and the other parts (os.ps1, apps.ps1, browsers.ps1). Only functions and constants here.

$script:QacAREAS = [object[]]@(
  ,@('system', 'System & updates')
  ,@('security', 'Protection')
  ,@('access', 'Accounts & remote access')
  ,@('network', 'Network & Wi-Fi')
  ,@('software', 'Apps & browsers')
  ,@('health', 'Hardware health')
  ,@('backup', 'Backups')
)
$script:AREAS = $script:QacAREAS
$script:QacWEIGHTS = @{ 'os-support' = 5.0; 'antivirus' = 4.0; 'disk-health' = 4.0; 'firewall' = 3.0; 'updates-auto' = 3.0; 'updates-recent' = 3.0; 'backup' = 3.0; 'browsers' = 3.0;
  'gatekeeper' = 3.0; 'sip' = 3.0; 'web-redirect' = 3.0; 'updates-pending' = 2.0; 'uac' = 2.0; 'smb1' = 2.0; 'auto-login' = 2.0; 'disk-space' = 2.0;
  'remote-tools' = 3.0; 'browser-notifications' = 2.0; 'defender-extras' = 2.0; 'smartscreen' = 2.0 }
$script:WEIGHTS = $script:QacWEIGHTS
# Optional extras: shown, with what to do, but never counted in the score either way.
$script:QacUNSCORED = @{ encryption = $true }
$script:QacCAPS = @{
  'os-support' = @{ 'no' = @(35.0); 'esu' = @(69.0); 'ending' = @(84.0) }
  'antivirus' = @{ 'fail' = @(39.0, 'there is no working virus protection'); 'warn' = @(64.0, 'virus protection is out of date') }
  'firewall' = @{ 'fail' = @(59.0) }
  'disk-health' = @{ 'fail' = @(39.0, 'a drive is failing'); 'warn' = @(69.0, 'a drive is showing signs of trouble') }
  'updates-auto' = @{ 'fail' = @(59.0, 'automatic updates are turned off') }
  'updates-recent' = @{ 'fail' = @(59.0, 'no system updates have been installed for months') }
  'backup' = @{ 'fail' = @(74.0, 'no backup was found') }
  'uac' = @{ 'fail' = @(59.0, 'a Windows safety prompt (User Account Control) is off') }
  'gatekeeper' = @{ 'fail' = @(59.0, 'the Mac''s app safety check is off') }
  'sip' = @{ 'fail' = @(59.0, 'the Mac''s system protection is off') }
  'auto-login' = @{ 'fail' = @(64.0, 'the sign-in password is stored where others can read it') }
  'browsers' = @{ 'fail' = @(64.0, 'the web browser is out of date') }
  'web-redirect' = @{ 'warn' = @(64.0, 'internet traffic is being sent somewhere else') }
  'disk-space' = @{ 'fail' = @(69.0, 'the drive is almost full') }
  'smb1' = @{ 'fail' = @(74.0, 'an old, unsafe kind of file sharing is on') }
}
$script:CAPS = $script:QacCAPS
$script:UNUSED_DAYS = 182.0

# ---- small helpers
function QacIsTrue($x) { return (($x -is [bool]) -and $x) }          # x === true
function QacIsFalse($x) { return (($x -is [bool]) -and (-not $x)) }  # x === false
function QacNotFalse($x) { return (-not (($x -is [bool]) -and (-not $x))) }  # x !== false
function QacOr($a, $b) { if (Q-True $a) { return $a } return $b }    # a || b
# Same object (JS ===) for lists of dictionaries.
function QacSame($a, $b) { return [object]::ReferenceEquals($a, $b) }
function QacContainsRef($list, $item) { foreach ($x in $list) { if ([object]::ReferenceEquals($x, $item)) { return $true } } return $false }
function QacClone($s) { $o = [ordered]@{}; foreach ($k in @($s.Keys)) { $o[[string]$k] = $s[$k] }; return $o }

# JS offlineCode(tok): an error code that means the internet could not be reached.
function QacOfflineCode([string]$tok) {
  $n = 0L
  if ($tok -match '^(?i)0x') { $n = [Convert]::ToInt64($tok.Substring(2), 16) }
  else {
    $v = [double]::Parse($tok, $script:Inv)
    $m = [math]::Pow(2, 32)
    $n = [int64](($v % $m + $m) % $m)
  }
  $h = $n.ToString('x')
  return [regex]::IsMatch($h, '^(8024402c|80072ee7|80072efd|80072ee2|80072efe|80240438|8024401b|8024401c|8024402f)$')
}

# JS plainAs: the check's words for the people using the computer, when they differ from the value.
function QacPlainAs($out, [string]$text) { $k = $out[$out.Count - 1]; if ($text -cne [string]$k['value']) { $k['plain'] = $text } }
function QacAdd($out, [string]$id, [string]$area, [string]$title, [string]$status, $value, $note = $null) {
  $v = ''; if (Q-True $value) { $v = $value }
  $n = ''; if (Q-True $note) { $n = $note }
  [void]$out.Add([ordered]@{ id = $id; area = $area; title = $title; status = $status; value = $v; note = $n })
}

# ---- administrator accounts
function QacAdminLabel($r) {
  $b = ''; if ($r['builtin']) { $b = 'built-in, ' }
  return ($r['name'] + ' (' + $b + $r['text'] + ')')
}

# One drive's health: its status and words. $name: '' for the drive Windows is on.
function QacDriveState($health, $wearPct, [bool]$warns, [string]$name) {
  $h = Q-Str (QacOr $health '')
  $wear = Q-Num $wearPct
  $pre = ''; if ($name -ne '') { $pre = $name + ': ' }
  if ($warns) { if ($name -eq '') { $name = 'Drive' }; return @('fail', ($name + ' is warning that it may fail')) }
  if (Q-Test 'unhealthy|pred ?fail|bad' $h 'i') { return @('fail', ($pre + $h)) }
  if ($null -ne $wear -and $wear -ge 90) { return @('warn', ($pre + 'Worn (' + (Q-Str $wear) + '% of rated life used)')) }
  if (Q-Test 'warning|degraded' $h 'i') { return @('warn', ($pre + $h)) }
  if (Q-Test 'healthy|^ok$' $h 'i') { $w = ''; if ($null -ne $wear) { $w = ' (' + (Q-Str $wear) + '% wear)' }; return @('pass', ('Healthy' + $w)) }
  return @('unknown', 'Unknown')
}

function QacAdminReview($s, $ref) {
  $since = Q-Date (Q-Obj $s['security'])['loginHistorySince']
  $isMac = Q-True $s['isMac']
  $list = New-Object System.Collections.ArrayList
  foreach ($a in (Q-Arr $s['accounts'])) {
    if (-not ((Q-True $a['admin']) -and (QacNotFalse $a['enabled']))) { continue }
    $lastLogon = Q-Date $a['lastLogon']
    $profUsed = Q-Date $a['profileLastUsed']
    $last = $null
    foreach ($d in @($lastLogon, $profUsed)) {
      if ($null -ne $d) { if ($null -eq $last -or (Q-Ms $d) -gt (Q-Ms $last)) { $last = $d } }
    }
    $created = Q-Date $a['created']
    # Older checks did not save when an account was made: for one never used, when its password was set.
    if ($null -eq $created -and $null -eq $last -and -not (Q-True $a['builtin'])) { $created = Q-Date $a['passwordLastSet'] }
    $r = [ordered]@{ name = (Q-Str $a['name']); builtin = [bool](Q-True $a['builtin']); last = $last; state = 'unknown'; text = 'last use not recorded' }
    if ($null -ne $last) {
      $days = Q-DaysBetween $ref $last
      if ($days -gt $script:UNUSED_DAYS) { $r['state'] = 'old' } else { $r['state'] = 'used' }
      if ($days -lt 1) { $r['text'] = 'used today' } else { $r['text'] = 'last used ' + (Q-FmtDay $last) }
    } elseif ((Q-Has $a 'lastLogon') -and $null -eq $a['lastLogon'] -and $isMac) {
      # The Mac's login records only go back so far.
      if ($null -ne $since) {
        $r['text'] = 'no sign-in since ' + (Q-FmtDay $since)
        if ((Q-DaysBetween $ref $since) -gt $script:UNUSED_DAYS) { $r['state'] = 'old' }
      }
    } elseif ((Q-Has $a 'lastLogon') -and $null -eq $a['lastLogon']) {
      $r['state'] = 'old'
      $r['text'] = 'never signed in'
    }
    # Made recently: not "unused" yet.
    if ($r['state'] -ceq 'old' -and $null -ne $created -and (Q-DaysBetween $ref $created) -le $script:UNUSED_DAYS) {
      $r['state'] = 'new'
      $r['text'] = 'new account'
    }
    [void]$list.Add($r)
  }
  $listA = $list.ToArray()
  $active = New-Object System.Collections.ArrayList
  foreach ($r in $listA) { if ($r['state'] -ceq 'used' -or $r['state'] -ceq 'new') { [void]$active.Add($r) } }
  $kept = $null
  if ($active.Count -eq 0) {
    $olds = New-Object System.Collections.ArrayList
    foreach ($r in $listA) { if ($r['state'] -ceq 'old') { [void]$olds.Add($r) } }
    if ($olds.Count -gt 0 -and $olds.Count -eq $listA.Count) {
      $sorted = Q-Sort ($olds.ToArray()) {
        param($x, $y)
        $yl = 0.0; if ($null -ne $y['last']) { $yl = Q-Ms $y['last'] }
        $xl = 0.0; if ($null -ne $x['last']) { $xl = Q-Ms $x['last'] }
        $d = $yl - $xl
        if ($d -ne 0) { return $d }
        return ([double][int]$x['builtin']) - ([double][int]$y['builtin'])
      }
      $kept = $sorted[0]
    }
  }
  $unused = New-Object System.Collections.ArrayList
  foreach ($r in $listA) { if ($r['state'] -ceq 'old' -and -not (QacSame $r $kept)) { [void]$unused.Add($r) } }
  return [ordered]@{ list = $listA; active = $active.ToArray(); kept = $kept; unused = $unused.ToArray() }
}

function QacIsUnwanted($x) { return ($x['kind'] -ceq 'pup') -or ($x['kind'] -ceq 'flag' -and $x['verdict'] -ceq 'remove') }
function QacIsUnusual($x) { return ($x['kind'] -ceq 'unknown') -or ($x['kind'] -ceq 'flag' -and $x['verdict'] -ceq 'ask') }

# found(list, without) from the program rows of checks().
function QacFoundText($s, $list, $without) {
  if ($list.Count -gt 0) {
    $names = New-Object System.Collections.ArrayList
    foreach ($x in $list) { [void]$names.Add($x['name']) }
    return (Q-JoinList ($names.ToArray()))
  }
  $left = New-Object System.Collections.ArrayList
  foreach ($x in $without) {
    if ((QacIsIgnored $s $x) -or (QacIsIgnored $s ([ordered]@{ name = $x['app'] }))) { [void]$left.Add($x) }
  }
  if ($left.Count -gt 0) {
    $names = New-Object System.Collections.ArrayList
    foreach ($x in $left) { [void]$names.Add($x['name']) }
    return (QacByChoice (Q-JoinList ($names.ToArray())))
  }
  return 'None found'
}

function QacChecks($s, $ref) {
  $out = New-Object System.Collections.ArrayList
  $os = QacOsInfo $s $ref
  $sec = Q-Obj $s['security']
  $mac = [bool](Q-True $s['isMac'])
  $device = Q-Obj $s['device']
  $sosv = Q-Obj $s['os']
  $sw = Q-Obj $s['software']
  # Windows gave the check no answer (what it saved is null or missing): not known, neither good nor bad.
  $noAnswer = 'Not checked: Windows did not answer'

  # System & updates
  $support = Q-Obj $os['support']
  $st0 = $support['state']
  $status0 = 'unknown'
  if ($st0 -ceq 'yes') { $status0 = 'pass' } elseif ($st0 -ceq 'ending') { $status0 = 'warn' } elseif ($st0 -ceq 'esu') { $status0 = 'warn' } elseif ($st0 -ceq 'no') { $status0 = 'fail' }
  QacAdd $out 'os-support' 'system' 'System still gets security fixes' $status0 ((Q-Str $os['label']) + ': ' + (QacSupportText $os))
  $rel = $os['rel']
  # A Windows with a newer release of the same product (Windows 11 24H2 beside 26H2): the release is named.
  $upR = Q-Obj $os['upgrade']
  $newerRelease = (-not $mac) -and (Q-True $rel) -and (Q-True $upR['known']) -and -not (Q-True $upR['elig']) -and -not (Q-True $upR['atNewest'])
  $sysName = $null
  if ($newerRelease) { $sysName = (Q-Str $rel['product']) + ' ' + (Q-Str $rel['version']) }
  elseif ((Q-True $rel) -and (Q-True $rel['product'])) { $sysName = $rel['product'] } elseif (Q-True $os['short']) { $sysName = $os['short'] } else { $sysName = $os['label'] }
  $last0 = $out[$out.Count - 1]
  $last0['level'] = $st0
  if ($st0 -ceq 'no') { $last0['hold'] = (Q-Str $sysName) + ' no longer gets security fixes' }
  elseif ($st0 -ceq 'esu') { $last0['hold'] = (Q-Str $sysName) + ' only gets extended security fixes, until ' + (Q-Str $support['esuText']) }
  elseif ($st0 -ceq 'ending') {
    $on = 'in '; if (Q-Test ',' $support['text']) { $on = 'on ' }
    $last0['hold'] = (Q-Str $sysName) + ' stops getting security fixes ' + $on + (Q-Str $support['text'])
  }
  else { $last0['hold'] = '' }
  # The QAC apps head and advise each kind of problem in its own words (KB qacProblems/qacActions "id/variant").
  $up0 = Q-Obj $os['upgrade']
  if ($st0 -ceq 'esu') { $last0['variant'] = 'esu' }
  # It can still sign up for the extended security fixes.
  elseif (Q-True $support['esuAvailable']) { $last0['variant'] = 'enroll' }
  # A Mac whose newest macOS (as Apple supports it) gets no security fixes either, or soon will not, cannot "move to a version that does".
  elseif ($mac -and ($st0 -ceq 'no' -or $st0 -ceq 'ending') -and (Q-True $up0['known']) -and ((Q-True $up0['atNewest']) -or ((Q-Obj $up0['targetSupport'])['state'] -ceq 'no'))) { $last0['variant'] = 'last' }
  $osLast = ($st0 -ceq 'no' -and $last0['variant'] -ceq 'last')
  # Programs and apps: the check could read the list of installed programs (an empty list, or the
  # collector's error for that part, means it could not).
  $appsRead = (Q-Arr $sw['apps']).Count -gt 0
  if ($appsRead) { foreach ($er in (Q-Arr $s['errors'])) { if (Q-Test '^(installed programs|apps|applications)\b' (QacBrString $er) 'i') { $appsRead = $false; break } } }
  # A program found only in what starts with the computer (not installed): said so, with advice that fits.
  $leftNote = {
    param($x)
    if ($appsRead -and (Q-True $x['leftover'])) { $wh = 'computer'; if ($mac) { $wh = 'Mac' }; return ' (not installed, but part of it starts with the ' + $wh + ')' }
    return ''
  }
  $leftWords = {
    param($list)
    if (-not $appsRead) { return }
    $every = $true; $some = $false
    foreach ($x in $list) { if (Q-True $x['leftover']) { $some = $true } else { $every = $false } }
    if ($every) { $out[$out.Count - 1]['words'] = 'leftover' } elseif ($some) { $out[$out.Count - 1]['words'] = 'mixed-leftover' }
  }

  $osTitle = 'Newest system this computer can run'
  if ($mac) {
    $up = Q-Obj $os['upgrade']
    if (-not (Q-True $up['known'])) { QacAdd $out 'os-latest' 'system' $osTitle 'unknown' ('Model ' + (Q-Str (QacOr $device['modelId'] '?')) + ' is not in this app''s list') }
    # Past the newest Apple supports on this model: installed with a patcher.
    # An Apple silicon Mac on a macOS newer than this app knows: not one installed with a patcher.
    elseif ((QacIsAppleSilicon $s) -and (Q-True $os['key']) -and (Q-CmpVer $os['key'] $script:KB['macCurrent']) -gt 0) { QacAdd $out 'os-latest' 'system' $osTitle 'pass' ('Yes: it runs ' + (Q-Str $os['label']) + ' (newer than this app knows)') }
    elseif ((Q-True $up['atNewest']) -and (Q-CmpVer $os['key'] $up['target']) -gt 0) { QacAdd $out 'os-latest' 'system' $osTitle 'pass' ('Yes: it runs ' + (Q-Str $os['label']) + ', newer than Apple supports on this Mac') }
    elseif (Q-True $up['atNewest']) { QacAdd $out 'os-latest' 'system' $osTitle 'pass' ('Yes: ' + (Q-Str $up['targetName']) + ' is the newest for this Mac') }
    # A newer macOS that gets no security fixes either is no fix (os-support says to plan to replace
    # the Mac), so it is a note, not something to do.
    elseif ((Q-Obj $up['targetSupport'])['state'] -ceq 'no') { QacAdd $out 'os-latest' 'system' $osTitle 'info' ('Can upgrade to ' + (Q-Str $up['targetName']) + ' (it no longer gets security fixes either)') }
    # As on Windows: while this macOS still gets security fixes, a newer one is a note, not something to do.
    else { $stt = 'warn'; if ($st0 -ceq 'yes') { $stt = 'info' }; QacAdd $out 'os-latest' 'system' $osTitle $stt ('Can upgrade to ' + (Q-Str $up['targetName'])) }
  } elseif (Q-True (Q-Obj $os['upgrade'])['known']) {
    $up = Q-Obj $os['upgrade']
    if (Q-True $up['elig']) {
      $v = $up['elig']['verdict']
      # As on a Mac: a Windows 10 that still gets security fixes (LTSC) has a note, not something to do.
      $stt = 'warn'; if ($st0 -ceq 'yes') { $stt = 'info' }
      $ltsc = Q-True (Q-Obj $os['edition'])['ltsc']
      if ($v -ceq 'yes') { $free = ' (free)'; if ($ltsc) { $free = '' }; QacAdd $out 'os-latest' 'system' $osTitle $stt ('Windows 11 upgrade available' + $free) }
      elseif ($v -ceq 'fixable') {
        # Leaving legacy BIOS mode needs the drive converted first (or Windows stops starting).
        if ($device['firmwareMode'] -ceq 'Legacy BIOS') { QacAdd $out 'os-latest' 'system' $osTitle $stt 'Windows 11 possible after the drive is converted to the newer startup mode (UEFI)' }
        else { QacAdd $out 'os-latest' 'system' $osTitle $stt ('Windows 11 possible after a settings change: ' + (Q-JoinList $up['elig']['fixable'])) }
        $out[$out.Count - 1]['variant'] = 'fixable'
      }
      elseif ($v -ceq 'no') {
        # Only the security chip not found, on a processor that has one built in: maybe only turned off.
        $onlyTpm = $true; foreach ($b in (Q-Arr $up['elig']['blockers'])) { if ($b -cne $script:TPM_OFF_TEXT) { $onlyTpm = $false } }
        if ($onlyTpm) { QacAdd $out 'os-latest' 'system' $osTitle 'info' ('Windows 11 not possible yet: ' + $script:TPM_OFF_TEXT) }
        else { QacAdd $out 'os-latest' 'system' $osTitle 'info' ('Windows 11 not supported: ' + (Q-JoinList $up['elig']['blockers'])) }
      }
      else { QacAdd $out 'os-latest' 'system' $osTitle 'unknown' 'Windows 11 support unclear' }
      # Moving off LTSC takes Windows setup and a product key of the normal edition.
      if ($ltsc) { $out[$out.Count - 1]['words'] = 'ltsc' }
    } elseif (Q-True $up['atNewest']) { QacAdd $out 'os-latest' 'system' $osTitle 'pass' ('Yes (' + (Q-Str $os['label']) + ')') }
    else {
      $stt = 'warn'; if ($st0 -ceq 'yes') { $stt = 'info' }
      QacAdd $out 'os-latest' 'system' $osTitle $stt ('Newer version available: ' + (Q-Str $up['target']))
    }
  }

  $u = Q-Obj $s['updates']
  if (QacIsTrue $u['scanned']) {
    $n = (Q-Arr $u['pending']).Count
    if ($n -gt 0) { QacAdd $out 'updates-pending' 'system' 'Updates waiting to install' 'warn' ((Q-Plural ([double]$n) 'update') + ' waiting') }
    else { QacAdd $out 'updates-pending' 'system' 'Updates waiting to install' 'pass' 'None' }
  } else {
    $err = ''; if (Q-True $u['scanError']) { $err = Q-Str $u['scanError'] }
    # Only what says the computer was offline: a Mac that is online but whose update server did not
    # answer is told so (the collector's words for that also mention the internet).
    $apple = Q-Test 'could not reach apple|apple did not answer' $err 'i'
    $offline = (-not $apple) -and (Q-Test 'could not be reached|not connected|offline|no internet' $err 'i')
    $codes = [regex]::Matches($err, '0x[0-9a-f]{8}|-214\d{7}', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if (-not $offline -and -not $apple) {
      foreach ($m in $codes) {
        if (QacOfflineCode $m.Value) { $offline = $true; break }
      }
    }
    $who = 'PC'; if ($mac) { $who = 'Mac' }
    if ($offline) { QacAdd $out 'updates-pending' 'system' 'Updates waiting to install' 'unknown' ('Not checked: the ' + $who + ' was not connected to the internet') }
    elseif ($apple) { QacAdd $out 'updates-pending' 'system' 'Updates waiting to install' 'unknown' 'Not checked: Apple''s update server did not answer' }
    else {
      $extra = ''; if ($codes.Count -gt 0 -and -not $mac) { $extra = ' (Windows Update gave an error)' } elseif ($err -ne '') { $extra = ' (' + $err + ')' }
      QacAdd $out 'updates-pending' 'system' 'Updates waiting to install' 'unknown' ('Not checked' + $extra)
    }
  }

  $last = Q-Date $u['lastInstalled']
  if ($null -ne $last) {
    $age = Q-DaysBetween $ref $last
    $when = (Q-FmtDay $last) + (Q-Ago $last $ref)
    # Updates of the system itself: not a driver, Microsoft's monthly removal tool, nor what the collector
    # does not count as one either (.NET, Office, ...; on a Mac Apple's tools for programmers).
    $waiting = $false
    if (QacIsTrue $u['scanned']) {
      foreach ($p in (Q-Arr $u['pending'])) {
        if (-not (QacIsTrue $p['driver']) -and -not (Q-Test 'KB890830|KB5072653|KB5126256|Malicious Software Removal|\.NET|Office|Visual|SQL|Skype|Servicing Stack|Licensing Preparation|for Microsoft (?!Windows)|Command Line Tools' ((Q-Str $p['title']) + ' ' + (Q-Str $p['kb'])))) { $waiting = $true; break }
      }
    }
    # A system that no longer gets updates cannot be brought up to date by updating (os-support says
    # so); one just checked with nothing waiting is up to date, as updates can be months apart.
    # A newer version that still gets fixes can be installed (os-latest says so): then it is this
    # version, not the system, that gets no more updates.
    $upM = Q-Obj $os['upgrade']
    $canMove = $false
    if ((Q-True $upM['known']) -and -not (Q-True $upM['atNewest'])) {
      if ($mac) { $canMove = -not ((Q-Obj $upM['targetSupport'])['state'] -ceq 'no') } else { $canMove = (-not (Q-True $upM['elig'])) -or (Q-True $upM['possible']) }
    }
    $noMore = '; this system no longer gets updates'; if ($canMove) { $noMore = '; this version no longer gets updates' }
    if ($st0 -ceq 'no' -and -not $waiting) { QacAdd $out 'updates-recent' 'system' 'Last system update installed' 'info' ($when + $noMore) }
    else {
      $upToDate = (QacIsTrue $u['scanned']) -and -not $waiting -and ($st0 -ceq 'yes' -or $st0 -ceq 'ending' -or $st0 -ceq 'esu')
      $limit = 45; if ($upToDate) { $limit = 120 }
      $stt = 'fail'; if ($age -le $limit) { $stt = 'pass' } elseif ($age -le 120) { $stt = 'warn' }
      # Extended updates come every month. None for months, and none waiting: the sign-up may have ended (a free
      # one lasts only while the PC stays signed in with the same Microsoft account).
      if ($upToDate -and $st0 -ceq 'esu' -and $age -gt 75 -and -not (Q-True $u['rebootPending'])) {
        QacAdd $out 'updates-recent' 'system' 'Last system update installed' 'warn' ($when + '; no system updates are waiting')
        $out[$out.Count - 1]['words'] = 'esu'
      }
      # Long ago, but the check just asked and nothing is waiting: nothing to open Updates for.
      elseif ($upToDate -and $age -gt 120) { QacAdd $out 'updates-recent' 'system' 'Last system update installed' 'info' ($when + '; no system updates are waiting') }
      else { QacAdd $out 'updates-recent' 'system' 'Last system update installed' $stt $when }
    }
  } else { QacAdd $out 'updates-recent' 'system' 'Last system update installed' 'unknown' 'Unknown' }

  if ($mac) {
    $a = Q-Obj $u['autoUpdate']
    # Nothing read about it is not "On".
    if ($null -eq $a['check'] -and $null -eq $a['installSecurity'] -and $null -eq $a['installConfigData']) { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'unknown' 'Unknown' }
    elseif ((Q-Str $a['check']) -ceq '0') { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'fail' 'Off' }
    elseif ((Q-Str $a['installSecurity']) -ceq '0' -or (Q-Str $a['installConfigData']) -ceq '0') { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'warn' 'Partly on (security updates not installed automatically)' }
    else { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'pass' 'On' }
    $out[$out.Count - 1]['fix'] = QacFixSettings @('updates')
    $sc = ''; if (Q-True $sosv['scripting']) { $sc = Q-Str $sosv['scripting'] }
    if ($sc -ceq 'ok') { QacAdd $out 'mac-parts' 'system' 'Damaged parts of macOS' 'pass' 'None found' }
    elseif ($sc -ceq 'mobiledevice') { QacAdd $out 'mac-parts' 'system' 'Damaged parts of macOS' 'warn' 'The part for iPhones and iPads (MobileDevice) does not match this macOS' }
    elseif ($sc -ceq 'broken') { QacAdd $out 'mac-parts' 'system' 'Damaged parts of macOS' 'warn' 'JavaScript for Automation does not start' }
    # Already on the newest macOS for this Mac: installing it again is the reinstall from Recovery.
    $upg = Q-Obj $os['upgrade']
    if (($sc -ceq 'mobiledevice' -or $sc -ceq 'broken') -and (Q-True $upg['known']) -and (Q-True $upg['atNewest'])) { $out[$out.Count - 1]['variant'] = 'newest' }
  } else {
    $paused = Q-Date $u['pausedUntil']
    # 1: off, 2 and 3: Windows tells about updates (before it downloads, or installs, them), 4: it installs them.
    $levels = @((Q-Str $u['notificationLevel']), (Q-Str $u['policyAUOptions']))
    if ((Q-Str $u['policyNoAutoUpdate']) -ceq '1' -or (Q-Lc $u['serviceStartMode']) -ceq 'disabled' -or $levels -contains '1') { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'fail' 'Turned off' }
    elseif ($null -ne $paused -and (Q-Ms $paused) -gt (Q-Ms $ref)) {
      # Paused: they are on, and come back by themselves on that day (or with Resume updates).
      QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'warn' ('Paused until ' + (Q-FmtDay $paused))
      $out[$out.Count - 1]['variant'] = 'paused'
    }
    elseif ($levels -contains '2' -or $levels -contains '3') {
      QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'warn' 'Windows only tells you about updates; it does not install them'
      $out[$out.Count - 1]['variant'] = 'notify'
    }
    elseif ($null -eq $u['policyNoAutoUpdate'] -and $null -eq $u['serviceStartMode'] -and $null -eq $u['notificationLevel'] -and $null -eq $u['pausedUntil']) { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'unknown' 'Unknown' }
    else { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'pass' 'On' }
    if ($null -ne $u['rebootPending']) {
      # Under a problem heading the bare "Yes" or "No" goes (QacDetail), so the QAC words say what was found.
      if (Q-True $u['rebootPending']) {
        QacAdd $out 'reboot' 'system' 'Restart needed to finish updates' 'warn' 'Yes'
        $out[$out.Count - 1]['plain'] = 'Windows is waiting for a restart to finish installing updates'
      } else { QacAdd $out 'reboot' 'system' 'Restart needed to finish updates' 'pass' 'No' }
    }
    if ($null -ne $sosv['activated']) {
      if (Q-True $sosv['activated']) { QacAdd $out 'activation' 'system' 'Windows activated' 'pass' 'Yes' }
      else {
        QacAdd $out 'activation' 'system' 'Windows activated' 'warn' 'No'
        $out[$out.Count - 1]['plain'] = 'Windows reports that it is not activated'
      }
    }
  }

  # Protection
  if ($mac) {
    $xp = $sec['xprotectVersion']
    $xpd = Q-Date $sec['xprotectUpdated']
    $av = New-Object System.Collections.ArrayList
    foreach ($app in (Q-Arr $sw['apps'])) {
      $n = $app['name']
      $ln = Q-Lc $n
      $hit = $false
      foreach ($k in (Q-Arr $script:KB['macAntivirus'])) { if ($ln.IndexOf([string]$k, [StringComparison]::Ordinal) -ge 0) { $hit = $true; break } }
      # Not an unwanted program (McAfee WebAdvisor, a cleaner): that is under "Programs you may not want".
      if ($hit -and (QacUnwantedName $n)) { $hit = $false }
      if ($hit) { [void]$av.Add($n) }
    }
    $extra = ''; if ($av.Count -gt 0) { $extra = '; also ' + (Q-JoinList ($av.ToArray())) }
    $avTitle = 'Built-in malware protection (XProtect)'
    if (-not (Q-True $xp)) { QacAdd $out 'antivirus' 'security' $avTitle 'unknown' ('Not found' + $extra) }
    elseif ($null -ne $xpd -and (Q-DaysBetween $ref $xpd) -gt 365) {
      QacAdd $out 'antivirus' 'security' $avTitle 'warn' ('Version ' + (Q-Str $xp) + ', last updated ' + (Q-FmtDay $xpd) + $extra)
      # A Mac that no macOS with security fixes can run: XProtect is no longer updated for it (os-support's limit counts that).
      if ($osLast) { $out[$out.Count - 1]['variant'] = 'last'; $out[$out.Count - 1]['nocap'] = $true }
    }
    else {
      $upd = ''; if ($null -ne $xpd) { $upd = ', updated ' + (Q-FmtDay $xpd) }
      QacAdd $out 'antivirus' 'security' $avTitle 'pass' ('Version ' + (Q-Str $xp) + $upd + $extra)
    }
    if ($null -ne $sec['gatekeeper']) {
      if (Q-True $sec['gatekeeper']) { QacAdd $out 'gatekeeper' 'security' 'App safety check (Gatekeeper)' 'pass' 'On' } else { QacAdd $out 'gatekeeper' 'security' 'App safety check (Gatekeeper)' 'fail' 'Off' }
      $out[$out.Count - 1]['fix'] = QacFixSettings @('gatekeeper')
    }
    # sipStatus is what macOS said (csrutil status). "Custom Configuration" means parts of it are
    # turned off, also when it starts "enabled"; anything else unexpected is not shown as it is.
    $sipText = Q-Str (QacOr $sec['sipStatus'] '')
    if ((Q-Test 'custom configuration' $sipText 'i') -and -not (QacIsFalse $sec['sip'])) { QacAdd $out 'sip' 'security' 'System Integrity Protection' 'warn' 'Partly turned off' }
    elseif ($null -ne $sec['sip']) {
      if (Q-True $sec['sip']) { QacAdd $out 'sip' 'security' 'System Integrity Protection' 'pass' 'On' } else { QacAdd $out 'sip' 'security' 'System Integrity Protection' 'fail' 'Off' }
    } elseif ($sipText -ne '') { QacAdd $out 'sip' 'security' 'System Integrity Protection' 'unknown' 'Unknown' }
  } else {
    # Virus protection that is itself an unwanted program (a fake antivirus) is not counted.
    $fakeL = New-Object System.Collections.ArrayList; $avsL = New-Object System.Collections.ArrayList
    foreach ($a in (Q-Arr $sec['antivirus'])) { if (QacUnwantedName $a['name']) { [void]$fakeL.Add($a) } else { [void]$avsL.Add($a) } }
    $avs = $avsL.ToArray()
    $def = Q-Obj $sec['defender']
    $good = New-Object System.Collections.ArrayList
    $stale = New-Object System.Collections.ArrayList
    $off = New-Object System.Collections.ArrayList
    foreach ($a in $avs) {
      if ((Q-True $a['enabled']) -and (Q-True $a['upToDate'])) { [void]$good.Add($a) }
      if ((Q-True $a['enabled']) -and -not (Q-True $a['upToDate'])) { [void]$stale.Add($a) }
      if (-not (Q-True $a['enabled']) -and -not (Q-Test 'defender' $a['name'] 'i')) { [void]$off.Add($a) }
    }
    $offText = ''
    if ($off.Count -gt 0) {
      $nm = New-Object System.Collections.ArrayList
      foreach ($a in $off) { [void]$nm.Add($a['name']) }
      $offText = ' (also installed but off/expired: ' + (Q-JoinList ($nm.ToArray())) + ')'
    }
    if ($fakeL.Count -gt 0) {
      $nm = New-Object System.Collections.ArrayList
      foreach ($a in $fakeL) { [void]$nm.Add($a['name']) }
      $offText += '; ' + (Q-JoinList ($nm.ToArray())) + ' is not counted: it is a program you may not want'
    }
    # Defender's own report counts too: Security Center can list it as off or not at all.
    $defOn = (Q-True $def['antivirusEnabled']) -and (Q-True $def['realtime'])
    $age = Q-Num $def['signatureAgeDays']
    $goodAllDef = $true; foreach ($a in $good) { if (-not (Q-Test 'defender' $a['name'] 'i')) { $goodAllDef = $false } }
    $staleAllDef = $true; foreach ($a in $stale) { if (-not (Q-Test 'defender' $a['name'] 'i')) { $staleAllDef = $false } }
    $oldList = $false
    $pass = $null
    $stt = ''
    $val = ''
    if ($good.Count -gt 0) {
      if ($goodAllDef -and $null -ne $age -and $age -gt 7) { $oldList = $true }
      else {
        $nm = New-Object System.Collections.ArrayList
        foreach ($a in $good) { if ($a['name'] -ceq 'Windows Defender') { [void]$nm.Add('Microsoft Defender') } else { [void]$nm.Add($a['name']) } }
        $stt = 'pass'; $val = (Q-JoinList ($nm.ToArray())) + ' (on, up to date)' + $offText
      }
    } elseif ($stale.Count -gt 0 -and $staleAllDef) { $oldList = $true }
    elseif ($stale.Count -gt 0) {
      $nm = New-Object System.Collections.ArrayList
      foreach ($a in $stale) { [void]$nm.Add($a['name']) }
      $stt = 'warn'; $val = (Q-JoinList ($nm.ToArray())) + ' is on but out of date' + $offText
    }
    elseif ($defOn -and $null -ne $age -and $age -gt 7) { $oldList = $true }
    elseif ($defOn) { $stt = 'pass'; $val = 'Microsoft Defender (on)' + $offText }
    elseif ((Q-Arr $sec['antivirus']).Count -eq 0 -and $null -eq $def['antivirusEnabled']) { $stt = 'unknown'; $val = 'Could not read antivirus status' }
    else { $stt = 'fail'; $val = 'No active antivirus' + $offText }
    if ($oldList) {
      $ageText = 'its virus list is out of date'
      if ($null -ne $age -and $age -gt 1 -and $age -lt 65535) { $ageText = 'its virus list is ' + (Q-Str $age) + ' days old' }
      QacAdd $out 'antivirus' 'security' 'Antivirus' 'warn' ('Microsoft Defender is on, but ' + $ageText + $offText)
      $out[$out.Count - 1]['defender'] = $true
      $out[$out.Count - 1]['variant'] = 'defender'
      $out[$out.Count - 1]['fix'] = QacFixSettings @('signatures')
    } else {
      QacAdd $out 'antivirus' 'security' 'Antivirus' $stt $val
      # Microsoft Defender is there, and off.
      if ($stt -ceq 'fail' -and $def['antivirusEnabled'] -is [bool]) { $out[$out.Count - 1]['fix'] = QacFixSettings @('defender') }
    }
    # Microsoft Defender's extra protection, when it is the virus protection in use (another one,
    # when on, has its own settings): tamper protection, and blocking unwanted apps (as engine.js).
    $third = $false
    foreach ($a in (@($good) + @($stale))) { if (-not (Q-Test 'defender' $a['name'] 'i')) { $third = $true } }
    if (-not $third -and ($defOn -or $good.Count -gt 0 -or $stale.Count -gt 0)) {
      $offX = New-Object System.Collections.ArrayList
      $offIds = New-Object System.Collections.ArrayList
      $known = $false
      if ($def['tamperProtected'] -is [bool]) { $known = $true; if (-not $def['tamperProtected']) { [void]$offX.Add('tamper protection'); [void]$offIds.Add('tamper') } }
      $pua = Q-Num $def['puaProtection']
      if ($null -ne $pua) { $known = $true; if ($pua -ne 1) { [void]$offX.Add('blocking of unwanted apps'); [void]$offIds.Add('pua') } }
      if ($known) {
        if ($offX.Count -gt 0) { QacAdd $out 'defender-extras' 'security' 'Extra protection in Microsoft Defender' 'warn' ('Off: ' + (Q-JoinList ($offX.ToArray()))) }
        else { QacAdd $out 'defender-extras' 'security' 'Extra protection in Microsoft Defender' 'pass' 'On' }
        if ($offIds.Count -gt 0) { $out[$out.Count - 1]['fix'] = QacFixSettings ($offIds.ToArray()) }
      }
    }
    # SmartScreen: warns before an unknown or unsafe download opens. Not set: Windows' default (on).
    $ss = Q-JsTrim (Q-Lc $sec['smartScreen'])
    if ($ss -ceq '0' -or $ss -ceq 'off' -or $ss -ceq 'false') { QacAdd $out 'smartscreen' 'security' 'Warnings about unsafe downloads (SmartScreen)' 'warn' 'Off'; $out[$out.Count - 1]['fix'] = QacFixSettings @('smartscreen') }
    elseif (Q-Test '^(1|on|true|warn|prompt|block|requireadmin)\z' $ss '') { QacAdd $out 'smartscreen' 'security' 'Warnings about unsafe downloads (SmartScreen)' 'pass' 'On' }
    elseif ($ss -ne '') { QacAdd $out 'smartscreen' 'security' 'Warnings about unsafe downloads (SmartScreen)' 'unknown' 'Unknown' }
  }

  $fw = Q-Obj $sec['firewall']
  if ($mac) {
    if (QacIsTrue $fw['enabled']) {
      $stl = ''; if (Q-True $fw['stealth']) { $stl = ' (stealth mode)' }
      QacAdd $out 'firewall' 'security' 'Firewall' 'pass' ('On' + $stl)
    }
    elseif (QacIsFalse $fw['enabled']) { QacAdd $out 'firewall' 'security' 'Firewall' 'warn' 'Off'; $out[$out.Count - 1]['fix'] = QacFixSettings @('firewall') }
    else { QacAdd $out 'firewall' 'security' 'Firewall' 'unknown' 'Unknown' }
  } else {
    $third = New-Object System.Collections.ArrayList
    foreach ($p in (Q-Arr $fw['products'])) { if ((Q-True $p['enabled']) -and -not (Q-Test 'windows|microsoft' $p['name'] 'i')) { [void]$third.Add($p['name']) } }
    # Windows keeps a firewall setting per kind of network. The Domain one is only used on a company
    # network the PC is joined to, so with Private and Public on, a home PC is protected.
    $main = New-Object System.Collections.ArrayList
    $offMain = New-Object System.Collections.ArrayList
    $profiles = Q-Obj $fw['profiles']
    foreach ($k in @($profiles.Keys)) {
      if (-not ($profiles[$k] -is [bool]) -or (Q-Lc $k) -ceq 'domain') { continue }
      [void]$main.Add($k)
      if (-not $profiles[$k]) { [void]$offMain.Add($k) }
    }
    if (QacIsTrue $fw['enabled']) { QacAdd $out 'firewall' 'security' 'Firewall' 'pass' 'On' }
    elseif ($third.Count -gt 0) { QacAdd $out 'firewall' 'security' 'Firewall' 'pass' ((Q-JoinList ($third.ToArray())) + ' (on)') }
    elseif ((QacIsFalse $fw['enabled']) -and $main.Count -gt 0 -and $offMain.Count -eq 0) { QacAdd $out 'firewall' 'security' 'Firewall' 'pass' 'On for home and public networks' }
    elseif ((QacIsFalse $fw['enabled']) -and $offMain.Count -gt 0 -and $offMain.Count -lt $main.Count) {
      $nets = New-Object System.Collections.ArrayList
      foreach ($k in $offMain) { $lk = Q-Lc $k; if ($lk -ceq 'private') { [void]$nets.Add('home or work') } elseif ($lk -ceq 'public') { [void]$nets.Add('public') } else { [void]$nets.Add($k) } }
      QacAdd $out 'firewall' 'security' 'Firewall' 'fail' ('Off for ' + (Q-JoinList ($nets.ToArray())) + ' networks')
      $out[$out.Count - 1]['variant'] = 'partial'
      $out[$out.Count - 1]['hold'] = 'the firewall is off for some networks'
      $out[$out.Count - 1]['fix'] = QacFixSettings @('firewall')
    }
    elseif (QacIsFalse $fw['enabled']) {
      QacAdd $out 'firewall' 'security' 'Firewall' 'fail' 'Off'
      $out[$out.Count - 1]['hold'] = 'the firewall is off'
      $out[$out.Count - 1]['fix'] = QacFixSettings @('firewall')
    }
    else { QacAdd $out 'firewall' 'security' 'Firewall' 'unknown' 'Unknown' }
  }

  $e = Q-Obj $sec['encryption']
  $laptop = ($device['chassis'] -ceq 'laptop')
  $encName = 'BitLocker'; if ($mac) { $encName = 'FileVault' }
  $encTitle = 'Disk encryption (' + $encName + ')'
  $winHome = (-not $mac) -and (Q-Test '\bhome\b|^core' ((Q-Str (QacOr $sosv['edition'] '')) + ' ' + (Q-Str (QacOr $sosv['name'] ''))) 'i')
  $estatus = Q-Str (QacOr $e['status'] '')
  if (QacIsTrue $e['enabled']) { QacAdd $out 'encryption' 'security' $encTitle 'pass' 'On' }
  elseif (Q-Test 'decryption ?(in ?progress|paused)|decrypting' $estatus 'i') { QacAdd $out 'encryption' 'security' $encTitle 'info' 'Being turned off (decrypting)' }
  # Encrypting, paused before it finished: like paused protection, an optional step (resume it).
  elseif (Q-Test 'encryption ?paused' $estatus 'i') {
    QacAdd $out 'encryption' 'security' $encTitle 'info' 'Paused before it finished (not protecting)'
    $out[$out.Count - 1]['variant'] = 'suspended'
  }
  elseif (Q-Test 'progress|encrypting' $estatus 'i') { QacAdd $out 'encryption' 'security' $encTitle 'info' 'Encrypting now' }
  # Encrypted when Windows was set up, but nothing locks it yet (no protectors): there is nothing to resume.
  elseif ((Q-Lc $e['protection']) -ceq 'off' -and (Q-Test 'fullyencrypted' $estatus 'i') -and ($e['protectors'] -is [object[]]) -and $e['protectors'].Count -eq 0) {
    QacAdd $out 'encryption' 'security' $encTitle 'info' 'Not turned on yet (encrypted, but not protecting)'
    if ($winHome) { $out[$out.Count - 1]['variant'] = 'home' }
  }
  # Paused: like off, an optional step (resume it), with its own advice.
  elseif ((Q-Test 'suspend' $estatus 'i') -or ((Q-Lc $e['protection']) -ceq 'off' -and (Q-Test 'fullyencrypted' $estatus 'i'))) {
    QacAdd $out 'encryption' 'security' $encTitle 'info' 'Suspended (not protecting)'
    $out[$out.Count - 1]['variant'] = 'suspended'
  }
  elseif (QacIsFalse $e['enabled']) {
    # On Windows Home only some PCs have Device Encryption, and this check cannot tell which:
    # "not available" only when nothing at all was read about the drive.
    if ($winHome -and -not (Q-True (Q-Num $e['shellValue'])) -and -not (Q-True $e['status'])) { QacAdd $out 'encryption' 'security' $encTitle 'info' 'Off (not available on this Windows Home PC)' }
    else {
      QacAdd $out 'encryption' 'security' $encTitle 'info' 'Off'
      if ($winHome) { $out[$out.Count - 1]['variant'] = 'home' }
    }
  } else {
    $uv = 'Not checked (needs administrator)'; if ($mac) { $uv = 'Unknown' }
    QacAdd $out 'encryption' 'security' $encTitle 'unknown' $uv
  }

  if (-not $mac) {
    if (QacIsTrue $sec['secureBoot']) { QacAdd $out 'secure-boot' 'security' 'Secure Boot' 'pass' 'On' }
    elseif ($device['firmwareMode'] -ceq 'Legacy BIOS') {
      QacAdd $out 'secure-boot' 'security' 'Secure Boot' 'warn' 'Off (legacy BIOS mode)'
      $out[$out.Count - 1]['variant'] = 'legacy'
    }
    elseif (QacIsFalse $sec['secureBoot']) { QacAdd $out 'secure-boot' 'security' 'Secure Boot' 'warn' 'Off' }
    else { QacAdd $out 'secure-boot' 'security' 'Secure Boot' 'unknown' 'Unknown' }
    $t = Q-Obj $sec['tpm']
    $tver = ''; if (Q-True $t['version']) { $tver = Q-Str $t['version'] }
    if ((QacIsTrue $t['present']) -and (Q-Test '^2' $tver 'i')) { QacAdd $out 'tpm' 'security' 'TPM security chip' 'pass' 'TPM 2.0' }
    elseif (QacIsTrue $t['present']) { QacAdd $out 'tpm' 'security' 'TPM security chip' 'info' ('TPM ' + (Q-Str (QacOr $t['version'] '(version unknown)'))) }
    elseif (QacIsFalse $t['present']) {
      # JS: a supported processor nearly always has a TPM turned off in the startup settings (a warning with advice).
      if (QacTpmMaybeOff $s) {
        QacAdd $out 'tpm' 'security' 'TPM security chip' 'warn' 'Not found: it may be turned off in the startup settings'
        # Legacy BIOS: as Secure Boot, not something to change in the startup settings yourself.
        if ($device['firmwareMode'] -ceq 'Legacy BIOS') { $out[$out.Count - 1]['variant'] = 'legacy' }
      }
      else { QacAdd $out 'tpm' 'security' 'TPM security chip' 'info' 'None found' }
    }
    $uac = Q-Obj $sec['uac']
    if (QacIsFalse $uac['enabled']) { QacAdd $out 'uac' 'security' 'User Account Control' 'fail' 'Off' }
    elseif ((Q-Str $uac['consentPromptAdmin']) -ceq '0') { QacAdd $out 'uac' 'security' 'User Account Control' 'warn' 'Set to never notify' }
    elseif (QacIsTrue $uac['enabled']) { QacAdd $out 'uac' 'security' 'User Account Control' 'pass' 'On' }
    if ($null -ne $sec['smb1']) {
      if (Q-True $sec['smb1']) { QacAdd $out 'smb1' 'security' 'Old SMBv1 file sharing' 'fail' 'On' } else { QacAdd $out 'smb1' 'security' 'Old SMBv1 file sharing' 'pass' 'Off' }
    }
  }

  # Accounts & remote access
  $al = Q-Obj $sec['autoLogin']
  if ((Q-True $al['storedPassword']) -and -not $mac -and (Q-True $al['enabled'])) { QacAdd $out 'auto-login' 'access' 'Automatic sign-in' 'fail' 'Signs in automatically and the password is stored in plain text' }
  elseif (Q-True $al['enabled']) {
    $who = ''; if (Q-True $al['user']) { $who = ' as ' + (Q-Str $al['user']) }
    QacAdd $out 'auto-login' 'access' 'Automatic sign-in' 'warn' ('Signs in automatically' + $who)
  }
  # It asks for a password, but an old copy of it (from an earlier automatic sign-in) is still saved.
  elseif ((Q-True $al['storedPassword']) -and -not $mac) {
    QacAdd $out 'auto-login' 'access' 'Automatic sign-in' 'warn' 'Off, but an old copy of the password is stored in plain text'
    $out[$out.Count - 1]['variant'] = 'stored'
    $out[$out.Count - 1]['plain'] = 'An old copy of the sign-in password is saved where other programs can read it'
  }
  elseif (QacIsFalse $al['enabled']) { QacAdd $out 'auto-login' 'access' 'Automatic sign-in' 'pass' 'Off' }

  if ($null -ne $sec['guestEnabled']) {
    if (Q-True $sec['guestEnabled']) { QacAdd $out 'guest' 'access' 'Guest account' 'warn' 'On' } else { QacAdd $out 'guest' 'access' 'Guest account' 'pass' 'Off' }
  }

  $ra = Q-Obj $sec['remoteAccess']
  $on = New-Object System.Collections.ArrayList
  if ($mac) {
    if (Q-True $ra['ssh']) { [void]$on.Add('Remote Login (SSH)') }
    if (Q-True $ra['screenSharing']) { [void]$on.Add('Screen Sharing') }
    if (Q-True $ra['remoteManagement']) { [void]$on.Add('Remote Management') }
    if (Q-True $ra['remoteAppleEvents']) { [void]$on.Add('Remote Apple Events') }
  } elseif (Q-True $ra['rdp']) { [void]$on.Add('Remote Desktop') }
  # File Sharing is noted, but is not remote access: said so, so that "Off" is not read as all of it.
  $share = $mac -and (Q-True $ra['fileSharing'])
  $raKnown = $false
  if ($mac) { foreach ($rk in @('ssh', 'screenSharing', 'remoteManagement', 'remoteAppleEvents')) { if ($null -ne $ra[$rk]) { $raKnown = $true } } }
  else { $raKnown = ($null -ne $ra['rdp']) }
  if ($ra.Count -gt 0 -and -not $raKnown) { QacAdd $out 'remote-services' 'access' 'Remote access services' 'unknown' 'Unknown' }
  elseif ($ra.Count -gt 0) {
    if ($on.Count -gt 0) {
      $tail = ''; if ($share) { $tail = '; File Sharing is also on' }
      QacAdd $out 'remote-services' 'access' 'Remote access services' 'warn' ((Q-JoinList ($on.ToArray())) + ' on' + $tail)
    }
    elseif ($share) { QacAdd $out 'remote-services' 'access' 'Remote access services' 'pass' 'Remote access is off; File Sharing is on' }
    else { QacAdd $out 'remote-services' 'access' 'Remote access services' 'pass' 'Off' }
  }

  $tools = QacRemoteTools $s
  $toolsS = QacClone $s; $toolsS['ignored'] = [object[]]@()
  $toolsAll = QacRemoteTools $toolsS
  if ($tools.Count -gt 0) {
    $nm = New-Object System.Collections.ArrayList; foreach ($x in $tools) { [void]$nm.Add($x['name'] + (& $leftNote $x)) }
    QacAdd $out 'remote-tools' 'access' 'Remote-control apps' 'warn' (Q-JoinList ($nm.ToArray()))
    & $leftWords $tools
  }
  elseif (-not $appsRead) { QacAdd $out 'remote-tools' 'access' 'Remote-control apps' 'unknown' 'Not checked: the list of programs could not be read' }
  elseif ($toolsAll.Count -gt 0) {
    $nm = New-Object System.Collections.ArrayList; foreach ($x in $toolsAll) { [void]$nm.Add($x['name']) }
    QacAdd $out 'remote-tools' 'access' 'Remote-control apps' 'pass' ('Nothing to do (left as they are, by choice: ' + (Q-JoinList ($nm.ToArray())) + ')')
  }
  else { QacAdd $out 'remote-tools' 'access' 'Remote-control apps' 'pass' 'None found' }

  $accounts = Q-Arr $s['accounts']
  if ($accounts.Count -gt 0) {
    $enabled = New-Object System.Collections.ArrayList
    foreach ($a in $accounts) { if ((QacNotFalse $a['enabled']) -and -not (Q-True $a['builtin'])) { [void]$enabled.Add($a) } }
    $admins = 0
    foreach ($a in $enabled) { if (Q-True $a['admin']) { $admins++ } }
    # A built-in administrator account that is turned on is not one of the person's accounts, but is named.
    $bi = New-Object System.Collections.ArrayList
    foreach ($a in $accounts) { if ((Q-True $a['builtin']) -and (Q-True $a['admin']) -and (QacNotFalse $a['enabled'])) { [void]$bi.Add((QacBrString $a['name'])) } }
    $biText = ''; if ($bi.Count -gt 0) { $biText = '; the built-in ' + (Q-JoinList ($bi.ToArray())) + ' account is also turned on' }
    QacAdd $out 'accounts' 'access' 'User accounts' 'info' ((Q-Plural ([double]$enabled.Count) 'account') + ', ' + (Q-Plural ([double]$admins) 'administrator') + $biText)
    $adm = QacAdminReview $s $ref
    $admList = $adm['list']
    if ($admList.Count -gt 0) {
      $stt = 'pass'
      if ($adm['unused'].Count -gt 0) { $stt = 'warn' }
      else {
        $allUnknown = $true; foreach ($r in $admList) { if ($r['state'] -cne 'unknown') { $allUnknown = $false } }
        if ($allUnknown) { $stt = 'info' }
      }
      # Each group under a label that is true of it: the one kept (none is in use) is not "in use".
      $restL = New-Object System.Collections.ArrayList; $useL = New-Object System.Collections.ArrayList; $otherL = New-Object System.Collections.ArrayList
      foreach ($r in $admList) {
        if ((QacContainsRef $adm['unused'] $r) -or (QacSame $r $adm['kept'])) { continue }
        [void]$restL.Add((QacAdminLabel $r))
        if ($r['state'] -ceq 'used' -or $r['state'] -ceq 'new') { [void]$useL.Add((QacAdminLabel $r)) } else { [void]$otherL.Add((QacAdminLabel $r)) }
      }
      $parts = New-Object System.Collections.ArrayList
      if ($adm['unused'].Count -gt 0) {
        $uL = New-Object System.Collections.ArrayList
        foreach ($r in $adm['unused']) { [void]$uL.Add((QacAdminLabel $r)) }
        [void]$parts.Add('Not used in over 6 months: ' + ($uL.ToArray() -join ', '))
        if ($useL.Count -gt 0) { [void]$parts.Add('In use: ' + ($useL.ToArray() -join ', ')) }
        if ($otherL.Count -gt 0) { [void]$parts.Add('Also: ' + ($otherL.ToArray() -join ', ')) }
      }
      if ($null -ne $adm['kept']) { [void]$parts.Add('Kept as the main administrator: ' + (QacAdminLabel $adm['kept'])) }
      if ($parts.Count -gt 0) { QacAdd $out 'admins' 'access' 'Administrator accounts' $stt ($parts.ToArray() -join '. ') }
      else { QacAdd $out 'admins' 'access' 'Administrator accounts' $stt ($restL.ToArray() -join ', ') }
      # A built-in administrator account cannot be removed or downgraded, only turned off.
      foreach ($r in $adm['unused']) { if (Q-True $r['builtin']) { $out[$out.Count - 1]['words'] = 'builtin'; break } }
    }
  }
  # Activation Lock is only on when Find My Mac is on (T2 and Apple silicon Macs).
  $findMy = (Q-True $sec['findMy']) -or (Q-Test 'activation_lock_enabled' (Q-Str (QacOr $device['activationLock'] '')) 'i')
  if ($mac) {
    if ($findMy) { QacAdd $out 'findmy' 'access' 'Find My Mac' 'pass' 'On' } else { QacAdd $out 'findmy' 'access' 'Find My Mac' 'info' 'Not detected' }
  }

  # Apps & browsers
  $bs = QacBrowserReview $s $ref $os
  if ($bs.Count -gt 0) {
    # One the person chose to leave as it is is not a problem (as every other program).
    $okN = 0; $badN = 0; $frozenN = 0; $updN = 0; $ignN = 0
    $vals = New-Object System.Collections.ArrayList
    foreach ($b in $bs) {
      if ($b['state'] -ceq 'ok' -or $b['state'] -ceq 'update') { $okN++ }
      if (QacIsTrue $b['ignored']) { $ignN++ }
      if ($b['state'] -cne 'ok' -and -not (QacIsTrue $b['ignored'])) {
        $badN++
        if ($b['state'] -ceq 'frozen') { $frozenN++ } elseif ($b['state'] -ceq 'update') { $updN++ }
      }
      $ver = ([string](Q-Str $b['version'])).Split(' ')[0]
      $esr = ''; if (Q-True $b['esr']) { $esr = ' ESR' }
      $tail = ''
      if ($b['state'] -cne 'ok') {
        $w = 'out of date'
        if (QacIsTrue $b['ignored']) { $w = 'left as it is, by choice' } elseif ($b['state'] -ceq 'frozen') { $w = 'no longer updated' } elseif ($b['state'] -ceq 'update') { $w = 'update available' }
        $tail = ' (' + $w + ')'
      }
      [void]$vals.Add((Q-Str $b['short']) + ' ' + $ver + $esr + $tail)
    }
    $value = $vals.ToArray() -join ', '
    $stt = 'warn'; if ($badN -eq 0) { $stt = 'pass' } elseif ($okN -eq 0) { $stt = 'fail' }
    QacAdd $out 'browsers' 'software' 'Web browsers up to date' $stt $value
    # Whether it could see that an update is ready (the update list was read), and whether "update
    # available" was the only problem: for the changes card (fixed or only not checked).
    $auNow = QacAppUpdateReview $s
    $out[$out.Count - 1]['unsure'] = -not ((Q-True $auNow) -and (QacIsTrue $auNow['checked']))
    $out[$out.Count - 1]['updOnly'] = ($badN -gt 0 -and $updN -eq $badN)
    # One that can no longer be updated on this system needs other advice than "update it"; when
    # another has an update (or is out of date) as well, advice for both (mixed).
    if ($badN -gt 0 -and $frozenN -eq $badN) { $out[$out.Count - 1]['variant'] = 'frozen'; $out[$out.Count - 1]['hold'] = 'the web browser can no longer be updated' }
    elseif ($frozenN -gt 0) { $out[$out.Count - 1]['variant'] = 'mixed' }
    # A Mac that no macOS with security fixes can run: no "move to a newer macOS".
    if ($osLast -and (Q-True $out[$out.Count - 1]['variant'])) { $out[$out.Count - 1]['words'] = [string]$out[$out.Count - 1]['variant'] + '-last' }
    # Another one is left as it is, by choice: "update the ones marked", not "update your browser".
    elseif (-not (Q-True $out[$out.Count - 1]['variant']) -and $badN -gt 0 -and $ignN -gt 0) { $out[$out.Count - 1]['words'] = 'chosen' }
  } else { QacAdd $out 'browsers' 'software' 'Web browsers up to date' 'unknown' 'None found' }
  $review = QacAppReview $s
  # What these lists would also name without the person's "Ignore".
  $all = QacClone $s
  $all['ignored'] = [object[]]@()
  $allReview = QacAppReview $all
  $unwanted = New-Object System.Collections.ArrayList; foreach ($x in $review) { if (QacIsUnwanted $x) { [void]$unwanted.Add($x) } }
  $allUnwanted = New-Object System.Collections.ArrayList; foreach ($x in $allReview) { if (QacIsUnwanted $x) { [void]$allUnwanted.Add($x) } }
  $notRead = 'Not checked: the list of programs could not be read'
  if ($unwanted.Count -gt 0) {
    $nm = New-Object System.Collections.ArrayList; foreach ($x in $unwanted) { [void]$nm.Add($x['name'] + (& $leftNote $x)) }
    QacAdd $out 'pups' 'software' 'Programs you may not want' 'warn' (Q-JoinList ($nm.ToArray()))
    & $leftWords $unwanted.ToArray()
  }
  elseif ($appsRead) { QacAdd $out 'pups' 'software' 'Programs you may not want' 'pass' (QacFoundText $s $unwanted.ToArray() $allUnwanted.ToArray()) }
  else { QacAdd $out 'pups' 'software' 'Programs you may not want' 'unknown' $notRead }
  $unusual = New-Object System.Collections.ArrayList; foreach ($x in $review) { if (QacIsUnusual $x) { [void]$unusual.Add($x) } }
  $allUnusual = New-Object System.Collections.ArrayList; foreach ($x in $allReview) { if (QacIsUnusual $x) { [void]$allUnusual.Add($x) } }
  $stt = 'pass'; if ($unusual.Count -gt 0) { $stt = 'warn' }
  if ($appsRead) { QacAdd $out 'unusual-apps' 'software' 'Unusual programs to ask about' $stt (QacFoundText $s $unusual.ToArray() $allUnusual.ToArray()) }
  else { QacAdd $out 'unusual-apps' 'software' 'Unusual programs to ask about' 'unknown' $notRead }
  $old = QacOldSoftware $s
  $allOld = QacOldSoftware $all
  # Advice that fits: old versions that a free update fixes (KB update), retired programs, or both
  # (mixed: the names of the ones an update fixes end in "(old version)", as the advice says).
  $canUpd = New-Object System.Collections.ArrayList
  $keepN = 0
  foreach ($o in $old) { if (Q-True $o['keep']) { $keepN += 1 }; foreach ($d in (Q-Arr $script:KB['oldSoftware'])) { if ($d['name'] -ceq $o['name']) { if (Q-True $d['update']) { [void]$canUpd.Add($o) }; break } } }
  $updN = $canUpd.Count
  $mixedOld = ($updN -gt 0 -and $updN -lt $old.Count)
  if ($old.Count -gt 0) {
    $nm = New-Object System.Collections.ArrayList
    foreach ($o in $old) { [void]$nm.Add((Q-Str $o['name'])) }
    QacAdd $out 'old-software' 'software' 'Programs that no longer get security fixes' 'warn' (Q-JoinList ($nm.ToArray()))
  }
  elseif ($appsRead) { QacAdd $out 'old-software' 'software' 'Programs that no longer get security fixes' 'pass' (QacFoundText $s $old $allOld) }
  else { QacAdd $out 'old-software' 'software' 'Programs that no longer get security fixes' 'unknown' $notRead }
  if ($old.Count -gt 0 -and $updN -eq $old.Count) { $out[$out.Count - 1]['variant'] = 'update' }
  elseif ($mixedOld) { $out[$out.Count - 1]['variant'] = 'mixed' }
  $au = QacAppUpdateReview $s
  # "The Updates page can do it for you" only when the update list (winget) has each one a free update fixes.
  $oldVariant = [string]$out[$out.Count - 1]['variant']
  $listedAll = $true
  foreach ($o in $canUpd) { if (-not ((Q-True $au) -and (QacIsTrue $au['checked']) -and (QacOldListed $o $au['list']))) { $listedAll = $false; break } }
  if ($oldVariant -ne '' -and -not $listedAll) { $out[$out.Count - 1]['words'] = $oldVariant + '-manual' }
  elseif ($oldVariant -eq '' -and $old.Count -gt 0 -and $appsRead) {
    # Only browser plug-ins (no installed program): removed in another way.
    $plugOnly = $true
    foreach ($o in $old) { foreach ($a in (Q-Arr $sw['apps'])) { if ($a['name'] -ceq $o['app']) { $plugOnly = $false; break } }; if (-not $plugOnly) { break } }
    if ($plugOnly) { $out[$out.Count - 1]['words'] = 'plugin' }
  }
  # Programs that were paid for and still work (KB keep, such as an old Office): never just "uninstall".
  if ($oldVariant -eq '' -and $keepN -gt 0) { if ($keepN -eq $old.Count) { $out[$out.Count - 1]['words'] = 'keep' } else { $out[$out.Count - 1]['words'] = 'keep-some' } }
  $homebrewIndex = 'Homebrew''s public app list'
  if ((Q-True $au) -and (Q-True $au['checked'])) {
    # Programs that another item names (QacUpdateOwners) are left to that item, also in the note.
    $owners = QacUpdateOwners $s $review $old
    $au2 = $null
    $list = New-Object System.Collections.ArrayList; foreach ($x in $au['list']) { if (-not (QacOwned $owners $x)) { [void]$list.Add($x) } }
    # Nothing found, but part of the list could not be checked: not "fine".
    $stt = 'pass'; if ($list.Count -gt 0) { $stt = 'warn' } elseif (Q-True $au['detail']) { $stt = 'unknown' }
    $found = ''
    if ($list.Count -gt 0) {
      $nm = New-Object System.Collections.ArrayList; foreach ($x in $list) { [void]$nm.Add($x['name']) }
      $found = (Q-Plural ([double]$list.Count) 'program') + ' can be updated: ' + (Q-JoinList ($nm.ToArray()) 6)
    } else {
      # Only needed when nothing is left to list (as before: it costs a second look at the list).
      $au2 = QacAppUpdateReview $all
      $ownersAll = QacUpdateOwners $all $allReview $allOld
      $nm = New-Object System.Collections.ArrayList
      foreach ($x in $au2['list']) { if (-not (QacOwned $ownersAll $x) -and (QacIsIgnored $s $x)) { [void]$nm.Add($x['name']) } }
      if ($nm.Count -gt 0) { $found = 'Nothing to do (left as they are, by choice: ' + (Q-JoinList ($nm.ToArray()) 6) + ')' }
    }
    # Nothing left to update: "all up to date" only when nothing was left out of the check, and never
    # beside another item that names a program with a newer version.
    $none = 'All up to date'
    if ($null -ne $au2 -and $au2['list'].Count -gt 0) { $none = 'No other programs to update' } elseif (Q-True $au['detail']) { $none = 'No updates found' }
    $text = $found
    if ($text -eq '') { if ($au['tool'] -ceq 'winget') { $text = $none } else { $text = $none + ' (checked with ' + (Q-Str $au['tool']) + ')' } }
    QacAdd $out 'app-updates' 'software' 'Program updates' $stt (QacWithDetail $text $au['detail'])
    # Advice that fits: a program installed only for one person's account (winget updates it for that
    # person); Homebrew's command-line tools, which have no menu with Check for Updates.
    if (-not (Q-True $s['isMac'])) {
      $userApps = New-Object System.Collections.ArrayList
      foreach ($a in (Q-Arr $sw['apps'])) { if ($a['scope'] -ceq 'user') { [void]$userApps.Add($a) } }
      $userRow = $false
      foreach ($x in $list) { foreach ($a in $userApps) { if (QacSameProgram $a $x) { $userRow = $true; break } }; if ($userRow) { break } }
      if ($userRow) { $out[$out.Count - 1]['words'] = 'user' }
    } elseif ($list.Count -gt 0) {
      $formulaN = 0; foreach ($x in $list) { if ($x['kind'] -ceq 'formula') { $formulaN++ } }
      if ($formulaN -eq $list.Count) { $out[$out.Count - 1]['words'] = 'tools' } elseif ($formulaN -gt 0) { $out[$out.Count - 1]['words'] = 'mixed-tools' }
    }
    # The words for the people using the computer: without the names of the tools the check used.
    $pt = $found; if ($pt -eq '') { $pt = $none }
    $pd = $au['detail']; if (Q-Test 'homebrew' (Q-Str $pd) 'i') { $pd = 'some programs could not be checked' }
    QacPlainAs $out (QacWithDetail $pt $pd)
  } elseif ((Q-True $au) -and $au['reason'] -ceq 'parts') {
    QacAdd $out 'app-updates' 'software' 'Program updates' 'unknown' 'Not checked: a part of macOS that this check uses does not start (see Damaged parts of macOS)'
    QacPlainAs $out 'Not checked: a part of macOS that this check uses does not start (see "Part of macOS is damaged")'
  } elseif ((Q-True $au) -and ($au['reason'] -ceq 'timeout' -or $au['reason'] -ceq 'failed')) {
    $winget = ($au['tool'] -ceq 'winget')
    $tl = Q-Str $au['tool']
    $v = ''
    if ($au['reason'] -ceq 'timeout') { if ($winget) { $v = 'Not checked: looking for newer versions took too long' } else { $v = 'Not checked: ' + $tl + ' did not answer in time' } }
    elseif ($au['tool'] -ceq $homebrewIndex) { $v = 'Not checked: ' + $tl + ' could not be downloaded (no internet connection?)' }
    elseif ($winget) { $v = 'Not checked: could not look for newer versions (no internet connection?)' }
    else { $v = 'Not checked: ' + $tl + ' could not check (no internet connection?)' }
    QacAdd $out 'app-updates' 'software' 'Program updates' 'unknown' $v
    if ($au['reason'] -ceq 'timeout') { QacPlainAs $out 'Not checked: looking for newer versions took too long' } else { QacPlainAs $out 'Not checked: could not look for newer versions (no internet connection?)' }
  }
  if ((Q-Arr $sw['extensions']).Count -gt 0 -or (Q-Arr $sw['browserProfiles']).Count -gt 0) {
    $addons = QacAddonReview $s
    $n = (QacRealAddons $s).Count
    $asked = @($addons | Where-Object { -not $_['kept'] })
    $anyOn = $false; foreach ($x in $asked) { if (-not (Q-True $x['off'])) { $anyOn = $true } }
    $stt = 'pass'; if ($anyOn) { $stt = 'warn' } elseif ($asked.Count -gt 0) { $stt = 'info' }
    $v = ''
    if ($addons.Count -gt 0) {
      $nm = New-Object System.Collections.ArrayList
      foreach ($x in $(if ($asked.Count) { $asked } else { $addons })) { $o = ''; if (Q-True $x['off']) { $o = ', turned off' }; [void]$nm.Add((Q-Str $x['name']) + ' (' + (Q-Str $x['where']) + $o + ')') }
      $v = Q-JoinList ($nm.ToArray())
      if (-not $asked.Count) { $v = QacByChoice $v }
    } elseif ($n -gt 0) { $v = (Q-Plural ([double]$n) 'extension') + ', none look unusual' }
    else { $v = 'None' }
    QacAdd $out 'browser-addons' 'software' 'Browser extensions' $stt $v
    $fl = New-Object System.Collections.ArrayList
    # (kept: the person has chosen to keep it. It stays in the list, on Keep, so that the choice can be changed.)
    foreach ($x in $addons) { $it = [ordered]@{ name = $x['name']; where = $x['where']; why = $x['why']; off = $x['off']; places = @($x['places']) }; if ($x['keptNow']) { $it['kept'] = $true }; [void]$fl.Add($it) }
    $out[$out.Count - 1]['fix'] = [ordered]@{ kind = 'extensions'; items = $fl.ToArray() }
  }
  if ((Q-Arr $sw['browserProfiles']).Count -gt 0) {
    $nt = QacNotifyReview $s
    $oddL = New-Object System.Collections.ArrayList
    $leftL = New-Object System.Collections.ArrayList
    foreach ($x in $nt) { if (-not (Q-True $x['known'])) { if ($x['kept']) { [void]$leftL.Add($x['host']) } else { [void]$oddL.Add($x['host']) } } }
    $odd = Q-Uniq ($oddL.ToArray())
    $v = ''
    if ($odd.Count -gt 0) { $v = (Q-Plural ([double]$odd.Count) 'unfamiliar website') + ': ' + (Q-JoinList $odd 4) }
    elseif ($leftL.Count -gt 0) { $v = QacByChoice (Q-JoinList (Q-Uniq ($leftL.ToArray())) 4) }
    elseif ($nt.Count -gt 0) { $hl = New-Object System.Collections.ArrayList; foreach ($x in $nt) { [void]$hl.Add($x['host']) }; $v = 'Only familiar ones: ' + (Q-JoinList ($hl.ToArray()) 4) }
    else { $v = 'None' }
    $stt = 'pass'; if ($odd.Count -gt 0) { $stt = 'warn' }
    QacAdd $out 'browser-notifications' 'software' 'Websites allowed to show notifications' $stt $v
    # The same website in two profiles of one browser is one line, with both places.
    $sites = New-Object System.Collections.ArrayList
    foreach ($x in $nt) {
      if (Q-True $x['known']) { continue }
      $it = $null; foreach ($y in $sites) { if ($y['name'] -ceq $x['host'] -and $y['where'] -ceq $x['where']) { $it = $y; break } }
      if ($it) { $it['places'] += $x['place'] } else { $it = [ordered]@{ name = $x['host']; where = $x['where']; places = @($x['place']) }; if ($x['keptNow']) { $it['kept'] = $true }; [void]$sites.Add($it) }
    }
    $out[$out.Count - 1]['fix'] = [ordered]@{ kind = 'notifications'; items = $sites.ToArray() }
    $se = QacSearchReview $s
    $bad = New-Object System.Collections.ArrayList
    foreach ($x in $se) { if (-not (Q-True $x['ok'])) { [void]$bad.Add($x) } }
    $nm = New-Object System.Collections.ArrayList
    if ($bad.Count -gt 0) {
      foreach ($x in $bad) { [void]$nm.Add((Q-Str $x['name']) + ' in ' + (Q-Str $x['where'])) }
    } else {
      foreach ($x in $se) {
        $first = $null
        if (Q-True $x['name']) { $first = $x['name'] } else { $first = (Q-Str $x['browser']) + "'s default" }
        $paren = ''; if (Q-True $x['name']) { $paren = ' (' + (Q-Str $x['browser']) + ')' }
        [void]$nm.Add((Q-Str $first) + $paren)
      }
    }
    $stt = 'pass'; if ($bad.Count -gt 0) { $stt = 'warn' }
    QacAdd $out 'browser-search' 'software' 'Search engine' $stt (Q-JoinList ($nm.ToArray()))
  }
  $rd = QacRedirectReview $s
  if ((Q-True $rd) -and (Q-True $rd['known'])) {
    $parts = New-Object System.Collections.ArrayList
    if (Q-True $rd['proxy']) { [void]$parts.Add('Sent through another program first (a proxy at ' + (Q-Str $rd['proxy']) + ')') }
    $redirects = Q-Arr $rd['redirects']
    if ($redirects.Count -gt 0) {
      $hl = New-Object System.Collections.ArrayList; foreach ($x in $redirects) { [void]$hl.Add($x['host']) }
      [void]$parts.Add((Q-Plural ([double]$redirects.Count) 'website address' 'website addresses') + ' redirected in the hosts file: ' + (Q-JoinList ($hl.ToArray()) 3))
    }
    $stt = 'pass'
    if ($parts.Count -gt 0) { $stt = 'warn' } elseif (Q-True $rd['blocked']) { $stt = 'info' }
    $v = ''
    if ($parts.Count -gt 0) { $v = $parts.ToArray() -join '; ' }
    elseif ((Q-True $rd['blocked']) -or (Q-True $rd['local'])) {
      $pp = New-Object System.Collections.ArrayList
      if (Q-True $rd['blocked']) { [void]$pp.Add('blocks ' + (Q-Plural $rd['blocked'] 'website')) }
      if (Q-True $rd['local']) { [void]$pp.Add('names ' + (Q-Plural $rd['local'] 'device') + ' on the local network') }
      $v = 'Yes (the hosts file ' + ($pp.ToArray() -join ' and ') + ')'
    } else { $v = 'Yes' }
    QacAdd $out 'web-redirect' 'network' 'Internet traffic not redirected' $stt $v
  }
  $net = QacNetworkReview $s
  if (Q-True $net) {
    $wifi = $net['wifi']
    if (Q-True $net['security']) {
      $ss = ''; if (Q-True (Q-Obj $wifi)['ssid']) { $ss = ' on "' + (Q-Str $wifi['ssid']) + '"' }
      QacAdd $out 'wifi-security' 'network' 'Wi-Fi security' $net['security']['status'] ((Q-Str $net['security']['value']) + $ss)
      if ($net['security']['level'] -ceq 'wep') { $out[$out.Count - 1]['variant'] = 'wep' }
    }
    elseif (Q-True $net['wifiBlocked']) { QacAdd $out 'wifi-security' 'network' 'Wi-Fi security' 'unknown' 'Not checked: Windows only shows Wi-Fi details when location is turned on' }
    elseif ((Q-True $wifi) -or (Q-Test 'wi-?fi|wireless|wlan|airport' $net['active'] 'i')) { QacAdd $out 'wifi-security' 'network' 'Wi-Fi security' 'unknown' 'Not checked: the details of this Wi-Fi could not be read' }
    elseif (Q-True $net['active']) { QacAdd $out 'wifi-security' 'network' 'Wi-Fi security' 'info' ('Not on Wi-Fi (connected by ' + (Q-Str $net['active']) + ')') }
    if (Q-True $net['signal']) { QacAdd $out 'wifi-signal' 'network' 'Wi-Fi signal where the computer is' $net['signal']['status'] $net['signal']['value'] }
    if (Q-True $net['dns']) {
      $dns = $net['dns']
      $dOdd = Q-Arr $dns['odd']
      $dKnown = Q-Arr $dns['known']
      $v = ''
      if ($dOdd.Count -gt 0) { $v = 'Set by hand to ' + (Q-JoinList $dOdd 3) + ', which is not a well-known service' }
      elseif ($dKnown.Count -gt 0) {
        $nm = New-Object System.Collections.ArrayList
        foreach ($ip in $dKnown) { [void]$nm.Add((Q-Str (QacDnsName $ip)) + ' (' + (Q-Str $ip) + ')') }
        $v = 'Set by hand to ' + (Q-JoinList ($nm.ToArray()) 3)
      } else { $v = 'Automatic' }
      $stt = 'pass'; if ($dOdd.Count -gt 0) { $stt = 'warn' }
      QacAdd $out 'dns' 'network' 'Website address lookup (DNS)' $stt $v
    }
    elseif ((Q-Has $s['network'] 'dns') -and $null -eq $s['network']['dns']) { QacAdd $out 'dns' 'network' 'Website address lookup (DNS)' 'unknown' $noAnswer }
    if (Q-True $net['shares']) {
      $sh = $net['shares']
      $shList = Q-Arr $sh['list']
      $stt = 'pass'
      if ((Q-Arr $sh['risky']).Count -gt 0) { $stt = 'warn' } elseif ($shList.Count -gt 0) { $stt = 'info' }
      $v = 'None'
      if ($shList.Count -gt 0) {
        $nm = New-Object System.Collections.ArrayList
        foreach ($x in $shList) { $pth = ''; if (Q-True $x['path']) { $pth = ' (' + (Q-Str $x['path']) + ')' }; [void]$nm.Add((Q-Str $x['name']) + $pth) }
        $v = Q-JoinList ($nm.ToArray()) 4
      }
      QacAdd $out 'shares' 'network' 'Folders shared on the network' $stt $v
    }
    elseif ((Q-Has $s['network'] 'shares') -and $null -eq $s['network']['shares']) { QacAdd $out 'shares' 'network' 'Folders shared on the network' 'unknown' $noAnswer }
  }

  # Hardware health
  $storage = Q-Obj $s['storage']
  $st = Q-Obj $storage['system']
  if ($mac) {
    $h = Q-Str (QacOr $st['health'] '')
    if (Q-Test 'verified' $h 'i') { QacAdd $out 'disk-health' 'health' 'Drive health' 'pass' 'Verified (no problems reported)' }
    elseif (Q-Test 'fail' $h 'i') { QacAdd $out 'disk-health' 'health' 'Drive health' 'fail' 'Failing' }
    else {
      $v = 'Unknown'; if ($h -ne '') { $v = 'Not reported by this drive' }
      QacAdd $out 'disk-health' 'health' 'Drive health' 'unknown' $v
    }
  } else {
    # The drive Windows is on, then the others in the computer (not on USB), each named.
    $disks = New-Object System.Collections.ArrayList
    foreach ($d in (Q-Arr $storage['disks'])) { [void]$disks.Add((Q-Obj $d)) }
    $main = $null
    foreach ($d in $disks) { if (Q-True $d['system']) { $main = $d; break } }
    if ($null -eq $main) { if ($disks.Count -gt 0) { $main = $disks[0] } else { $main = [ordered]@{} } }
    $own = QacDriveState $st['health'] $main['wearPct'] ((QacIsTrue $st['predictFailure']) -or (QacIsTrue $storage['smartPredictFailure'])) ''
    $bad = New-Object System.Collections.ArrayList
    if (QacIsBad $own[0]) { [void]$bad.Add($own) }
    foreach ($d in $disks) {
      if ([object]::ReferenceEquals($d, $main) -or (Q-Test 'usb' (QacOr $d['bus'] '') 'i')) { continue }
      $dn = 'Another drive'; if (Q-True $d['name']) { $dn += ' (' + (Q-Str $d['name']) + ')' }
      $x = QacDriveState $d['health'] $d['wearPct'] (QacIsTrue $d['predictFailure']) $dn
      if (QacIsBad $x[0]) { [void]$bad.Add($x) }
    }
    $stt = $own[0]; $v = $own[1]
    if ($bad.Count -gt 0) {
      $stt = 'warn'; foreach ($x in $bad) { if ($x[0] -ceq 'fail') { $stt = 'fail' } }
      $v = (@($bad | ForEach-Object { $_[1] }) -join '; ')
    }
    QacAdd $out 'disk-health' 'health' 'Drive health' $stt $v
  }
  $free = Q-Num $st['freeGB']
  $size = Q-Num $st['sizeGB']
  if ($null -ne $free -and (Q-True $size)) {
    $pct = Q-Round (($free / $size) * 100)
    $stt = 'pass'
    if ($free -lt 8 -or ($pct -lt 3 -and $free -lt 20)) { $stt = 'fail' } elseif ($free -lt 25 -or ($pct -lt 10 -and $free -lt 60)) { $stt = 'warn' }
    QacAdd $out 'disk-space' 'health' 'Free disk space' $stt ((Q-Gb $free) + ' GB free of ' + (Q-Gb $size) + ' GB (' + (Q-NumStr $pct) + '%)')
  } else { QacAdd $out 'disk-space' 'health' 'Free disk space' 'unknown' 'Unknown' }
  $type = Q-Lc $st['type']
  $stn = ''; if (Q-True $st['name']) { $stn = ' (' + (Q-Str $st['name']) + ')' }
  if ($type -ceq 'ssd' -or $type -ceq 'scm') { QacAdd $out 'storage-type' 'health' 'Fast solid-state drive (SSD)' 'pass' ('Yes' + $stn) }
  elseif ($type -ceq 'hdd') { QacAdd $out 'storage-type' 'health' 'Fast solid-state drive (SSD)' 'warn' ('No, spinning hard drive' + $stn) }
  else { QacAdd $out 'storage-type' 'health' 'Fast solid-state drive (SSD)' 'unknown' 'Unknown' }
  $ram = Q-Num $device['ramGB']
  if ($null -ne $ram) {
    $stt = 'fail'; if ($ram -ge 7.5) { $stt = 'pass' } elseif ($ram -ge 3.8) { $stt = 'warn' }
    QacAdd $out 'memory' 'health' 'Memory (RAM)' $stt ((Q-Gb (Q-Round $ram)) + ' GB')
  }
  $battery = Q-Obj $s['battery']
  if (Q-True $battery['present']) {
    $bh = QacBatteryHealth $battery
    $cond = ''; if (Q-True $bh['condition']) { $cond = Q-Str $bh['condition'] }
    $bad = Q-Test 'replace now|service battery|poor|check battery' $cond 'i'
    $meh = Q-Test 'replace soon|service recommended|fair' $cond 'i'
    $bpct = $bh['pct']
    $stt = 'unknown'
    if ($bad -or ($null -ne $bpct -and $bpct -lt 60)) { $stt = 'fail' }
    elseif ($meh -or ($null -ne $bpct -and $bpct -lt 80)) { $stt = 'warn' }
    elseif ($null -ne $bpct -or (Q-Test 'normal|good' $cond 'i')) { $stt = 'pass' }
    $parts = New-Object System.Collections.ArrayList
    $count = Q-Num $battery['batteries']
    $weaker = ''; if ($null -ne $count -and $count -gt 1) { $weaker = ' (the weaker of ' + (Q-Str $count) + ' batteries)' }
    if ($null -ne $bpct) { [void]$parts.Add((Q-Str $bpct) + '% of original capacity' + $weaker) }
    # Windows writes 0 when the battery does not say.
    if (Q-True $bh['cycles']) { [void]$parts.Add((Q-Plural $bh['cycles'] 'charge cycle')) }
    if ((Q-True $cond) -and -not (Q-Test 'normal|good' $cond 'i')) {
      $osn = 'Windows'; if ($mac) { $osn = 'macOS' }
      [void]$parts.Add($osn + ' says "' + $cond + '"')
    }
    $v = $parts.ToArray() -join ', '
    if ($v -eq '') { $v = 'Present' }
    QacAdd $out 'battery' 'health' 'Battery' $stt $v
    # The system says it needs service while it still holds most of its charge: not "worn".
    if (($bad -or $meh) -and ($stt -ceq 'warn' -or $stt -ceq 'fail') -and ($null -eq $bpct -or $bpct -ge 80)) { $out[$out.Count - 1]['variant'] = 'service' }
  }

  # Backups
  $b = Q-Obj $s['backup']
  $apps = QacBackupApps $s
  $syncRx = 'google drive|dropbox|pcloud|sync\.com|synology drive'
  $fullL = New-Object System.Collections.ArrayList
  $syncL = New-Object System.Collections.ArrayList
  foreach ($n in $apps) { if (-not (Q-Test $syncRx $n 'i')) { [void]$fullL.Add($n) } }
  foreach ($n in $apps) { if (Q-Test $syncRx $n 'i') { [void]$syncL.Add($n) } }
  $full = $fullL.ToArray(); $sync = $syncL.ToArray()
  if ($mac) {
    $tm = Q-Obj $b['timeMachine']
    $latest = Q-Date $tm['latest']
    $dests = Q-Num $tm['destinations']
    if ($null -eq $dests) { $dests = 0.0 }
    if ($null -ne $latest -and (Q-DaysBetween $ref $latest) -le 14) { QacAdd $out 'backup' 'backup' 'Backups' 'pass' ('Time Machine, last backup ' + (Q-FmtDay $latest)) }
    # A full backup app is a backup (as when there is no Time Machine), whatever Time Machine's state.
    elseif ($full.Count -gt 0) {
      $tmText = ''; if ($null -ne $latest) { $tmText = '; Time Machine last backed up ' + (Q-FmtDay $latest) }
      QacAdd $out 'backup' 'backup' 'Backups' 'pass' ((Q-JoinList $full) + ' installed (check it is running)' + $tmText)
    }
    elseif ($null -ne $latest) { QacAdd $out 'backup' 'backup' 'Backups' 'warn' ('Time Machine last backed up ' + (Q-FmtDay $latest) + (Q-Ago $latest $ref)) }
    elseif ($dests -gt 0 -and $tm['dateUnreadable'] -is [bool] -and $tm['dateUnreadable'] -eq $true) { QacAdd $out 'backup' 'backup' 'Backups' 'unknown' 'Time Machine is set up; macOS did not let the check read when it last backed up' }
    elseif ($dests -gt 0) { QacAdd $out 'backup' 'backup' 'Backups' 'warn' 'Time Machine set up, but no recent backup could be confirmed' }
    elseif ((Q-True $b['iCloudSignedIn']) -or $sync.Count -gt 0) {
      $cl = New-Object System.Collections.ArrayList
      if (Q-True $b['iCloudSignedIn']) { [void]$cl.Add('iCloud') }
      foreach ($n in $sync) { [void]$cl.Add($n) }
      QacAdd $out 'backup' 'backup' 'Backups' 'warn' ('Only cloud sync (' + (Q-JoinList ($cl.ToArray())) + '), not a full backup')
    }
    else { QacAdd $out 'backup' 'backup' 'Backups' 'fail' 'No backup found' }
    # Time Machine is set up but has not backed up lately: the drive needs connecting, not setting up.
    $bk = $out[$out.Count - 1]
    if ($bk['status'] -ceq 'warn' -and (Q-Test '^Time Machine' $bk['value'] '')) { $bk['variant'] = 'stale' }
  } else {
    $fileHistory = (Q-True $b['fileHistoryConfigured']) -and (QacNotFalse $b['fileHistoryOn'])
    $saved = Q-Date $b['fileHistoryLast']
    # Below 0: not known, or a date that cannot be right (in the future).
    $days = -1.0; if ($null -ne $saved) { $days = Q-DaysBetween $ref $saved }
    if ($fileHistory -and $days -le 14) {
      $v = 'File History set up (check it is running)'; if ($days -ge 0) { $v = 'File History, last backup ' + (Q-FmtDay $saved) }
      QacAdd $out 'backup' 'backup' 'Backups' 'pass' $v
    }
    # The folders can stay inside OneDrive's after signing out of it: then nothing is copied.
    elseif ((Q-True $b['oneDriveFolderBackup']) -and (Q-True $b['oneDriveSignedIn'])) { QacAdd $out 'backup' 'backup' 'Backups' 'pass' 'OneDrive backs up Desktop/Documents' }
    elseif ($full.Count -gt 0) { QacAdd $out 'backup' 'backup' 'Backups' 'pass' ((Q-JoinList $full) + ' installed (check it is running)') }
    # Windows updates since July 2026 can leave this date standing still while files are still copied: with a date
    # from then on it is not known, never a warning.
    elseif ($fileHistory -and (Q-Ms $saved) -ge (Q-Ms (Q-Date '2026-07-01T00:00:00Z'))) { QacAdd $out 'backup' 'backup' 'Backups' 'unknown' ('File History is set up; Windows shows no backup since ' + (Q-FmtDay $saved)) }
    elseif ($fileHistory) {
      QacAdd $out 'backup' 'backup' 'Backups' 'warn' ('File History: Windows shows no backup since ' + (Q-FmtDay $saved))
      $out[$out.Count - 1]['variant'] = 'stale'
    }
    elseif ($null -eq $b['fileHistoryConfigured']) { QacAdd $out 'backup' 'backup' 'Backups' 'unknown' $noAnswer }
    elseif ((Q-True $b['oneDriveSignedIn']) -or $sync.Count -gt 0) {
      $cl = New-Object System.Collections.ArrayList
      if (Q-True $b['oneDriveSignedIn']) { [void]$cl.Add('OneDrive') }
      foreach ($n in $sync) { [void]$cl.Add($n) }
      QacAdd $out 'backup' 'backup' 'Backups' 'warn' ('Only cloud sync (' + (Q-JoinList ($cl.ToArray())) + '); Desktop/Documents not backed up')
    }
    elseif (Q-True $b['fileHistoryConfigured']) { QacAdd $out 'backup' 'backup' 'Backups' 'fail' 'File History is turned off' }
    else { QacAdd $out 'backup' 'backup' 'Backups' 'fail' 'No backup found' }
  }
  return ,($out.ToArray())
}

function QacScore($list) {
  if ($null -eq $list) { return $null }
  $got = 0.0
  $max = 0.0
  $counts = [ordered]@{ pass = 0.0; warn = 0.0; fail = 0.0; info = 0.0; unknown = 0.0 }
  foreach ($c in (Q-Arr $list)) {
    $st = [string]$c['status']
    if ($counts.Contains($st)) { $counts[$st] = $counts[$st] + 1.0 } else { $counts[$st] = 1.0 }
    if ($st -cne 'pass' -and $st -cne 'warn' -and $st -cne 'fail') { continue }
    $w = 1.0
    $id = [string]$c['id']
    if ($script:QacUNSCORED.ContainsKey($id)) { continue }
    if ($script:QacWEIGHTS.ContainsKey($id) -and (Q-True $script:QacWEIGHTS[$id])) { $w = [double]$script:QacWEIGHTS[$id] }
    $max += $w
    if ($st -ceq 'pass') { $got += $w } elseif ($st -ceq 'warn') { $got += $w / 2 }
  }
  $caps = New-Object System.Collections.ArrayList
  foreach ($c in (Q-Arr $list)) {
    $id = [string]$c['id']
    $st = [string]$c['status']
    $key = $c['status']
    if ($id -ceq 'os-support') { $key = $c['level'] }
    $hit = $null
    if ($script:QacCAPS.ContainsKey($id) -and $null -ne $key) {
      $tbl = $script:QacCAPS[$id]
      if ($tbl.ContainsKey([string]$key)) { $hit = $tbl[[string]$key] }
    }
    if ($null -ne $hit -and -not (QacIsTrue $c['nocap']) -and ($st -ceq 'warn' -or $st -ceq 'fail')) {
      $txt = $null
      # A check's own words (hold) when it has them: they fit its kind of problem.
      if (Q-True $c['hold']) { $txt = $c['hold'] } elseif ($hit.Count -gt 1 -and (Q-True $hit[1])) { $txt = $hit[1] } else { $txt = $c['hold'] }
      [void]$caps.Add([ordered]@{ cap = [double]$hit[0]; text = $txt })
    }
  }
  $sorted = Q-Sort ($caps.ToArray()) { param($a, $b) return ($a['cap'] - $b['cap']) }
  $pct = $null
  if (Q-True $max) { $pct = Q-Round (($got / $max) * 100) }
  # The lowest limit applies, and each further serious problem takes 5 more off it.
  if ($null -ne $pct -and $sorted.Count -gt 0) { $pct = [math]::Min($pct, [math]::Max(0.0, $sorted[0]['cap'] - 5 * ($sorted.Count - 1))) }
  $grade = '-'
  if ($null -ne $pct) { if ($pct -ge 90) { $grade = 'A' } elseif ($pct -ge 80) { $grade = 'B' } elseif ($pct -ge 65) { $grade = 'C' } elseif ($pct -ge 50) { $grade = 'D' } else { $grade = 'F' } }
  $holds = New-Object System.Collections.ArrayList
  foreach ($x in $sorted) { if (Q-True $x['text']) { [void]$holds.Add($x['text']) } }
  $res = [ordered]@{ pct = $pct; grade = $grade; issues = ($counts['warn'] + $counts['fail']); holds = $holds.ToArray() }
  foreach ($k in $counts.Keys) { $res[$k] = $counts[$k] }
  return $res
}

# ================================================================ model
# ---------------------------------------------------------------- the report model
# Port of reportModel() in apps/core/app/engine.js (see apps/shared/MODEL.md). Get-QacReportModel is the entry point.

# The headline, by grade (great for A, good for B, else the condition) and, for A and B, whether
# anything is left to do.
$script:QAC_HEADLINE = @{
  great = 'Your computer is in great shape'; greatLeft = 'Your computer is in great shape: a few things can make it even better'
  good = 'Your computer is in good shape'; goodLeft = 'Your computer is in good shape: a few things can make it better'
  fair = 'Your computer is in fair shape: a few things need attention'; poor = 'Your computer needs a few important fixes'
  # With one thing left to do.
  greatOne = 'Your computer is in great shape: one thing can make it even better'; goodOne = 'Your computer is in good shape: one thing can make it better'
  fairOne = 'Your computer is in fair shape: one thing needs attention'; poorOne = 'Your computer needs one important fix'
}
# A step that found nothing to do (already up to date, nothing installed): not an update (as engine.js QAC_NOOP).
$script:QAC_NOOP = '^bypassed\b|(already|is|are) up to date|already (there|on (the newest|this mac))|no (office )?change was needed|found no (\w+ )*updates|\bnothing\b|had started no update|no install(ation)? was started|^no updates|none were|serviced by|does not cover this model'
# A step that did put something in, although it is not "done": a part failed, or it waits for a restart.
# (Dell's exit 5 is not one: an earlier restart is waiting, so nothing was installed.)
$script:QAC_PUT_IN = '\binstalled [1-9]|\b[1-9]\d* installed\b|\b(updates|softpaqs)( are)? installed\b|\binstalled eligible\b|(\(exit 1\)|succeeded) and requires a restart'
# What a step of an update run did, or only started or opened (the rest is done in its own window).
$script:QAC_STEP = @{ office = 'updated Microsoft Office'; 'windows-updates' = 'installed Windows updates'; drivers = 'updated drivers'; 'macos-updates' = 'installed macOS updates'; homebrew = 'installed Homebrew' }
$script:QAC_OPENED = @{ win11 = 'started the Windows 11 upgrade'; 'macos-updates' = 'opened Software Update'; 'app-store' = 'opened the App Store' }

function QacIsBad($st) { return ($st -ceq 'warn') -or ($st -ceq 'fail') }
function QacTime($v) { $d = Q-Date $v; if ($null -eq $d) { return $null } return (Q-Ms $d) }
function QacRunTime($r) {
  $f = QacTime $r['finishedAt']; if (Q-True $f) { return $f }
  $s = QacTime $r['startedAt']; if (Q-True $s) { return $s }
  return 0.0
}
function QacRuns($updates) {
  if ($updates -is [object[]]) { $list = $updates } else { $list = Q-Arr (Q-Obj $updates)['runs'] }
  $out = New-Object System.Collections.ArrayList
  foreach ($r in $list) {
    # In the port's own types, as QacPrepare does for checks.
    if ($r -is [System.Collections.IDictionary] -and (-not (QacIsTrue $r['dryRun']) -or $r['id'] -ceq 'choices')) { [void]$out.Add((Q-Convert $r)) }
  }
  return ,($out.ToArray())
}
# JS qacRan: whether a run did anything. One that could not make its restore point, or whose every
# part was skipped, is no update.
function QacRan($run) {
  foreach ($p in (Q-Arr $run['programs'])) { if ($p -is [System.Collections.IDictionary] -and ($p['action'] -ceq 'update' -or $p['action'] -ceq 'remove') -and $p['result'] -cne 'skipped') { return $true } }
  foreach ($st in (Q-Arr $run['steps'])) { if ($st -is [System.Collections.IDictionary] -and (Q-True $st['key']) -and $st['key'] -cne 'restore-point' -and $st['state'] -cne 'skipped') { return $true } }
  return $false
}
function QacIgnoredPrograms($runs, [double]$upTo) {
  $out = New-Object System.Collections.ArrayList
  foreach ($r in $runs) {
    $st = QacTime $r['startedAt']; if (-not (Q-True $st)) { $st = 0.0 }
    if ($st -gt $upTo) { continue }
    foreach ($p in (Q-Arr $r['programs'])) {
      if (-not ($p -is [System.Collections.IDictionary]) -or -not (Q-True $p['name'])) { continue }
      $id = ''; if (Q-True $p['id']) { $id = [string]$p['id'] }
      $item = [ordered]@{ name = (Q-Str $p['name']); id = $id }
      $at = -1
      for ($i = 0; $i -lt $out.Count; $i++) { if (QacSameProgram $out[$i] $item) { $at = $i; break } }
      if ($p['action'] -ceq 'ignore') { if (($p['result'] -ceq 'done') -and $at -lt 0) { [void]$out.Add($item) }; continue }
      if ($p['result'] -ceq 'skipped') { continue }
      if ($at -ge 0) { $out.RemoveAt($at) }
    }
  }
  return ,($out.ToArray())
}
# JS qacKept: websites and extensions the person chose to keep (list: kept.json's), until they chose otherwise: those
# kept at the time upTo, or now without it. A hashtable by their keys.
function QacKept($list, $upTo) {
  $out = @{}
  foreach ($x in (Q-Arr $list)) {
    if (-not ($x -is [System.Collections.IDictionary]) -or -not (Q-True $x['name'])) { continue }
    $at = QacTime $x['at']; $until = QacTime $x['until']
    if ($null -eq $at) { continue }
    if ($null -eq $upTo) { if ($null -ne $until) { continue } } elseif ($at -gt $upTo -or ($null -ne $until -and $until -le $upTo)) { continue }
    $kind = ''; if (Q-True $x['kind']) { $kind = Q-Str $x['kind'] }
    $id = Q-Str $x['name']; if (Q-True $x['id']) { $id = Q-Str $x['id'] }
    $out[(QacKeptKey $kind $x $id)] = $true
  }
  return $out
}
# Only choices of what to leave alone: not a run. Made before the first run ("choices"), or (Mac) saved with
# nothing else to do.
function QacOnlyChoices($r) {
  if (QacIsTrue $r['dryRun']) { return $true }
  $programs = Q-Arr $r['programs']
  if ((Q-Arr $r['steps']).Count -or -not $programs.Count) { return $false }
  foreach ($p in $programs) { if (-not ($p -is [System.Collections.IDictionary]) -or -not ($p['action'] -ceq 'ignore' -or $p['action'] -ceq 'keep')) { return $false } }
  return $true
}
function QacSentence([string]$t) { return $t.Substring(0, 1).ToUpperInvariant() + $t.Substring(1) }
# What an update run did, in a few plain lines: { summary, updated: [text], failed: n }.
function QacRunLines($run) {
  $lines = New-Object System.Collections.ArrayList
  $updated = 0; $removed = 0; $failed = 0; $look = 0
  foreach ($p in (Q-Arr $run['programs'])) {
    if (-not ($p -is [System.Collections.IDictionary]) -or -not (Q-True $p['name'])) { continue }
    if (($p['action'] -ceq 'update') -and ($p['result'] -ceq 'done')) { $updated++; [void]$lines.Add('Updated ' + (Q-Str $p['name'])) }
    elseif (($p['action'] -ceq 'remove') -and ($p['result'] -ceq 'done')) { $removed++; [void]$lines.Add('Removed ' + (Q-Str $p['name'])) }
    elseif (($p['result'] -ceq 'failed') -and ($p['action'] -cne 'ignore')) { $failed++ }
  }
  $parts = New-Object System.Collections.ArrayList
  if ($updated) { [void]$parts.Add('updated ' + (Q-Plural $updated 'program')) }
  if ($removed) { [void]$parts.Add('removed ' + (Q-Plural $removed 'program')) }
  foreach ($st in (Q-Arr $run['steps'])) {
    if (-not ($st -is [System.Collections.IDictionary])) { continue }
    $key = Q-Str $st['key']; $state = Q-Str $st['state']
    if ($key -ceq 'restore-point') { if ($state -ceq 'done') { [void]$lines.Add('Made a restore point') }; continue }
    $msg = Q-Str $st['message']
    $put = (Q-Test $script:QAC_PUT_IN $msg 'i') -or ($state -ceq 'done' -and -not (Q-Test $script:QAC_NOOP $msg 'i'))
    if ($put -and $script:QAC_STEP.ContainsKey($key)) { $what = $script:QAC_STEP[$key]; [void]$parts.Add($what); [void]$lines.Add((QacSentence $what)) }
    if ($state -ceq 'started') {
      # An older macOS gets its updates in the App Store.
      if (Q-Test '^opened the app store' $msg 'i') { $key = 'app-store' }
      if ($script:QAC_OPENED.ContainsKey($key) -and -not $parts.Contains($script:QAC_OPENED[$key])) { [void]$parts.Add($script:QAC_OPENED[$key]) }
    }
    elseif ($state -ceq 'failed') { $failed++ }
    # Not when only a restart is left, as older versions saved it (now such a step is "done").
    elseif ($state -ceq 'attention' -and -not ($put -and (Q-Test 'requires a restart|restart is required' $msg 'i'))) { $look++ }
  }
  $text = ($parts.ToArray() -join ', ')
  # No restore point, so nothing else ran.
  if ($text.Length -eq 0) {
    foreach ($st in (Q-Arr $run['steps'])) {
      if (($st -is [System.Collections.IDictionary]) -and ($st['key'] -ceq 'restore-point') -and ($st['state'] -ceq 'failed')) { return [ordered]@{ summary = 'Nothing was updated: no restore point could be made'; updated = $lines.ToArray(); failed = 1.0 } }
    }
  }
  if ($text.Length -eq 0) { $text = $(if (QacRan $run) { 'ran the updates' } else { 'nothing was updated' }) }
  $open = New-Object System.Collections.ArrayList
  if ($failed) { [void]$open.Add((Q-Plural $failed 'thing') + ' could not be finished') }
  if ($look) { [void]$open.Add((Q-Plural $look 'thing needs' 'things need') + ' attention') }
  $head = QacSentence $text
  if ($open.Count) { $head += ' (' + ($open.ToArray() -join ', ') + ')' }
  return [ordered]@{ summary = $head; updated = $lines.ToArray(); failed = [double]$failed }
}

# JS qacText: a check's words from KB qacProblems or qacActions ($Table), found under "id/variant" when
# the check has a variant, else under its id: text, or a dictionary keyed by platform (windows, mac,
# macOld for macOS 10.13 and older) and/or by status (fail, warn). $Where = @{ mac; old }.
# k.words, when set, names words that fit better than the variant's (the variant stays what the pages
# read): "id/words" first, when they have words for this platform.
function QacText($Table, $k, $Where) {
  if (-not ($Table -is [System.Collections.IDictionary])) { return '' }
  $wd = [string]$k['words']
  if ($wd -ne '' -and $null -ne $Table[[string]$k['id'] + '/' + $wd]) {
    $w = QacText $Table ([ordered]@{ id = [string]$k['id'] + '/' + $wd; status = $k['status'] }) $Where
    if ($w -ne '') { return $w }
  }
  $e = $null
  $v = [string]$k['variant']
  if ($v -ne '' -and $null -ne $Table[[string]$k['id'] + '/' + $v]) { $e = $Table[[string]$k['id'] + '/' + $v] } else { $e = $Table[[string]$k['id']] }
  for ($i = 0; $i -lt 4 -and ($e -is [System.Collections.IDictionary]); $i++) {
    if ($Where['mac'] -and $Where['old'] -and $null -ne $e['macOld']) { $e = $e['macOld'] }
    elseif ($Where['mac'] -and $null -ne $e['mac']) { $e = $e['mac'] }
    elseif (-not $Where['mac'] -and $null -ne $e['windows']) { $e = $e['windows'] }
    else { $e = $e[[string]$k['status']] }
  }
  if ($e -is [string]) { return $e }
  return ''
}
# JS qacWhere: the platform, and whether it is macOS 10.13 or older (no Software Update settings).
function QacWhere($s) {
  $mac = [bool](Q-True $s['isMac'])
  $old = $false
  if ($mac) { $key = QacMacKey $s['os']['version']; $old = (Q-True $key) -and (Q-CmpVer $key '10.14') -lt 0 }
  return @{ mac = $mac; old = [bool]$old }
}
# JS qacTitle: when the check is not fine, what is wrong (KB qacProblems), else its name.
function QacTitle($k, $Where) {
  if (QacIsBad $k['status']) { $p = QacText $script:KB['qacProblems'] $k $Where; if ($p -ne '') { return $p } }
  return $k['title']
}
# JS qacDetail: what was found, in the people's words; under a problem heading without a leading Yes/No.
function QacDetail($k) {
  if ($null -ne $k['plain']) { $v = Q-Str $k['plain'] } else { $v = Q-Str (QacOr $k['value'] '') }
  if (QacIsBad $k['status']) {
    $m = [regex]::Match($v, '^(yes|no)(?:[:,]\s*|$)',[System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant)
    if ($m.Success) {
      $v = $v.Substring($m.Length)
      if ($v.Length -gt 0) { $v = $v.Substring(0, 1).ToUpperInvariant() + $v.Substring(1) }
    }
  }
  return $v
}
# JS qacFix: what the app itself can do about a check that is not fine, with KB qacFixes' words; $null when nothing.
function QacFix($k) {
  $f = $k['fix']
  if ($null -eq $f -or @($f['items']).Count -eq 0) { return $null }
  $bad = QacIsBad $k['status']
  $ask = @($f['items'] | Where-Object { -not $_['kept'] }).Count
  # (A check that is fine because something is kept: its button is there to change that.)
  if (-not $bad -and $ask -eq @($f['items']).Count) { return $null }
  $w = $script:KB['qacFixes'][$f['kind']]
  $button = $w['button']['many']; if (-not $ask -or -not $bad) { $button = $w['words']['change'] } elseif ($ask -eq 1) { $button = $w['button']['one'] }
  return [ordered]@{ kind = $f['kind']; button = $button; title = $w['title']; text = $w['text']; yes = $w['yes']; words = $w['words']; items = @($f['items']) }
}
function QacCheckItem($k, $Where) {
  $help = ''; $kh = $script:KB['checkHelp']; if ($kh -is [System.Collections.IDictionary] -and (Q-True $kh[$k['id']])) { $help = $kh[$k['id']] }
  $action = ''
  if (QacIsBad $k['status']) { $action = QacText $script:KB['qacActions'] $k $Where }
  # variant: the kind of problem (KB "id/variant"), for the pages' own words; '' when none.
  $variant = ''; if (Q-True $k['variant']) { $variant = $k['variant'] }
  return [ordered]@{ id = $k['id']; status = $k['status']; title = (QacTitle $k $Where); detail = (QacDetail $k); explain = $help; action = $action; variant = $variant; fix = (QacFix $k) }
}

function Get-QacReportModel {
  param($Checks, $Updates, $Options)
  # The same results on every Windows: text compared and lower-cased (PowerShell's -match, -like,
  # ToLower, ...) as JavaScript does, not by the PC's language (see Q-Rx).
  return (Q-Invariant { QacReportModelCore $Checks $Updates $Options })
}
function QacReportModelCore($Checks, $Updates, $Options) {
  Initialize-QacEngine
  $all = QacRuns $Updates
  $all = Q-Sort $all { param($a, $b) (QacRunTime $a) - (QacRunTime $b) }
  $runs = @($all | Where-Object { -not (QacOnlyChoices $_) })
  $list = New-Object System.Collections.ArrayList
  foreach ($c in (Q-Arr $Checks)) {
    if ($c -is [System.Collections.IDictionary] -and $c['scan'] -is [System.Collections.IDictionary] -and $null -ne (QacTime $c['at'])) { [void]$list.Add($c) }
  }
  $sorted = Q-Sort ($list.ToArray()) { param($a, $b) (QacTime $a['at']) - (QacTime $b['at']) }
  # Options.Cache: a hashtable the caller keeps between calls; older checks are then computed once.
  # Options.kept: what the person chose to keep (kept.json's list).
  $keptList = $null; if ($Options -is [System.Collections.IDictionary]) { $keptList = $Options['kept'] }
  $cache = $null; if ($Options -is [System.Collections.IDictionary] -and $Options['Cache'] -is [hashtable]) { $cache = $Options['Cache'] }
  $done = New-Object System.Collections.ArrayList
  $lastIndex = $sorted.Count - 1
  for ($ci = 0; $ci -lt $sorted.Count; $ci++) {
    $c = $sorted[$ci]
    $t = QacTime $c['at']
    $ign = QacIgnoredPrograms $all $t
    $kept = QacKept $keptList $t
    $pc = Q-Str (QacOr (Q-Obj $c['scan']['device'])['key'] '')
    $key = [string]$c['at'] + '|' + [string]$c['scan']['collectedAt'] + '|' + (($ign | ForEach-Object { $_['name'] + '/' + $_['id'] }) -join ';') + '|' + ((@($kept.Keys) | Sort-Object) -join ';')
    if ($null -ne $cache -and $ci -lt $lastIndex -and $cache.ContainsKey($key)) {
      $hit = $cache[$key]
      [void]$done.Add([ordered]@{ at = $c['at']; t = $t; s = $null; ref = $null; cks = $hit['cks']; sc = $hit['sc']; key = $pc })
      continue
    }
    $s = QacPrepare $c['scan']
    $ref = Q-Date $s['collectedAt']; if ($null -eq $ref) { $ref = Q-Date $c['at'] }
    $s['ignored'] = $ign; $s['kept'] = $kept
    if ($ci -eq $lastIndex) { $s['keptNow'] = QacKept $keptList $null }
    $cks = QacChecks $s $ref
    $sc = QacScore $cks
    if ($null -ne $cache) { $cache[$key] = @{ cks = $cks; sc = $sc } }
    [void]$done.Add([ordered]@{ at = $c['at']; t = $t; s = $s; ref = $ref; cks = $cks; sc = $sc; key = $pc })
  }
  $history = New-Object System.Collections.ArrayList
  for ($i = 0; $i -lt $done.Count; $i++) {
    $c = $done[$i]
    $between = New-Object System.Collections.ArrayList
    if ($i -gt 0) { foreach ($r in $runs) { $rt = QacRunTime $r; if ($rt -gt $done[$i - 1]['t'] -and $rt -le $c['t']) { [void]$between.Add($r) } } }
    $open = New-Object System.Collections.ArrayList
    if ($c['sc']['fail']) { [void]$open.Add((Q-NumStr $c['sc']['fail']) + ' to fix') }
    if ($c['sc']['warn']) { [void]$open.Add((Q-NumStr $c['sc']['warn']) + ' to look at') }
    $sum = 'Nothing to look at'; if ($open.Count) { $sum = $open.ToArray() -join ', ' }
    if (@($between | Where-Object { QacRan $_ }).Count) { $sum += ' (after an update)' }
    [void]$history.Add([ordered]@{ kind = 'check'; at = $c['at']; score = $c['sc']['pct']; grade = $c['sc']['grade']; summary = $sum; t = $c['t']; rank = 0.0; i = 0.0 })
  }
  foreach ($r in $runs) {
    $at = $r['finishedAt']; if (-not (Q-True $at)) { $at = $r['startedAt'] }
    [void]$history.Add([ordered]@{ kind = 'update'; at = $at; summary = (QacRunLines $r)['summary']; t = (QacRunTime $r); rank = 1.0; i = 0.0 })
  }
  for ($i = 0; $i -lt $history.Count; $i++) { $history[$i]['i'] = [double]$i }
  $hs = Q-Sort ($history.ToArray()) { param($a, $b) $x = $b['t'] - $a['t']; if ($x -ne 0) { return $x }; $x = $a['rank'] - $b['rank']; if ($x -ne 0) { return $x }; return $a['i'] - $b['i'] }
  $hist = New-Object System.Collections.ArrayList
  foreach ($h in $hs) {
    if ($h['kind'] -ceq 'check') { [void]$hist.Add([ordered]@{ kind = 'check'; at = $h['at']; score = $h['score']; grade = $h['grade']; summary = $h['summary'] }) }
    else { [void]$hist.Add([ordered]@{ kind = 'update'; at = $h['at']; summary = $h['summary'] }) }
  }
  if ($done.Count -eq 0) {
    return [ordered]@{ version = 1.0; platform = ''; score = $null; grade = ''; headline = 'No check yet'; condition = ''; heldDownBy = @(); lastChecked = $null; computer = $null; counts = $null; attention = @(); optional = @(); sections = @(); programs = $null; changes = $null; history = $hist.ToArray() }
  }
  $cur = $done[$done.Count - 1]
  # The check before it of this same computer: the checks of an old one can come along to a new one.
  $prev = $null
  for ($i = $done.Count - 2; $i -ge 0 -and $null -eq $prev; $i--) { if ($done[$i]['key'] -eq '' -or $cur['key'] -eq '' -or $done[$i]['key'] -ceq $cur['key']) { $prev = $done[$i] } }
  $s = $cur['s']
  $left = 0
  foreach ($k in $cur['cks']) { if (QacIsBad $k['status']) { $left++ } }
  $g = $cur['sc']['grade']
  # The condition (its headline and the word beside the score) follows the grade: A or B good,
  # C fair, D or F poor. Without a score, fair while something is left to do.
  if ($g -ceq 'A' -or $g -ceq 'B') { $condition = 'good' } elseif ($g -ceq 'C') { $condition = 'fair' }
  elseif ($g -ceq 'D' -or $g -ceq 'F') { $condition = 'poor' } elseif ($left) { $condition = 'fair' } else { $condition = 'good' }
  $headKey = $condition
  if ($condition -ceq 'good') { $headKey = 'good'; if ($g -ceq 'A') { $headKey = 'great' }; if ($left -gt 1) { $headKey += 'Left' } }
  if ($left -eq 1) { $headKey += 'One' }
  $os = QacOsInfo $s $cur['ref']
  $name = QacDeviceName $s $cur['ref']
  $modelId = ''; if (Q-True $s['device']['modelId']) { $modelId = $s['device']['modelId'] }
  # attention: bad checks, fails first, then by weight, then report order
  $bad = New-Object System.Collections.ArrayList
  for ($i = 0; $i -lt $cur['cks'].Count; $i++) { if (QacIsBad $cur['cks'][$i]['status']) { [void]$bad.Add([ordered]@{ k = $cur['cks'][$i]; i = [double]$i }) } }
  $order = Q-Sort ($bad.ToArray()) {
    param($a, $b)
    if ($a['k']['status'] -cne $b['k']['status']) { if ($a['k']['status'] -ceq 'fail') { return -1 } else { return 1 } }
    $wa = 1.0; if (Q-True $script:WEIGHTS[$a['k']['id']]) { $wa = [double]$script:WEIGHTS[$a['k']['id']] }
    $wb = 1.0; if (Q-True $script:WEIGHTS[$b['k']['id']]) { $wb = [double]$script:WEIGHTS[$b['k']['id']] }
    if ($wb -ne $wa) { return $wb - $wa }
    return $a['i'] - $b['i']
  }
  $where = QacWhere $s
  $attention = New-Object System.Collections.ArrayList
  foreach ($x in $order) { [void]$attention.Add((QacCheckItem $x['k'] $where)) }
  # Extra steps that can be taken but are not expected (and not scored): encryption that is off or paused.
  $optional = New-Object System.Collections.ArrayList
  foreach ($k in $cur['cks']) {
    if (-not $script:QacUNSCORED.ContainsKey([string]$k['id']) -or ($k['status'] -cne 'info') -or -not ((Q-Test '^(off$|not turned on)' (Q-Str $k['value']) 'i') -or $k['variant'] -ceq 'suspended')) { continue }
    $help = ''; $kh = $script:KB['checkHelp']; if ($kh -is [System.Collections.IDictionary] -and (Q-True $kh[$k['id']])) { $help = $kh[$k['id']] }
    [void]$optional.Add([ordered]@{ id = $k['id']; title = $k['title']; detail = (QacDetail $k); explain = $help; action = (QacText $script:KB['qacActions'] $k $where) })
  }
  $sections = New-Object System.Collections.ArrayList
  foreach ($a in $script:AREAS) {
    $items = New-Object System.Collections.ArrayList
    foreach ($k in $cur['cks']) { if ($k['area'] -ceq $a[0]) { [void]$items.Add((QacCheckItem $k $where)) } }
    if ($items.Count) { [void]$sections.Add([ordered]@{ key = $a[0]; title = $a[1]; items = $items.ToArray() }) }
  }
  $review = QacAppReview $s
  $total = 0; foreach ($a in $s['software']['apps']) { if (($null -eq $a['bundleId'] -and $null -eq $a['signer']) -or -not (QacIsSystemApp $a)) { $total++ } }
  $flagged = New-Object System.Collections.ArrayList
  # Only a part of a remote-control program was found (the check of them says so): there is nothing to uninstall.
  $partOnly = $false; foreach ($k in $cur['cks']) { if ($k['id'] -ceq 'remote-tools' -and "$($k['words'])" -clike '*leftover') { $partOnly = $true } }
  $wh = 'computer'; if ($s['isMac']) { $wh = 'Mac' }
  $partWhy = 'It is not installed, but part of it still starts with the ' + $wh + '. If you do not know who put it there, ask someone who knows ' + $wh + 's to remove what is left.'
  foreach ($x in $review) {
    $why = $x['why']; if ($partOnly -and $x['kind'] -ceq 'remote' -and $x['leftover']) { $why = $partWhy }
    [void]$flagged.Add([ordered]@{ name = $x['name']; version = $x['version']; kind = $x['kind']; verdict = $x['verdict']; why = $why })
  }
  $left2 = New-Object System.Collections.ArrayList
  foreach ($x in $s['ignored']) { [void]$left2.Add($x['name']) }
  $programs = [ordered]@{ total = [double]$total; flagged = $flagged.ToArray(); leftAlone = $left2.ToArray() }
  $changes = $null
  if ($null -ne $prev) {
    $between = New-Object System.Collections.ArrayList
    foreach ($r in $runs) { $rt = QacRunTime $r; if ($rt -gt $prev['t'] -and $rt -le $cur['t']) { [void]$between.Add($r) } }
    $was = @{}; foreach ($k in $prev['cks']) { $was[$k['id']] = $k }
    $now = @{}; foreach ($k in $cur['cks']) { $now[$k['id']] = $k }
    $updated = New-Object System.Collections.ArrayList
    foreach ($r in $between) { foreach ($x in (QacRunLines $r)['updated']) { [void]$updated.Add($x) } }
    # Every change that moves the score is named, in one list each (as engine.js):
    # fixed: a problem that is now fine. Not one that is fine only because the person chose "Ignore"
    # (leftAlone: it is still there without that choice), and not a browser whose only problem was
    # an update that this check could not look for (notCounted).
    $bare = $cur['cks']
    if ((Q-Arr $s['ignored']).Count -gt 0 -or $s['kept'].Count) { $sb = QacClone $s; $sb['ignored'] = [object[]]@(); $sb['kept'] = @{}; $bare = QacChecks $sb $cur['ref'] }
    $still = @{}; foreach ($k in $bare) { if (QacIsBad $k['status']) { $still[$k['id']] = $true } }
    $scored = { param($k) return ((-not $script:QacUNSCORED.ContainsKey([string]$k['id'])) -and ($k['status'] -ceq 'pass' -or (QacIsBad $k['status']))) }
    # The same browsers at the same versions, but their update could not be looked for this time.
    $unsure = {
      param($k)
      if ($k['id'] -cne 'browsers') { return $false }
      $wk = $was[$k['id']]; $nk = $now[$k['id']]
      return ((QacIsTrue $wk['updOnly']) -and (QacIsTrue $nk['unsure']) -and ((QacBrString $wk['value']).Replace(' (update available)', '') -ceq $nk['value']))
    }
    # A worse or better kind of the same problem (warn to fail, or a lower or higher score limit).
    $limit = {
      param($k)
      $key = $k['status']; if ($k['id'] -ceq 'os-support') { $key = $k['level'] }
      $h = $null
      if ($script:QacCAPS.ContainsKey([string]$k['id']) -and $null -ne $key -and $script:QacCAPS[[string]$k['id']].ContainsKey([string]$key)) { $h = $script:QacCAPS[[string]$k['id']][[string]$key] }
      if ($null -ne $h -and -not (QacIsTrue $k['nocap'])) { return [double]$h[0] }
      return 101.0
    }
    $rank = { param($k) if ($k['status'] -ceq 'fail') { return 2 } return 1 }
    $toPass = New-Object System.Collections.ArrayList
    foreach ($k in $prev['cks']) { if ((QacIsBad $k['status']) -and $now.ContainsKey($k['id']) -and ($now[$k['id']]['status'] -ceq 'pass')) { [void]$toPass.Add($k) } }
    $fixed = New-Object System.Collections.ArrayList; $leftAlone = New-Object System.Collections.ArrayList; $unsureL = New-Object System.Collections.ArrayList
    foreach ($k in $toPass) {
      # By the check's name; but old programs by the problem that it was (an old WinRAR never "no longer gets security fixes").
      $nm = $k['title']; if ($k['id'] -ceq 'old-software') { $nm = QacTitle $k $where }
      if ($still.ContainsKey($k['id'])) { [void]$leftAlone.Add($nm) }
      elseif (& $unsure $k) { [void]$unsureL.Add($k['title']) }
      else { [void]$fixed.Add($nm) }
    }
    $newp = New-Object System.Collections.ArrayList
    $worse = New-Object System.Collections.ArrayList; $better = New-Object System.Collections.ArrayList
    # Anything that is a problem now and was not one before (fine, a note, unknown or not checked),
    # under the same heading as in "what needs attention": the check's name says what is wanted.
    foreach ($k in $cur['cks']) {
      if (-not (QacIsBad $k['status'])) { continue }
      if (-not ($was.ContainsKey($k['id']) -and (QacIsBad $was[$k['id']]['status']))) { [void]$newp.Add((QacTitle $k $where)); continue }
      $wk = $was[$k['id']]
      $ra = & $rank $k; $rb = & $rank $wk
      $la = & $limit $k; $lb = & $limit $wk
      if ($ra -gt $rb -or ($ra -eq $rb -and $la -lt $lb)) { [void]$worse.Add((QacTitle $k $where)) }
      elseif ($ra -lt $rb -or ($ra -eq $rb -and $la -gt $lb)) { [void]$better.Add((QacTitle $k $where)) }
    }
    # Counted in the score before (fine or a problem), not this time: unknown, only a note now (info),
    # or not part of this check; and a browser whose update could not be looked for.
    $notCounted = New-Object System.Collections.ArrayList
    foreach ($k in $prev['cks']) { if ((& $scored $k) -and -not ($now.ContainsKey($k['id']) -and (& $scored $now[$k['id']]))) { [void]$notCounted.Add($k['title']) } }
    foreach ($x in $unsureL) { [void]$notCounted.Add($x) }
    # Not counted before (unknown, a note, or not part of that check), and fine this time.
    $nowCounted = New-Object System.Collections.ArrayList
    foreach ($k in $cur['cks']) { if ($k['status'] -ceq 'pass' -and -not $script:QacUNSCORED.ContainsKey([string]$k['id']) -and -not ($was.ContainsKey($k['id']) -and (& $scored $was[$k['id']]))) { [void]$nowCounted.Add($k['title']) } }
    $changes = [ordered]@{
      from = $prev['at']; afterUpdate = (@($between | Where-Object { QacRan $_ }).Count -gt 0)
      scoreBefore = $prev['sc']['pct']; scoreAfter = $cur['sc']['pct']; gradeBefore = $prev['sc']['grade']; gradeAfter = $cur['sc']['grade']
      fixed = $fixed.ToArray(); newProblems = $newp.ToArray(); worse = $worse.ToArray(); better = $better.ToArray(); leftAlone = $leftAlone.ToArray()
      notCounted = $notCounted.ToArray(); nowCounted = $nowCounted.ToArray(); stillOpen = [double]$left; updated = $updated.ToArray()
    }
  }
  if ($s['isMac']) { $platform = 'mac' } else { $platform = 'windows' }
  $sc = $cur['sc']
  return [ordered]@{
    version = 1.0; platform = $platform
    score = $sc['pct']; grade = $g; headline = $script:QAC_HEADLINE[$headKey]; condition = $condition
    heldDownBy = $sc['holds']; lastChecked = $cur['at']
    computer = [ordered]@{ name = $name; model = $modelId; os = $os['label'] }
    counts = [ordered]@{ pass = $sc['pass']; warn = $sc['warn']; fail = $sc['fail']; info = $sc['info']; unknown = $sc['unknown'] }
    attention = $attention.ToArray(); optional = $optional.ToArray(); sections = $sections.ToArray(); programs = $programs; changes = $changes; history = $hist.ToArray()
  }
}

# Loads the rules (shared\kb.json, next to this file's folder: qac\shared installed, apps\shared in the repository) once.
function Initialize-QacEngine([string]$KbPath = '') {
  if ($null -ne $script:KB -and $KbPath -eq '') { return }
  if ($KbPath -eq '') { $KbPath = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'shared') 'kb.json' }
  Q-LoadKb $KbPath
}

# The report model from the app's data folder: checks\<yyyy-MM-dd HHmmss>\scan.json (each scan's
# collectedAt is its time; the folder name, read as local time, when that is missing), update.json
# ({version:1, runs:[...]}) and kept.json ({version:1, kept:[...]}). A scan or file that cannot be read is skipped.
function Get-QacReportModelFromDataDir([string]$DataDir) {
  $checks = New-Object System.Collections.ArrayList
  $dir = Join-Path $DataDir 'checks'
  if (Test-Path -LiteralPath $dir) {
    foreach ($d in (Get-ChildItem -LiteralPath $dir -Directory)) {
      $f = Join-Path $d.FullName 'scan.json'
      if (-not (Test-Path -LiteralPath $f)) { continue }
      try {
        $scan = Q-FromJson ([System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8))
        $at = $scan['collectedAt']
        if (-not (Q-True $at)) {
          $dt = [datetime]::MinValue
          if ([datetime]::TryParseExact($d.Name, 'yyyy-MM-dd HHmmss', $script:Inv, [System.Globalization.DateTimeStyles]::AssumeLocal, [ref]$dt)) { $at = $dt.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $script:Inv) }
        }
        if (Q-True $at) { [void]$checks.Add([ordered]@{ at = $at; scan = $scan }) }
      } catch { }
    }
  }
  $updates = $null
  $uf = Join-Path $DataDir 'update.json'
  if (Test-Path -LiteralPath $uf) { try { $updates = Q-FromJson ([System.IO.File]::ReadAllText($uf, [System.Text.Encoding]::UTF8)) } catch { } }
  $kept = $null
  $kf = Join-Path $DataDir 'kept.json'
  if (Test-Path -LiteralPath $kf) { try { $kept = (Q-FromJson ([System.IO.File]::ReadAllText($kf, [System.Text.Encoding]::UTF8)))['kept'] } catch { } }
  return Get-QacReportModel -Checks $checks.ToArray() -Updates $updates -Options @{ kept = $kept }
}

