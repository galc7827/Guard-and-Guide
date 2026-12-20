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
    foreach ($k in $v.Keys) { $o[[string]$k] = Q-Convert $v[$k] }
    return $o
  }
  if ($v -is [System.Array] -or $v -is [System.Collections.IList]) {
    $list = New-Object System.Collections.ArrayList
    foreach ($x in $v) { [void]$list.Add((Q-Convert $x)) }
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
function Q-Lc($s) { if ($null -eq $s) { return '' } return ([string]$s).ToLowerInvariant() }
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
function Q-DayMs([DateTime]$d) { return (New-Object DateTime $d.Year, $d.Month, $d.Day, 0, 0, 0, ([DateTimeKind]::Local)) }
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
function Q-Ago($d, $ref) {
  $d = Q-Date $d
  $r = Q-Date $ref
  if ($null -eq $r) { $r = Get-Date }
  if ($null -eq $d) { return '' }
  $n = Q-Round ((((Q-DayMs $r).Ticks - (Q-DayMs $d).Ticks) / 864000000000.0))
  if ($n -lt 1) { return 'today' }
  if ($n -lt 2) { return 'yesterday' }
  if ($n -lt 45) { return (Q-NumStr $n) + ' days ago' }
  if ($n -lt 548) { return (Q-NumStr (Q-Round ($n / 30.4))) + ' months ago' }
  return (Q-NumStr (Q-Round ($n / 365))) + ' years ago'
}
# Days between two dates as JS (ref - d) / DAY (fractional).
function Q-DaysBetween($ref, $d) { return ((Q-Ms $ref) - (Q-Ms $d)) / 86400000.0 }

# ---- versions, lists, text
function Q-CmpVer($a, $b) {
  $pa = @([regex]::Split((Q-Str $a), '[^0-9]+') | Where-Object { $_ -ne '' } | ForEach-Object { [double]$_ })
  $pb = @([regex]::Split((Q-Str $b), '[^0-9]+') | Where-Object { $_ -ne '' } | ForEach-Object { [double]$_ })
  $n = [math]::Max($pa.Count, $pb.Count)
  for ($i = 0; $i -lt $n; $i++) {
    $x = 0.0; if ($i -lt $pa.Count) { $x = $pa[$i] }
    $y = 0.0; if ($i -lt $pb.Count) { $y = $pb[$i] }
    if ($x -ne $y) { if ($x -lt $y) { return -1 } else { return 1 } }
  }
  return 0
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
  $c = [string]::CompareOrdinal($x.ToLowerInvariant(), $y.ToLowerInvariant())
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
  $s['isMac'] = ($s['platform'] -ceq 'macos')

  $st = $s['storage']['system']
  if ($null -eq (Q-Num $st['sizeGB']) -and $null -ne (Q-Num $st['sizeKB'])) { $st['sizeGB'] = (Q-Num $st['sizeKB']) / 1048576 }
  if ($null -eq (Q-Num $st['freeGB']) -and $null -ne (Q-Num $st['freeKB'])) { $st['freeGB'] = (Q-Num $st['freeKB']) / 1048576 }
  if ($null -eq (Q-Num $st['diskSizeGB']) -and $null -ne (Q-Num $st['diskBytes'])) { $st['diskSizeGB'] = (Q-Num $st['diskBytes']) / 1e9 }

  $l = New-Object System.Collections.ArrayList
  foreach ($p in $s['updates']['pending']) {
    $n = [ordered]@{}
    if ($p -is [string]) { $n['title'] = $p; [void]$l.Add($n); continue }
    $t = $null
    if ($p -is [System.Collections.IDictionary]) {
      foreach ($k in $p.Keys) { $n[[string]$k] = $p[$k] }
      $t = $p['title']
      if (-not (Q-True $t)) { $t = $p['label'] }
    }
    elseif ($p -is [object[]]) { for ($i = 0; $i -lt $p.Count; $i++) { $n[[string]$i] = $p[$i] } }
    if (-not (Q-True $t)) { $t = '' }
    $n['title'] = $t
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
    return [ordered]@{ id = $id; name = $name; maxOS = $m[1]; note = $note; appleSilicon = $false }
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
  $ent = (-not $ltsc) -and (Q-Test 'enterprise|education' $ed '')
  $isHome = (Q-Test '\bhome\b|^core' $ed '')
  $endSpec = $rel['end']
  if ($ltsc -and (Q-True $rel['ltscEnd'])) { $endSpec = $rel['ltscEnd'] }
  elseif ($ent -and (Q-True $rel['entEnd'])) { $endSpec = $rel['entEnd'] }
  return [ordered]@{ rel = $rel; newer = $newer; ltsc = $ltsc; ent = $ent; home = $isHome; endSpec = $endSpec; build = $build }
}

function QacCpuWin11($cpu) {
  $c = Q-Lc $cpu
  $c = [regex]::Replace($c, ('\(r\)|\(tm\)|' + [char]0xAE + '|' + [char]0x2122), '')
  $c = [regex]::Replace($c, '\s+', ' ')
  if ($c -eq '') { return $null }
  if (Q-Test 'core ultra|snapdragon|ryzen ai|qualcomm|apple m[0-9]' $c '') { return $true }
  if ((Q-Test 'intel.*core [3579] [0-9]{3}[a-z]' $c '') -or (Q-Test '\b(n100|n200|n95|n97|n150|n250|n300|n305|n355)\b' $c '')) { return $true }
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
  $m = [regex]::Match($c, 'ryzen.*?\b([0-9])[0-9]{3}[a-z]*\b')
  if ($m.Success) { return ([int]$m.Groups[1].Value -ge 2) }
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
  if ((QacIsFalse $tpm['present']) -and $cpuTrue) { $noTpm = $script:TPM_OFF_TEXT }
  $indl = New-Object System.Collections.ArrayList
  foreach ($i in (Q-Arr $s['win11']['indicators'])) { if (($i -is [System.Collections.IDictionary]) -and ((Q-True $i['upgEx']) -or (Q-True $i['redReason']))) { [void]$indl.Add($i) } }
  if ($indl.Count -gt 0) {
    $sorted = Q-Sort $indl.ToArray() { param($a, $b) $x = (QacIndicatorRank $a['key']) - (QacIndicatorRank $b['key']); if ($x -ne 0) { return $x }; Q-LocaleCmp $a['key'] $b['key'] }
    $latest = $sorted[$sorted.Count - 1]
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
  if ($null -ne $disk -and $disk -lt 60) { [void]$blockers.Add('drive smaller than 64 GB') }
  if ($cpuFalse) {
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
    $lic = $false
    foreach ($l in (Q-Arr $s['os']['esuLicenses'])) { if (($l -is [System.Collections.IDictionary]) -and (Q-True $l['licensed'])) { $lic = $true; break } }
    if ($support['state'] -ceq 'no' -and (Q-True $rel['esuEnd']) -and ((-not $w['ent'] -and -not $w['ltsc']) -or $lic)) {
      $esuEnd = Q-EndOf $rel['esuEnd']
      $last = Q-Date $s['updates']['lastInstalled']
      $active = $lic
      if (-not $active -and $null -ne $last) {
        $re = Q-EndOf $rel['end']; $reMs = 0.0; if ($null -ne $re) { $reMs = Q-Ms $re }
        $active = ((Q-Ms $last) -gt $reMs) -and (((Q-Ms $ref) - (Q-Ms $last)) / 86400000.0 -le 75)
      }
      if ((Q-Ms $ref) -le (Q-Ms $esuEnd)) {
        $st = 'no'; if ($active) { $st = 'esu' }
        $support = [ordered]@{ state = $st; text = (Q-FmtEnd $rel['end']); esuText = (Q-FmtEnd $rel['esuEnd']); esuAvailable = $true }
      }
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
  if (Q-Test 'system manufacturer|to be filled|default string|^o\.?e\.?m' $v 'i') { return '' }
  return ([regex]::Replace($v, ',?\s+(inc\.?|corporation|corp\.?|co\.,? ?ltd\.?|ltd\.?|llc)$', '', 'IgnoreCase')).Trim()
}
# The `name` field of deviceSummary.
function QacDeviceName($s, $ref) {
  if (Q-True $s['isMac']) { return (QacMacModel $s)['name'] }
  $mk = QacVendor $s['device']['manufacturer']
  $md = (Q-Str (Q-OrEmpty $s['device']['model'])).Trim()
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

function QacAllNames($s) {
  $out = New-Object System.Collections.ArrayList
  $sw = Q-Obj $s['software']
  foreach ($a in (Q-Arr $sw['apps'])) { $n = $a['name']; if (Q-True $n) { [void]$out.Add($n) } }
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
function QacFindDefs($s, $defs) {
  $names = QacAllNames $s
  $out = New-Object System.Collections.ArrayList
  foreach ($d in (Q-Arr $defs)) { if ($null -ne (QacFirst $names $d[1])) { [void]$out.Add($d[0]) } }
  return ,($out.ToArray())
}
function QacRemoteTools($s) { $r = QacFindDefs $s $script:KB['remoteTools']; return ,$r }

function QacOldSoftware($s) {
  $found = New-Object System.Collections.ArrayList
  $sw = Q-Obj $s['software']
  $apps = Q-Arr $sw['apps']
  foreach ($def in (Q-Arr $script:KB['oldSoftware'])) {
    if ((Q-True $def['platform']) -and $def['platform'] -ne $s['platform']) { continue }
    $app = $null
    foreach ($a in $apps) {
      if (QacHit $def['re'] $a['name']) {
        if ((-not (Q-True $def['minVersion'])) -or ((Q-True $a['version']) -and (Q-CmpVer $a['version'] $def['minVersion']) -lt 0)) { $app = $a; break }
      }
    }
    if ($null -ne $app) {
      $ver = ''; if (Q-True $app['version']) { $ver = $app['version'] }
      [void]$found.Add([ordered]@{ name = $def['name']; app = $app['name']; version = $ver; why = $def['why'] })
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
# Programs the person chose to leave as they are.
function QacIsIgnored($s, $x) {
  foreach ($i in (Q-Arr $s['ignored'])) { if (QacSameProgram $x $i) { return $true } }
  return $false
}

function QacBackupApps($s) {
  $sw = Q-Obj $s['software']
  $names = New-Object System.Collections.ArrayList
  foreach ($a in (Q-Arr $sw['apps'])) { [void]$names.Add($a['name']) }
  $names = $names.ToArray()
  $out = New-Object System.Collections.ArrayList
  foreach ($re in (Q-Arr $script:KB['backupApps'])) {
    $m = QacFirst $names $re
    if (Q-True $m) { [void]$out.Add($m) }
  }
  return ,($out.ToArray())
}

function QacIsSystemApp($a) {
  # Apple's own apps, and QAC Mac Guardian itself, also by its name before 2.0.0 (as engine.js isSystemApp).
  return ((Q-Test '^com\.apple\.' (Q-Str-Or $a['bundleId']) '') -or $a['signer'] -ceq 'Apple' -or
    ($a['bundleId'] -is [string] -and $a['bundleId'] -ceq 'com.qac.macupdater' -and $a['name'] -is [string] -and ($a['name'] -ceq 'QAC Mac Guardian' -or $a['name'] -ceq 'QAC Mac Updater')))
}
function Q-Str-Or($v) { if (Q-True $v) { return $v } return '' }
# "Uninstall Torch" or "Torch Uninstaller" beside Torch: part of that app (as engine.js uninstallerOf).
function QacUninstallerOf($a, $apps) {
  $m = [regex]::Match((Q-Str $a['name']).Trim(), '^(?:uninstall(?:er)?\s+(.+?)|(.+?)\s+uninstall(?:er)?)$', 'IgnoreCase')
  if (-not $m.Success) { return $null }
  $base = $(if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }).ToLowerInvariant()
  foreach ($b in $apps) { if ((-not [object]::ReferenceEquals($b, $a)) -and (Q-Str $b['name']).ToLowerInvariant() -ceq $base) { return $b } }
  return $null
}

# The last result is kept for the same scan object: checks and the report model both ask for it.
$script:QacReviewFor = $null
$script:QacReviewIgn = $null
$script:QacReviewOut = $null
function QacAppReview($s) {
  if ([object]::ReferenceEquals($s, $script:QacReviewFor) -and [object]::ReferenceEquals($s['ignored'], $script:QacReviewIgn)) { return ,$script:QacReviewOut }
  $r = QacAppReviewCore $s
  $script:QacReviewFor = $s; $script:QacReviewIgn = $s['ignored']; $script:QacReviewOut = $r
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
    if ($taken.ContainsKey($key)) { return }
    $taken[$key] = $true
    $ver = ''; if (($null -ne $a) -and (Q-True $a['version'])) { $ver = Q-Str $a['version'] }
    [void]$items.Add([ordered]@{ name = $nm; version = $ver; kind = $kind; verdict = $verdict; why = $why })
  }
  $appFor = {
    param($re)
    foreach ($a in $apps) { if (QacHit $re $a['name']) { return $a } }
    return $null
  }
  $names = QacAllNames $s
  foreach ($d in (Q-Arr $script:KB['pups'])) {
    if ($null -ne (QacFirst $names $d[1])) { & $push (& $appFor $d[1]) $d[0] 'pup' 'remove' 'slows the computer down, shows ads or pushes paid upgrades' }
  }
  foreach ($d in (Q-Arr $script:KB['remoteTools'])) {
    if ($null -ne (QacFirst $names $d[1])) { & $push (& $appFor $d[1]) $d[0] 'remote' 'ask' 'lets someone control the computer from far away. Scammers use these' }
  }
  $old = QacOldSoftware $s
  foreach ($o in $old) {
    $def = $null
    foreach ($d in (Q-Arr $script:KB['oldSoftware'])) { if ($d['name'] -ceq $o['name']) { $def = $d; break } }
    $ap = $null
    foreach ($a in $apps) { if ($a['name'] -ceq $o['app']) { $ap = $a; break } }
    $verdict = 'remove'; if (($null -ne $def) -and (Q-True $def['update'])) { $verdict = 'update' }
    & $push $ap $o['name'] 'old' $verdict $o['why']
  }
  $flags = Q-Arr $script:KB['appFlags']
  foreach ($a in $apps) {
    if (QacIsSystemApp $a) { continue }
    if ($isMac -and ($null -ne (QacUninstallerOf $a $apps))) { continue }
    $f = $null
    foreach ($x in $flags) { if (QacHit $x[1] $a['name']) { $f = $x; break } }
    if ($null -ne $f) { & $push $a $a['name'] 'flag' $f[2] $f[3] }
    elseif ($isMac -and $a['signer'] -ceq 'unsigned') { & $push $a $a['name'] 'unknown' 'ask' 'not signed by a known developer, so the Mac cannot check who made it' }
    elseif ($isMac -and $a['signer'] -ceq 'Developer build') { & $push $a $a['name'] 'unknown' 'ask' 'a test version, not a normal release' }
    elseif ((-not $isMac) -and ((Q-Str (Q-Str-Or $a['publisher'])).Trim() -eq '') -and -not (Q-Test '^microsoft\b' $a['name'] 'i')) { & $push $a $a['name'] 'unknown' 'ask' 'no maker is listed, so it is not clear where it came from' }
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

function QacAppUpdateReview($s) {
  $sw = Q-Obj $s['software']
  $u = $sw['appUpdates']
  if (-not (Q-True $u)) { return $null }
  $u = Q-Obj $u
  $uTool = $u['tool']
  $mac = (Q-True $s['isMac']) -or $uTool -ceq 'homebrew' -or $uTool -ceq 'index'
  $list = New-Object System.Collections.ArrayList
  foreach ($x in (Q-Arr $u['list'])) {
    if (-not ($x -is [System.Collections.IDictionary])) { continue }
    if (-not (Q-True $x['name'])) { continue }
    $id = $x['id']; if (-not (Q-True $id)) { $id = $x['name'] }
    $ver = ''; if (Q-True $x['version']) { $ver = $x['version'] }
    $av = ''; if (Q-True $x['available']) { $av = $x['available'] }
    $kind = $null
    if (($x['kind'] -is [string]) -and (('formula', 'cask', 'app') -ccontains $x['kind'])) { $kind = $x['kind'] }
    elseif ($mac -and $uTool -ceq 'homebrew') { $kind = 'cask' }
    $item = [ordered]@{
      name = (Q-Replace (Q-Str $x['name']) '\u2026\z' '...')
      id = (Q-Str $id); version = (Q-Str $ver); available = (Q-Str $av); kind = $kind
    }
    if (-not (QacIsIgnored $s $item)) { [void]$list.Add($item) }
  }
  $tool = $null
  if (($uTool -is [string]) -and (('homebrew', 'index', 'winget') -ccontains $uTool)) { $tool = $script:QacAppUpdTools[$uTool] }
  if (-not (Q-True $tool)) { if ($mac) { $tool = $script:QacAppUpdTools['homebrew'] } else { $tool = $script:QacAppUpdTools['winget'] } }
  $detail = QacUpdText $u['detail'] 200
  $reason = $null; if (Q-True $u['reason']) { $reason = Q-Str $u['reason'] }
  return [ordered]@{ tool = $tool; mac = $mac; checked = ($u['checked'] -eq $true -and $u['checked'] -is [bool]); reason = $reason; detail = $detail; list = $list.ToArray() }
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
function QacBrLc($x) { return (Q-Str $x).ToLowerInvariant() }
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
    if ($seen.ContainsKey($k)) { continue }
    $seen[$k] = $true
    $ver = ''; if (Q-True $e['version']) { $ver = Q-Str $e['version'] }
    [void]$items.Add([ordered]@{ name = $name; version = $ver; kind = 'addon'; verdict = $verdict; why = $why; where = $where; off = ($e['enabled'] -is [bool] -and $e['enabled'] -eq $false); key = (QacExtKey $e) })
  }
  return ,($items.ToArray())
}
function QacNotifyReview($s) {
  $knownPat = [string]$script:KB['notifyKnown']
  $out = New-Object System.Collections.ArrayList
  foreach ($p in (Q-Arr $s['software']['browserProfiles'])) {
    foreach ($h in (Q-Arr $p['notifications'])) {
      if (($h -is [string]) -and $h.Length -gt 0) {
        [void]$out.Add([ordered]@{ host = $h; where = (QacWhereLabel $s $p); browser = (QacBrowserShort $p['browser']); known = (Q-Test $knownPat $h 'i') })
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
  @('Quad9', '^(9\.9\.9\.(9|10|11)|149\.112\.112\.(112|10|11)|2620:fe::(fe|9|10|11))\z', $true),
  @('OpenDNS', '^(208\.67\.(222|220)\.(222|220|123)|2620:119:(35|53)::(35|53))\z', $true),
  @('AdGuard DNS', '^94\.140\.1[45]\.(1[456]|140|141)\z', $false),
  @('CleanBrowsing', '^185\.228\.16[89]\.\d+\z', $false),
  @('NextDNS', '^45\.90\.(28|30)\.\d+\z', $false),
  @('Control D', '^76\.76\.(2|10)\.\d+\z', $false)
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
  $on = ($px['enabled'] -is [bool] -and $px['enabled'] -eq $true) -or ($pxPac -ne '')
  $proxy = $null
  if ($on) {
    if ($pxServer -ne '') { $proxy = $pxServer } elseif ($pxPac -ne '') { $proxy = $pxPac } else { $proxy = 'a proxy' }
  }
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
    if ((Q-Str $os['support']['state']) -ceq 'no') { $out['state'] = 'frozen'; $out['note'] = 'no longer updated on ' + (Q-Str $os['short']) }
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
      if ($behind -gt 26) { $out['state'] = 'old'; $out['note'] = 'very old ESR version; update it' }
    } elseif ($behind -gt 3) {
      $out['state'] = 'old'
      $out['note'] = 'about ' + (Q-NumStr $behind) + ' versions behind (current is about ' + (Q-NumStr $expected) + ')'
    }
  }
  return $out
}

$script:BROWSER_IDS = @{ 'Google Chrome' = @('google.chrome', 'google-chrome'); 'Microsoft Edge' = @('microsoft.edge', 'microsoft-edge');
  'Mozilla Firefox' = @('mozilla.firefox', 'mozilla.firefox.esr', 'firefox', 'firefox@esr'); 'Brave' = @('brave.brave', 'brave-browser') }
function QacIsBrowserEntry($b, $x) {
  $n = QacBrLc $x['name']; $full = QacBrLc $b['name']; $short = QacBrLc $b['short']
  $ids = $script:BROWSER_IDS[(Q-Str $b['name'])]
  if ($null -ne $ids -and (Q-IndexOf $ids (QacBrLc $x['id'])) -ge 0) { return $true }
  if ($n -ceq $full -or $n -ceq $short -or $n -ceq ($short + ' browser')) { return $true }
  if ($n.StartsWith($full, [StringComparison]::Ordinal)) {
    $rest = $n.Substring($full.Length)
    if ($rest.Length -gt 0 -and (QacBrTest '^[^a-z0-9]' $rest $false)) { return $true }
  }
  return $false
}
function QacBrowserUpdate($b, $list) {
  $bv = (Q-Str $b['version']).Split(' ')[0]
  foreach ($x in (Q-Arr $list)) {
    if ((QacIsBrowserEntry $b $x) -and (Q-True $x['available']) -and (QacBrTest '^\d' $x['available'] $false) -and ((Q-CmpVer $x['available'] $bv) -gt 0)) { return $x }
  }
  return $null
}
function QacBrowserReview($s, $ref, $os) {
  $s2 = [ordered]@{}
  foreach ($k in $s.Keys) { $s2[$k] = $s[$k] }
  $s2['ignored'] = [object[]]@()
  $au = QacAppUpdateReview $s2
  $res = New-Object System.Collections.ArrayList
  foreach ($b in (Q-Arr $s['software']['browsers'])) {
    $out = QacBrowserStatus $s $b $ref $os
    $up = $null
    if (($out['state'] -ceq 'ok') -and $null -ne $au -and ($au['checked'] -eq $true)) { $up = QacBrowserUpdate $out $au['list'] }
    if ($null -ne $up) { $out['state'] = 'update'; $out['note'] = 'version ' + (Q-Str $up['available']) + ' is ready to install' }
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
  'disk-health' = @{ 'fail' = @(39.0, 'the drive is failing'); 'warn' = @(69.0, 'the drive is showing signs of trouble') }
  'updates-auto' = @{ 'fail' = @(59.0, 'automatic updates are turned off') }
  'updates-recent' = @{ 'fail' = @(59.0, 'no system updates have been installed for months') }
  'backup' = @{ 'fail' = @(74.0, 'there is no backup') }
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
  return [regex]::IsMatch($h, '^(8024402c|80072ee7|80072efd|80072ee2|80072efe|80072f8f|80240438|80244007|80244010|80244016|80244017|8024401b|8024401c|80244022|8024402f)$')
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
    return ('Nothing to do (left as they are, by choice: ' + (Q-JoinList ($names.ToArray())) + ')')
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

  # System & updates
  $support = Q-Obj $os['support']
  $st0 = $support['state']
  $status0 = 'unknown'
  if ($st0 -ceq 'yes') { $status0 = 'pass' } elseif ($st0 -ceq 'ending') { $status0 = 'warn' } elseif ($st0 -ceq 'esu') { $status0 = 'warn' } elseif ($st0 -ceq 'no') { $status0 = 'fail' }
  QacAdd $out 'os-support' 'system' 'System still gets security fixes' $status0 ((Q-Str $os['label']) + ': ' + (QacSupportText $os))
  $rel = $os['rel']
  $sysName = $null
  if ((Q-True $rel) -and (Q-True $rel['product'])) { $sysName = $rel['product'] } elseif (Q-True $os['short']) { $sysName = $os['short'] } else { $sysName = $os['label'] }
  $last0 = $out[$out.Count - 1]
  $last0['level'] = $st0
  if ($st0 -ceq 'no') { $last0['hold'] = (Q-Str $sysName) + ' no longer gets security fixes' }
  elseif ($st0 -ceq 'esu') { $last0['hold'] = (Q-Str $sysName) + ' only gets extended security fixes, until ' + (Q-Str $support['esuText']) }
  elseif ($st0 -ceq 'ending') { $last0['hold'] = (Q-Str $sysName) + ' stops getting security fixes on ' + (Q-Str $support['text']) }
  else { $last0['hold'] = '' }
  # The QAC apps head and advise each kind of problem in its own words (KB qacProblems/qacActions "id/variant").
  $up0 = Q-Obj $os['upgrade']
  if ($st0 -ceq 'esu') { $last0['variant'] = 'esu' }
  elseif ($mac -and $st0 -ceq 'no' -and (Q-True $up0['known']) -and ((Q-True $up0['atNewest']) -or ((Q-Obj $up0['targetSupport'])['state'] -ceq 'no'))) { $last0['variant'] = 'last' }

  $osTitle = 'Newest system this computer can run'
  if ($mac) {
    $up = Q-Obj $os['upgrade']
    if (-not (Q-True $up['known'])) { QacAdd $out 'os-latest' 'system' $osTitle 'unknown' ('Model ' + (Q-Str (QacOr $device['modelId'] '?')) + ' is not in this app''s list') }
    # Past the newest Apple supports on this model: installed with a patcher.
    elseif ((Q-True $up['atNewest']) -and (Q-CmpVer $os['key'] $up['target']) -gt 0) { QacAdd $out 'os-latest' 'system' $osTitle 'pass' ('Yes: it runs ' + (Q-Str $os['label']) + ', newer than Apple supports on this Mac') }
    elseif (Q-True $up['atNewest']) { QacAdd $out 'os-latest' 'system' $osTitle 'pass' ('Yes: ' + (Q-Str $up['targetName']) + ' is the newest for this Mac') }
    else {
      $either = ''; if ((Q-Obj $up['targetSupport'])['state'] -ceq 'no') { $either = ' (it no longer gets security fixes either)' }
      QacAdd $out 'os-latest' 'system' $osTitle 'warn' ('Can upgrade to ' + (Q-Str $up['targetName']) + $either)
    }
  } elseif (Q-True (Q-Obj $os['upgrade'])['known']) {
    $up = Q-Obj $os['upgrade']
    if (Q-True $up['elig']) {
      $v = $up['elig']['verdict']
      if ($v -ceq 'yes') { QacAdd $out 'os-latest' 'system' $osTitle 'warn' 'Windows 11 upgrade available (free)' }
      elseif ($v -ceq 'fixable') {
        # Leaving legacy BIOS mode needs the drive converted first (or Windows stops starting).
        if ($device['firmwareMode'] -ceq 'Legacy BIOS') { QacAdd $out 'os-latest' 'system' $osTitle 'warn' 'Windows 11 possible after the drive is converted to the newer startup mode (UEFI)' }
        else { QacAdd $out 'os-latest' 'system' $osTitle 'warn' ('Windows 11 possible after a settings change: ' + (Q-JoinList $up['elig']['fixable'])) }
        $out[$out.Count - 1]['variant'] = 'fixable'
      }
      elseif ($v -ceq 'no') {
        # Only the security chip not found, on a processor that has one built in: maybe only turned off.
        $onlyTpm = $true; foreach ($b in (Q-Arr $up['elig']['blockers'])) { if ($b -cne $script:TPM_OFF_TEXT) { $onlyTpm = $false } }
        if ($onlyTpm) { QacAdd $out 'os-latest' 'system' $osTitle 'info' ('Windows 11 not possible yet: ' + $script:TPM_OFF_TEXT) }
        else { QacAdd $out 'os-latest' 'system' $osTitle 'info' ('Windows 11 not supported: ' + (Q-JoinList $up['elig']['blockers'])) }
      }
      else { QacAdd $out 'os-latest' 'system' $osTitle 'unknown' 'Windows 11 support unclear' }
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
    if (-not $offline -and -not $apple) {
      foreach ($m in [regex]::Matches($err, '0x[0-9a-f]{8}|-214\d{7}', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
        if (QacOfflineCode $m.Value) { $offline = $true; break }
      }
    }
    $who = 'PC'; if ($mac) { $who = 'Mac' }
    if ($offline) { QacAdd $out 'updates-pending' 'system' 'Updates waiting to install' 'unknown' ('Not checked: the ' + $who + ' was not connected to the internet') }
    elseif ($apple) { QacAdd $out 'updates-pending' 'system' 'Updates waiting to install' 'unknown' 'Not checked: Apple''s update server did not answer' }
    else {
      $extra = ''; if ($err -ne '') { $extra = ' (' + $err + ')' }
      QacAdd $out 'updates-pending' 'system' 'Updates waiting to install' 'unknown' ('Not checked' + $extra)
    }
  }

  $last = Q-Date $u['lastInstalled']
  if ($null -ne $last) {
    $age = Q-DaysBetween $ref $last
    $when = (Q-FmtDay $last) + ' (' + (Q-Ago $last $ref) + ')'
    $waiting = (QacIsTrue $u['scanned']) -and (Q-Arr $u['pending']).Count -gt 0
    # A system that no longer gets updates cannot be brought up to date by updating (os-support says
    # so); one just checked with nothing waiting is up to date, as updates can be months apart.
    if ($st0 -ceq 'no' -and -not $waiting) { QacAdd $out 'updates-recent' 'system' 'Last system update installed' 'info' ($when + '; this system no longer gets updates') }
    else {
      $upToDate = (QacIsTrue $u['scanned']) -and -not $waiting -and ($st0 -ceq 'yes' -or $st0 -ceq 'ending' -or $st0 -ceq 'esu')
      $limit = 45; if ($upToDate) { $limit = 120 }
      $stt = 'fail'; if ($age -le $limit) { $stt = 'pass' } elseif ($age -le 120) { $stt = 'warn' }
      QacAdd $out 'updates-recent' 'system' 'Last system update installed' $stt $when
    }
  } else { QacAdd $out 'updates-recent' 'system' 'Last system update installed' 'unknown' 'Unknown' }

  if ($mac) {
    $a = Q-Obj $u['autoUpdate']
    if ((Q-Str $a['check']) -ceq '0') { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'fail' 'Off' }
    elseif ((Q-Str $a['installSecurity']) -ceq '0' -or (Q-Str $a['installConfigData']) -ceq '0') { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'warn' 'Partly on (security updates not installed automatically)' }
    else { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'pass' 'On' }
    $sc = ''; if (Q-True $sosv['scripting']) { $sc = Q-Str $sosv['scripting'] }
    if ($sc -ceq 'ok') { QacAdd $out 'mac-parts' 'system' 'Damaged parts of macOS' 'pass' 'None found' }
    elseif ($sc -ceq 'mobiledevice') { QacAdd $out 'mac-parts' 'system' 'Damaged parts of macOS' 'warn' 'The part for iPhones and iPads (MobileDevice) does not match this macOS' }
    elseif ($sc -ceq 'broken') { QacAdd $out 'mac-parts' 'system' 'Damaged parts of macOS' 'warn' 'JavaScript for Automation does not start' }
  } else {
    $paused = Q-Date $u['pausedUntil']
    if ((Q-Str $u['policyNoAutoUpdate']) -ceq '1' -or (Q-Lc $u['serviceStartMode']) -ceq 'disabled' -or (Q-Str $u['notificationLevel']) -ceq '1') { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'fail' 'Turned off' }
    elseif ($null -ne $paused -and (Q-Ms $paused) -gt (Q-Ms $ref)) { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'warn' ('Paused until ' + (Q-FmtDay $paused)) }
    else { QacAdd $out 'updates-auto' 'system' 'Automatic updates' 'pass' 'On' }
    if ($null -ne $u['rebootPending']) {
      if (Q-True $u['rebootPending']) { QacAdd $out 'reboot' 'system' 'Restart needed to finish updates' 'warn' 'Yes' } else { QacAdd $out 'reboot' 'system' 'Restart needed to finish updates' 'pass' 'No' }
    }
    if ($null -ne $sosv['activated']) {
      if (Q-True $sosv['activated']) { QacAdd $out 'activation' 'system' 'Windows activated' 'pass' 'Yes' } else { QacAdd $out 'activation' 'system' 'Windows activated' 'warn' 'No' }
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
      if ($hit) { [void]$av.Add($n) }
    }
    $extra = ''; if ($av.Count -gt 0) { $extra = '; also ' + (Q-JoinList ($av.ToArray())) }
    $avTitle = 'Built-in malware protection (XProtect)'
    if (-not (Q-True $xp)) { QacAdd $out 'antivirus' 'security' $avTitle 'unknown' ('Not found' + $extra) }
    elseif ($null -ne $xpd -and (Q-DaysBetween $ref $xpd) -gt 365) { QacAdd $out 'antivirus' 'security' $avTitle 'warn' ('Version ' + (Q-Str $xp) + ', last updated ' + (Q-FmtDay $xpd) + $extra) }
    else {
      $upd = ''; if ($null -ne $xpd) { $upd = ', updated ' + (Q-FmtDay $xpd) }
      QacAdd $out 'antivirus' 'security' $avTitle 'pass' ('Version ' + (Q-Str $xp) + $upd + $extra)
    }
    if ($null -ne $sec['gatekeeper']) {
      if (Q-True $sec['gatekeeper']) { QacAdd $out 'gatekeeper' 'security' 'App safety check (Gatekeeper)' 'pass' 'On' } else { QacAdd $out 'gatekeeper' 'security' 'App safety check (Gatekeeper)' 'fail' 'Off' }
    }
    # sipStatus is what macOS said (csrutil status). "Custom Configuration" means parts of it are
    # turned off, also when it starts "enabled"; anything else unexpected is not shown as it is.
    $sipText = Q-Str (QacOr $sec['sipStatus'] '')
    if ((Q-Test 'custom configuration' $sipText 'i') -and -not (QacIsFalse $sec['sip'])) { QacAdd $out 'sip' 'security' 'System Integrity Protection' 'warn' 'Partly turned off' }
    elseif ($null -ne $sec['sip']) {
      if (Q-True $sec['sip']) { QacAdd $out 'sip' 'security' 'System Integrity Protection' 'pass' 'On' } else { QacAdd $out 'sip' 'security' 'System Integrity Protection' 'fail' 'Off' }
    } elseif ($sipText -ne '') { QacAdd $out 'sip' 'security' 'System Integrity Protection' 'unknown' 'Unknown' }
  } else {
    $avs = Q-Arr $sec['antivirus']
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
    elseif ($avs.Count -eq 0 -and $null -eq $def['antivirusEnabled']) { $stt = 'unknown'; $val = 'Could not read antivirus status' }
    else { $stt = 'fail'; $val = 'No active antivirus' + $offText }
    if ($oldList) {
      $ageText = 'its virus list is out of date'
      if ($null -ne $age -and $age -gt 1) { $ageText = 'its virus list is ' + (Q-Str $age) + ' days old' }
      QacAdd $out 'antivirus' 'security' 'Antivirus' 'warn' ('Microsoft Defender is on, but ' + $ageText + $offText)
      $out[$out.Count - 1]['defender'] = $true
      $out[$out.Count - 1]['variant'] = 'defender'
    } else { QacAdd $out 'antivirus' 'security' 'Antivirus' $stt $val }
    # Microsoft Defender's extra protection, when it is the virus protection in use (another one,
    # when on, has its own settings): tamper protection, and blocking unwanted apps (as engine.js).
    $third = $false
    foreach ($a in (@($good) + @($stale))) { if (-not (Q-Test 'defender' $a['name'] 'i')) { $third = $true } }
    if (-not $third -and ($defOn -or $good.Count -gt 0 -or $stale.Count -gt 0)) {
      $offX = New-Object System.Collections.ArrayList
      $known = $false
      if ($def['tamperProtected'] -is [bool]) { $known = $true; if (-not $def['tamperProtected']) { [void]$offX.Add('tamper protection') } }
      $pua = Q-Num $def['puaProtection']
      if ($null -ne $pua) { $known = $true; if ($pua -ne 1) { [void]$offX.Add('blocking of unwanted apps') } }
      if ($known) {
        if ($offX.Count -gt 0) { QacAdd $out 'defender-extras' 'security' 'Extra protection in Microsoft Defender' 'warn' ('Off: ' + (Q-JoinList ($offX.ToArray()))) }
        else { QacAdd $out 'defender-extras' 'security' 'Extra protection in Microsoft Defender' 'pass' 'On' }
      }
    }
    # SmartScreen: warns before an unknown or unsafe download opens. Not set: Windows' default (on).
    $ss = Q-Lc $sec['smartScreen']
    if ($ss -eq '0' -or $ss -eq 'off') { QacAdd $out 'smartscreen' 'security' 'Warnings about unsafe downloads (SmartScreen)' 'warn' 'Off' }
    elseif ($ss -ne '') { QacAdd $out 'smartscreen' 'security' 'Warnings about unsafe downloads (SmartScreen)' 'pass' 'On' }
  }

  $fw = Q-Obj $sec['firewall']
  if ($mac) {
    if (QacIsTrue $fw['enabled']) {
      $stl = ''; if (Q-True $fw['stealth']) { $stl = ' (stealth mode)' }
      QacAdd $out 'firewall' 'security' 'Firewall' 'pass' ('On' + $stl)
    }
    elseif (QacIsFalse $fw['enabled']) { QacAdd $out 'firewall' 'security' 'Firewall' 'warn' 'Off' }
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
    }
    elseif (QacIsFalse $fw['enabled']) {
      QacAdd $out 'firewall' 'security' 'Firewall' 'fail' 'Off'
      $out[$out.Count - 1]['hold'] = 'the firewall is off'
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
  elseif (Q-Test 'progress|encrypting' $estatus 'i') { QacAdd $out 'encryption' 'security' $encTitle 'info' 'Encrypting now' }
  elseif ((Q-Test 'suspend' $estatus 'i') -or ((Q-Lc $e['protection']) -ceq 'off' -and (Q-Test 'fullyencrypted' $estatus 'i'))) { QacAdd $out 'encryption' 'security' $encTitle 'warn' 'Suspended (not protecting)' }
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
      if (QacIsTrue (QacCpuWin11 $device['cpu'])) { QacAdd $out 'tpm' 'security' 'TPM security chip' 'warn' 'Not found: it may be turned off in the startup settings' }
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
  if ((Q-True $al['storedPassword']) -and -not $mac) { QacAdd $out 'auto-login' 'access' 'Password needed to sign in' 'fail' 'No: signs in automatically and the password is stored in plain text' }
  elseif (Q-True $al['enabled']) {
    $who = ''; if (Q-True $al['user']) { $who = ' as ' + (Q-Str $al['user']) }
    QacAdd $out 'auto-login' 'access' 'Password needed to sign in' 'warn' ('No: signs in automatically' + $who)
  }
  elseif (QacIsFalse $al['enabled']) { QacAdd $out 'auto-login' 'access' 'Password needed to sign in' 'pass' 'Yes' }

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
  $shareNote = ''; if ($mac -and (Q-True $ra['fileSharing'])) { $shareNote = ' (File Sharing is on)' }
  if ($ra.Count -gt 0) {
    if ($on.Count -gt 0) { QacAdd $out 'remote-services' 'access' 'Remote access services' 'warn' ((Q-JoinList ($on.ToArray())) + ' on' + $shareNote) }
    else { QacAdd $out 'remote-services' 'access' 'Remote access services' 'pass' ('Off' + $shareNote) }
  }

  $tools = QacRemoteTools $s
  if ($tools.Count -gt 0) { QacAdd $out 'remote-tools' 'access' 'Remote-control apps' 'warn' (Q-JoinList $tools) }
  else { QacAdd $out 'remote-tools' 'access' 'Remote-control apps' 'pass' 'None found' }

  $accounts = Q-Arr $s['accounts']
  if ($accounts.Count -gt 0) {
    $enabled = New-Object System.Collections.ArrayList
    foreach ($a in $accounts) { if ((QacNotFalse $a['enabled']) -and -not (Q-True $a['builtin'])) { [void]$enabled.Add($a) } }
    $admins = 0
    foreach ($a in $enabled) { if (Q-True $a['admin']) { $admins++ } }
    QacAdd $out 'accounts' 'access' 'User accounts' 'info' ((Q-Plural ([double]$enabled.Count) 'account') + ', ' + (Q-Plural ([double]$admins) 'administrator'))
    $adm = QacAdminReview $s $ref
    $admList = $adm['list']
    if ($admList.Count -gt 0) {
      $stt = 'pass'
      if ($adm['unused'].Count -gt 0) { $stt = 'warn' }
      else {
        $allUnknown = $true; foreach ($r in $admList) { if ($r['state'] -cne 'unknown') { $allUnknown = $false } }
        if ($allUnknown) { $stt = 'info' }
      }
      $restL = New-Object System.Collections.ArrayList
      foreach ($r in $admList) { if (-not (QacContainsRef $adm['unused'] $r)) { [void]$restL.Add((QacAdminLabel $r)) } }
      $rest = $restL.ToArray() -join ', '
      if ($adm['unused'].Count -gt 0) {
        $uL = New-Object System.Collections.ArrayList
        foreach ($r in $adm['unused']) { [void]$uL.Add((QacAdminLabel $r)) }
        $rtxt = ''; if ($rest -ne '') { $rtxt = '. In use: ' + $rest }
        QacAdd $out 'admins' 'access' 'Administrator accounts' $stt ('Not used in over 6 months: ' + ($uL.ToArray() -join ', ') + $rtxt)
      } else { QacAdd $out 'admins' 'access' 'Administrator accounts' $stt $rest }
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
    $okN = 0; $badN = 0
    $vals = New-Object System.Collections.ArrayList
    foreach ($b in $bs) {
      if ($b['state'] -ceq 'ok' -or $b['state'] -ceq 'update') { $okN++ }
      if ($b['state'] -cne 'ok') { $badN++ }
      $ver = ([string](Q-Str $b['version'])).Split(' ')[0]
      $esr = ''; if (Q-True $b['esr']) { $esr = ' ESR' }
      $tail = ''
      if ($b['state'] -cne 'ok') {
        $w = 'out of date'
        if ($b['state'] -ceq 'frozen') { $w = 'no longer updated' } elseif ($b['state'] -ceq 'update') { $w = 'update available' }
        $tail = ' (' + $w + ')'
      }
      [void]$vals.Add((Q-Str $b['short']) + ' ' + $ver + $esr + $tail)
    }
    $value = $vals.ToArray() -join ', '
    $stt = 'pass'; if ($okN -eq 0) { $stt = 'fail' } elseif ($badN -gt 0) { $stt = 'warn' }
    QacAdd $out 'browsers' 'software' 'Web browsers up to date' $stt $value
    # One that can no longer be updated on this system needs other advice than "update it".
    foreach ($b in $bs) { if ($b['state'] -ceq 'frozen') { $out[$out.Count - 1]['variant'] = 'frozen'; break } }
  } else { QacAdd $out 'browsers' 'software' 'Web browsers up to date' 'unknown' 'None found' }
  $review = QacAppReview $s
  # What these lists would also name without the person's "Ignore".
  $all = QacClone $s
  $all['ignored'] = [object[]]@()
  $allReview = QacAppReview $all
  $unwanted = New-Object System.Collections.ArrayList; foreach ($x in $review) { if (QacIsUnwanted $x) { [void]$unwanted.Add($x) } }
  $allUnwanted = New-Object System.Collections.ArrayList; foreach ($x in $allReview) { if (QacIsUnwanted $x) { [void]$allUnwanted.Add($x) } }
  $stt = 'pass'; if ($unwanted.Count -gt 0) { $stt = 'warn' }
  QacAdd $out 'pups' 'software' 'Unwanted programs' $stt (QacFoundText $s $unwanted.ToArray() $allUnwanted.ToArray())
  $unusual = New-Object System.Collections.ArrayList; foreach ($x in $review) { if (QacIsUnusual $x) { [void]$unusual.Add($x) } }
  $allUnusual = New-Object System.Collections.ArrayList; foreach ($x in $allReview) { if (QacIsUnusual $x) { [void]$allUnusual.Add($x) } }
  $stt = 'pass'; if ($unusual.Count -gt 0) { $stt = 'warn' }
  QacAdd $out 'unusual-apps' 'software' 'Unusual programs to ask about' $stt (QacFoundText $s $unusual.ToArray() $allUnusual.ToArray())
  $old = QacOldSoftware $s
  $allOld = QacOldSoftware $all
  $stt = 'pass'; if ($old.Count -gt 0) { $stt = 'warn' }
  QacAdd $out 'old-software' 'software' 'Outdated, unsafe software' $stt (QacFoundText $s $old $allOld)
  $au = QacAppUpdateReview $s
  $homebrewIndex = 'Homebrew''s public app list'
  if ((Q-True $au) -and (Q-True $au['checked'])) {
    $stt = 'pass'; if ($au['list'].Count -gt 0) { $stt = 'warn' }
    $found = ''
    if ($au['list'].Count -gt 0) {
      $nm = New-Object System.Collections.ArrayList; foreach ($x in $au['list']) { [void]$nm.Add($x['name']) }
      $found = (Q-Plural ([double]$au['list'].Count) 'program') + ' can be updated: ' + (Q-JoinList ($nm.ToArray()) 6)
    } else {
      $au2 = QacAppUpdateReview $all
      if ($au2['list'].Count -gt 0) {
        $nm = New-Object System.Collections.ArrayList; foreach ($x in $au2['list']) { [void]$nm.Add($x['name']) }
        $found = 'Nothing to do (left as they are, by choice: ' + (Q-JoinList ($nm.ToArray()) 6) + ')'
      }
    }
    $text = $found
    if ($text -eq '') { if ($au['tool'] -ceq 'winget') { $text = 'All up to date' } else { $text = 'All up to date (checked with ' + (Q-Str $au['tool']) + ')' } }
    QacAdd $out 'app-updates' 'software' 'Program updates' $stt (QacWithDetail $text $au['detail'])
    # The words for the people using the computer: without the names of the tools the check used.
    $pt = $found; if ($pt -eq '') { $pt = 'All up to date' }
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
    $anyOn = $false; foreach ($x in $addons) { if (-not (Q-True $x['off'])) { $anyOn = $true } }
    $stt = 'pass'; if ($anyOn) { $stt = 'warn' } elseif ($addons.Count -gt 0) { $stt = 'info' }
    $v = ''
    if ($addons.Count -gt 0) {
      $nm = New-Object System.Collections.ArrayList
      foreach ($x in $addons) { $o = ''; if (Q-True $x['off']) { $o = ', turned off' }; [void]$nm.Add((Q-Str $x['name']) + ' (' + (Q-Str $x['where']) + $o + ')') }
      $v = Q-JoinList ($nm.ToArray())
    } elseif ($n -gt 0) { $v = (Q-Plural ([double]$n) 'extension') + ', none look unusual' }
    else { $v = 'None' }
    QacAdd $out 'browser-addons' 'software' 'Browser extensions' $stt $v
  }
  if ((Q-Arr $sw['browserProfiles']).Count -gt 0) {
    $nt = QacNotifyReview $s
    $oddL = New-Object System.Collections.ArrayList
    foreach ($x in $nt) { if (-not (Q-True $x['known'])) { [void]$oddL.Add($x['host']) } }
    $odd = Q-Uniq ($oddL.ToArray())
    $v = ''
    if ($odd.Count -gt 0) { $v = (Q-Plural ([double]$odd.Count) 'unfamiliar website') + ': ' + (Q-JoinList $odd 4) }
    elseif ($nt.Count -gt 0) { $hl = New-Object System.Collections.ArrayList; foreach ($x in $nt) { [void]$hl.Add($x['host']) }; $v = 'Only familiar ones: ' + (Q-JoinList ($hl.ToArray()) 4) }
    else { $v = 'None' }
    $stt = 'pass'; if ($odd.Count -gt 0) { $stt = 'warn' }
    QacAdd $out 'browser-notifications' 'software' 'Websites allowed to show notifications' $stt $v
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
    elseif ((Q-True $net['wifiBlocked']) -and (-not (Q-True $net['active']) -or (Q-Test 'wi-?fi|wireless|wlan|airport' $net['active'] 'i'))) { QacAdd $out 'wifi-security' 'network' 'Wi-Fi security' 'unknown' 'Not checked: Windows only shows Wi-Fi details when location is turned on' }
    elseif ((Q-True $net['active']) -and -not (Q-True $wifi)) { QacAdd $out 'wifi-security' 'network' 'Wi-Fi security' 'info' ('Not on Wi-Fi (connected by ' + (Q-Str $net['active']) + ')') }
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
    $sysDisk = $null
    foreach ($d in (Q-Arr $storage['disks'])) { if (Q-True $d['system']) { $sysDisk = $d; break } }
    $wear = $null
    if ($null -ne $sysDisk) { $wear = Q-Num $sysDisk['wearPct'] }
    $hh = Q-Str (QacOr $st['health'] '')
    if ((QacIsTrue $st['predictFailure']) -or (QacIsTrue $storage['smartPredictFailure'])) { QacAdd $out 'disk-health' 'health' 'Drive health' 'fail' 'Drive is warning that it may fail' }
    elseif (Q-Test 'unhealthy|pred ?fail|bad' $hh 'i') { QacAdd $out 'disk-health' 'health' 'Drive health' 'fail' $st['health'] }
    elseif ((Q-Test 'warning|degraded' $hh 'i') -or ($null -ne $wear -and $wear -ge 90)) {
      if ($null -ne $wear -and $wear -ge 90) { QacAdd $out 'disk-health' 'health' 'Drive health' 'warn' ('Worn (' + (Q-Str $wear) + '% of rated life used)') }
      else { QacAdd $out 'disk-health' 'health' 'Drive health' 'warn' $st['health'] }
    }
    elseif (Q-Test 'healthy|^ok$' $hh 'i') {
      $w = ''; if ($null -ne $wear) { $w = ' (' + (Q-Str $wear) + '% wear)' }
      QacAdd $out 'disk-health' 'health' 'Drive health' 'pass' ('Healthy' + $w)
    }
    else { QacAdd $out 'disk-health' 'health' 'Drive health' 'unknown' 'Unknown' }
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
    if ($null -ne $bpct) { [void]$parts.Add((Q-Str $bpct) + '% of original capacity') }
    if ($null -ne $bh['cycles']) { [void]$parts.Add((Q-Str $bh['cycles']) + ' charge cycles') }
    if ((Q-True $cond) -and -not (Q-Test 'normal|good' $cond 'i')) {
      $osn = 'Windows'; if ($mac) { $osn = 'macOS' }
      [void]$parts.Add($osn + ' says "' + $cond + '"')
    }
    $v = $parts.ToArray() -join ', '
    if ($v -eq '') { $v = 'Present' }
    QacAdd $out 'battery' 'health' 'Battery' $stt $v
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
    elseif ($null -ne $latest) { QacAdd $out 'backup' 'backup' 'Backups' 'warn' ('Time Machine last backed up ' + (Q-FmtDay $latest) + ' (' + (Q-Ago $latest $ref) + ')') }
    elseif ($dests -gt 0 -and $tm['dateUnreadable'] -is [bool] -and $tm['dateUnreadable'] -eq $true) { QacAdd $out 'backup' 'backup' 'Backups' 'unknown' 'Time Machine is set up; macOS did not let the check read when it last backed up' }
    elseif ($dests -gt 0) { QacAdd $out 'backup' 'backup' 'Backups' 'warn' 'Time Machine set up, but no recent backup could be confirmed' }
    elseif ($full.Count -gt 0) { QacAdd $out 'backup' 'backup' 'Backups' 'pass' ((Q-JoinList $full) + ' installed (check it is running)') }
    elseif ((Q-True $b['iCloudSignedIn']) -or $sync.Count -gt 0) {
      $cl = New-Object System.Collections.ArrayList
      if (Q-True $b['iCloudSignedIn']) { [void]$cl.Add('iCloud') }
      foreach ($n in $sync) { [void]$cl.Add($n) }
      QacAdd $out 'backup' 'backup' 'Backups' 'warn' ('Only cloud sync (' + (Q-JoinList ($cl.ToArray())) + '), not a full backup')
    }
    else { QacAdd $out 'backup' 'backup' 'Backups' 'fail' 'No backup found' }
  } else {
    if (Q-True $b['fileHistoryConfigured']) { QacAdd $out 'backup' 'backup' 'Backups' 'pass' 'File History set up' }
    elseif (Q-True $b['oneDriveFolderBackup']) { QacAdd $out 'backup' 'backup' 'Backups' 'pass' 'OneDrive backs up Desktop/Documents' }
    elseif ($full.Count -gt 0) { QacAdd $out 'backup' 'backup' 'Backups' 'pass' ((Q-JoinList $full) + ' installed (check it is running)') }
    elseif ((Q-True $b['oneDriveSignedIn']) -or $sync.Count -gt 0) {
      $cl = New-Object System.Collections.ArrayList
      if (Q-True $b['oneDriveSignedIn']) { [void]$cl.Add('OneDrive') }
      foreach ($n in $sync) { [void]$cl.Add($n) }
      QacAdd $out 'backup' 'backup' 'Backups' 'warn' ('Only cloud sync (' + (Q-JoinList ($cl.ToArray())) + '); Desktop/Documents not backed up')
    }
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
    if ($null -ne $hit -and ($st -ceq 'warn' -or $st -ceq 'fail')) {
      $txt = $null
      if ($hit.Count -gt 1 -and (Q-True $hit[1])) { $txt = $hit[1] } else { $txt = $c['hold'] }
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
  fair = 'Your computer is in fair shape: a few things need attention'; poor = 'Your computer has some important problems'
}
$script:QAC_STEP = @{ 'restore-point' = 'a restore point'; winget = 'programs'; office = 'Microsoft Office'; 'windows-updates' = 'Windows updates'; drivers = 'drivers'; win11 = 'Windows 11'; 'macos-updates' = 'macOS updates'; 'app-store' = 'App Store apps'; homebrew = 'Homebrew' }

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
    if ($r -is [System.Collections.IDictionary] -and -not ($r['dryRun'] -is [bool] -and $r['dryRun'] -eq $true)) { [void]$out.Add((Q-Convert $r)) }
  }
  return ,($out.ToArray())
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
# What an update run did, in a few plain lines: { summary, updated: [text], failed: n }.
function QacRunLines($run) {
  $lines = New-Object System.Collections.ArrayList
  $updated = 0; $removed = 0; $failed = 0
  foreach ($p in (Q-Arr $run['programs'])) {
    if (-not ($p -is [System.Collections.IDictionary]) -or -not (Q-True $p['name'])) { continue }
    if (($p['action'] -ceq 'update') -and ($p['result'] -ceq 'done')) { $updated++; [void]$lines.Add('Updated ' + (Q-Str $p['name'])) }
    elseif (($p['action'] -ceq 'remove') -and ($p['result'] -ceq 'done')) { $removed++; [void]$lines.Add('Removed ' + (Q-Str $p['name'])) }
    elseif (($p['result'] -ceq 'failed') -and ($p['action'] -cne 'ignore')) { $failed++ }
  }
  $steps = New-Object System.Collections.ArrayList
  foreach ($st in (Q-Arr $run['steps'])) {
    if (-not ($st -is [System.Collections.IDictionary]) -or -not (Q-True $st['key']) -or -not $script:QAC_STEP.ContainsKey([string]$st['key']) -or ($st['state'] -cne 'done')) { continue }
    $key = [string]$st['key']
    if ($key -ceq 'restore-point') { [void]$lines.Add('Made a restore point') }
    elseif ($key -ceq 'windows-updates' -or $key -ceq 'macos-updates' -or $key -ceq 'win11') {
      if (-not (Q-Test '^bypassed|no updates|none were|nothing' (Q-Str $st['message']) 'i')) {
        if ($key -ceq 'macos-updates') { [void]$steps.Add('macOS') } elseif ($key -ceq 'win11') { [void]$steps.Add('Windows 11') } else { [void]$steps.Add('Windows') }
        [void]$lines.Add('Installed ' + $script:QAC_STEP[$key])
      }
    }
    elseif ($key -ceq 'office' -or $key -ceq 'drivers') { [void]$lines.Add('Updated ' + $script:QAC_STEP[$key]) }
    elseif ($key -ceq 'homebrew' -and (Q-Test '^Installed ' (Q-Str $st['message']) '')) { [void]$lines.Add('Installed Homebrew') }
  }
  $parts = New-Object System.Collections.ArrayList
  if ($updated) { [void]$parts.Add('updated ' + (Q-Plural $updated 'program')) }
  if ($removed) { [void]$parts.Add('removed ' + (Q-Plural $removed 'program')) }
  foreach ($x in $steps) { [void]$parts.Add('installed ' + $x + ' updates') }
  $text = ($parts.ToArray() -join ', ')
  # No restore point, so nothing else ran.
  if ($text.Length -eq 0) {
    foreach ($st in (Q-Arr $run['steps'])) {
      if (($st -is [System.Collections.IDictionary]) -and ($st['key'] -ceq 'restore-point') -and ($st['state'] -ceq 'failed')) { return [ordered]@{ summary = 'Nothing was updated: no restore point could be made'; updated = $lines.ToArray(); failed = 1.0 } }
    }
  }
  if ($text.Length -gt 0) { $head = $text.Substring(0, 1).ToUpperInvariant() + $text.Substring(1) } else { $head = 'Ran the updater' }
  if ($failed) { $head += ' (' + (Q-Plural $failed 'thing') + ' could not be finished)' }
  return [ordered]@{ summary = $head; updated = $lines.ToArray(); failed = [double]$failed }
}

# JS qacText: a check's words from KB qacProblems or qacActions ($Table), found under "id/variant" when
# the check has a variant, else under its id: text, or a dictionary keyed by platform (windows, mac,
# macOld for macOS 10.13 and older) and/or by status (fail, warn). $Where = @{ mac; old }.
function QacText($Table, $k, $Where) {
  if (-not ($Table -is [System.Collections.IDictionary])) { return '' }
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
function QacCheckItem($k, $Where) {
  $help = ''; $kh = $script:KB['checkHelp']; if ($kh -is [System.Collections.IDictionary] -and (Q-True $kh[$k['id']])) { $help = $kh[$k['id']] }
  $action = ''
  if (QacIsBad $k['status']) { $action = QacText $script:KB['qacActions'] $k $Where }
  return [ordered]@{ id = $k['id']; status = $k['status']; title = (QacTitle $k $Where); detail = (QacDetail $k); explain = $help; action = $action }
}

function Get-QacReportModel {
  param($Checks, $Updates, $Options)
  # The same results on every Windows: text compared and lower-cased (PowerShell's -match, -like,
  # ToLower, ...) as JavaScript does, not by the PC's language (see Q-Rx).
  return (Q-Invariant { QacReportModelCore $Checks $Updates $Options })
}
function QacReportModelCore($Checks, $Updates, $Options) {
  Initialize-QacEngine
  $runs = QacRuns $Updates
  $runs = Q-Sort $runs { param($a, $b) (QacRunTime $a) - (QacRunTime $b) }
  $list = New-Object System.Collections.ArrayList
  foreach ($c in (Q-Arr $Checks)) {
    if ($c -is [System.Collections.IDictionary] -and $c['scan'] -is [System.Collections.IDictionary] -and $null -ne (QacTime $c['at'])) { [void]$list.Add($c) }
  }
  $sorted = Q-Sort ($list.ToArray()) { param($a, $b) (QacTime $a['at']) - (QacTime $b['at']) }
  # Options.Cache: a hashtable the caller keeps between calls; older checks are then computed once.
  $cache = $null; if ($Options -is [System.Collections.IDictionary] -and $Options['Cache'] -is [hashtable]) { $cache = $Options['Cache'] }
  $done = New-Object System.Collections.ArrayList
  $lastIndex = $sorted.Count - 1
  for ($ci = 0; $ci -lt $sorted.Count; $ci++) {
    $c = $sorted[$ci]
    $t = QacTime $c['at']
    $ign = QacIgnoredPrograms $runs $t
    $key = [string]$c['at'] + '|' + [string]$c['scan']['collectedAt'] + '|' + (($ign | ForEach-Object { $_['name'] + '/' + $_['id'] }) -join ';')
    if ($null -ne $cache -and $ci -lt $lastIndex -and $cache.ContainsKey($key)) {
      $hit = $cache[$key]
      [void]$done.Add([ordered]@{ at = $c['at']; t = $t; s = $null; ref = $null; cks = $hit['cks']; sc = $hit['sc'] })
      continue
    }
    $s = QacPrepare $c['scan']
    $ref = Q-Date $s['collectedAt']; if ($null -eq $ref) { $ref = Q-Date $c['at'] }
    $s['ignored'] = $ign
    $cks = QacChecks $s $ref
    $sc = QacScore $cks
    if ($null -ne $cache) { $cache[$key] = @{ cks = $cks; sc = $sc } }
    [void]$done.Add([ordered]@{ at = $c['at']; t = $t; s = $s; ref = $ref; cks = $cks; sc = $sc })
  }
  $history = New-Object System.Collections.ArrayList
  for ($i = 0; $i -lt $done.Count; $i++) {
    $c = $done[$i]
    $between = New-Object System.Collections.ArrayList
    if ($i -gt 0) { foreach ($r in $runs) { $rt = QacRunTime $r; if ($rt -gt $done[$i - 1]['t'] -and $rt -le $c['t']) { [void]$between.Add($r) } } }
    $bad = 0; foreach ($k in $c['cks']) { if (QacIsBad $k['status']) { $bad++ } }
    if ($bad) { $sum = (Q-Plural $bad 'thing') + ' to look at' } else { $sum = 'Nothing to look at' }
    if ($between.Count) { $sum += ' (after an update)' }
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
  $prev = $null; if ($done.Count -gt 1) { $prev = $done[$done.Count - 2] }
  $s = $cur['s']
  $left = 0
  foreach ($k in $cur['cks']) { if (QacIsBad $k['status']) { $left++ } }
  $g = $cur['sc']['grade']
  # The condition (its headline and the word beside the score) follows the grade: A or B good,
  # C fair, D or F poor. Without a score, fair while something is left to do.
  if ($g -ceq 'A' -or $g -ceq 'B') { $condition = 'good' } elseif ($g -ceq 'C') { $condition = 'fair' }
  elseif ($g -ceq 'D' -or $g -ceq 'F') { $condition = 'poor' } elseif ($left) { $condition = 'fair' } else { $condition = 'good' }
  $headKey = $condition
  if ($condition -ceq 'good') { $headKey = 'good'; if ($g -ceq 'A') { $headKey = 'great' }; if ($left) { $headKey += 'Left' } }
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
  # Extra steps that can be taken but are not expected (and not scored): encryption that is off.
  $optional = New-Object System.Collections.ArrayList
  foreach ($k in $cur['cks']) {
    if (-not $script:QacUNSCORED.ContainsKey([string]$k['id']) -or ($k['status'] -cne 'info') -or -not (Q-Test '^off$' (Q-Str $k['value']) 'i')) { continue }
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
  $total = 0; foreach ($a in $s['software']['apps']) { if (-not (QacIsSystemApp $a)) { $total++ } }
  $flagged = New-Object System.Collections.ArrayList
  foreach ($x in $review) { [void]$flagged.Add([ordered]@{ name = $x['name']; version = $x['version']; kind = $x['kind']; verdict = $x['verdict']; why = $x['why'] }) }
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
    $fixed = New-Object System.Collections.ArrayList
    foreach ($k in $prev['cks']) { if ((QacIsBad $k['status']) -and $now.ContainsKey($k['id']) -and (($now[$k['id']]['status'] -ceq 'pass') -or ($now[$k['id']]['status'] -ceq 'info'))) { [void]$fixed.Add($k['title']) } }
    $newp = New-Object System.Collections.ArrayList
    # Under the same heading as in "what needs attention": the check's name says what is wanted.
    foreach ($k in $cur['cks']) { if ((QacIsBad $k['status']) -and $was.ContainsKey($k['id']) -and ($was[$k['id']]['status'] -ceq 'pass')) { [void]$newp.Add((QacTitle $k $where)) } }
    $changes = [ordered]@{
      from = $prev['at']; afterUpdate = ($between.Count -gt 0)
      scoreBefore = $prev['sc']['pct']; scoreAfter = $cur['sc']['pct']; gradeBefore = $prev['sc']['grade']; gradeAfter = $cur['sc']['grade']
      fixed = $fixed.ToArray(); newProblems = $newp.ToArray(); stillOpen = [double]$left; updated = $updated.ToArray()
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
# collectedAt is its time; the folder name, read as local time, when that is missing) and update.json
# ({version:1, runs:[...]}). A scan or file that cannot be read is skipped.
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
  return Get-QacReportModel -Checks $checks.ToArray() -Updates $updates
}

