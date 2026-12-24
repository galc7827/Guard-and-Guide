# Two small made-up checks of "Pat's laptop" (the second after updates), oldest first, for the tests.
# (The app's pictures use samples\windows10-*.json.) Pure ASCII.
function Get-QacSampleChecks {
    $base = {
        param($fw, $pending, $free)
        @{ schema = 'checkup/1'; platform = 'windows'
           device = @{ computerName = "Pat's laptop"; manufacturer = 'Dell Inc.'; model = 'Inspiron 15'; chassis = 'laptop' }
           os = @{ name = 'Windows 10 Home'; displayVersion = '22H2'; activated = $true }
           storage = @{ system = @{ freeGB = $free; sizeGB = 476 } }
           security = @{ antivirus = @(@{ name = 'Microsoft Defender Antivirus'; enabled = $true }); firewall = @{ enabled = $fw }; encryption = @{ enabled = $false } }
           updates = @{ scanned = $true; pending = @(1..$pending | ForEach-Object { @{ title = "Update $_" } }) }
           backup = @{ fileHistoryConfigured = $false } }
    }
    $one = & $base $false 3 11
    $two = & $base $true 0 14
    return @(
        @{ at = (Get-Date).AddDays(-31).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); scan = $one }
        @{ at = (Get-Date).AddDays(-3).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); scan = $two }
    )
}
