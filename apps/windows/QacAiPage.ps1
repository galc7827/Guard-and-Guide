# QAC Computer Guardian (Windows): the "Learn about AI" page (apps\shared\AI.md): the Government of
# Canada's free online AI course, how to check that it really is the government's, and buttons that
# open it in the person's own web browser. Drawn in WPF in the QAC look (docs\DESIGN.md) with the
# shared parts of QacPages.ps1 (New-QacCard, New-QacSignText, New-QacPill, New-QacTile,
# New-QacWhatToDo ...). Needs WindowParts.ps1 and QacPages.ps1. Pure ASCII. Dot-sourced by
# QacApp.ps1 after QacPages.ps1.
#
# The page only opens web pages, and only the five below, written as they are in AI.md: nothing is
# built from data, sent or downloaded. The app runs as administrator, so a page is opened through
# Explorer, which hands it to the person's own browser, running as them and not as administrator.
# Open-QacAiLink is the only way this page opens anything. (The one other button, "Take the scam
# safety lessons", opens the Scam safety page of this same app: Show-Page, not a web link.)

# The five web pages (apps\shared\AI.md, "Links (exact)"), by button.
$script:QacAiLinks = [ordered]@{
    course = 'https://canadians.ailiteracyforall.ca/the-course'
    french = 'https://lescanadiens.xn--littratieeniapourtous-e5b.ca/le-cours'
    proof = 'https://ised-isde.canada.ca/site/ised/en/ai-literacy-building-knowledge-and-skills-canadians'
    students = 'https://students.ailiteracyforall.ca/'
    teachers = 'https://educators.ailiteracyforall.ca/'
}

# The course's six chapters (its own names), each with a line in plain words.
$script:QacAiChapters = @(
    @{ title = 'What is AI?'; text = 'What AI is and why it matters.' }
    @{ title = 'How AI Learns & Makes Decisions'; text = 'How AI learns from examples, and where you already meet it.' }
    @{ title = 'Risks & Realities'; text = 'Using AI safely and fairly, and protecting your privacy.' }
    @{ title = 'Daily Life Logistics'; text = 'How AI can help with learning, work and everyday tasks.' }
    @{ title = 'AI and Canada''s Economy'; text = 'How AI is changing jobs and businesses in Canada.' }
    @{ title = 'The Future of AI in Canada'; text = 'How Canadians can help shape what comes next.' }
)
# "Stay safe from AI scams": habits that stop voice, video and message fakes (apps/shared/AI.md).
$script:QacAiScamHabits = @(
    @{ title = 'Agree on a family secret word'; text = 'If a call sounds like family asking for money, ask for the word. A scammer using a copied voice should not know it.' }
    @{ title = 'Hang up and call back'; text = 'If a call, text or email says it is your bank, the government or a relative in trouble, call back on a number you already know.' }
    @{ title = 'Never let a caller into your computer'; text = 'Hang up on anyone who calls out of the blue to fix your computer. Do not install anything or let anyone see or control your screen because someone asked.' }
    @{ title = 'Warnings with a phone number are fake'; text = 'A pop-up that says your computer is infected and gives a number to call is a scam. Close the browser, or restart the computer.' }
    @{ title = 'No gift cards, crypto or wire transfers to anyone who contacts you first'; text = 'Scammers ask to be paid this way because the money is hard to get back. Being rushed to pay is a big warning sign.' }
    @{ title = 'Go to websites yourself'; text = 'AI can write messages with no mistakes. Instead of clicking a link, type the address you know or use the company''s app.' }
)

# How a page is opened: Explorer, from the Windows folder (as Windows gives it, not from an
# environment variable), with the address as its only argument. $null for anything that is not
# exactly one of the five.
function Get-QacAiLinkStart($Url) {
    if ($Url -isnot [string] -or -not (@($script:QacAiLinks.Values) -ccontains $Url)) { return $null }
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path ([Environment]::GetFolderPath('Windows')) 'explorer.exe'
    $psi.Arguments = $Url
    $psi.UseShellExecute = $false
    return $psi
}

# Opens one of the five pages in the person's web browser. False (and nothing started) for anything
# else, or when Explorer could not be started.
function Open-QacAiLink($Url) {
    $psi = Get-QacAiLinkStart $Url
    if (-not $psi) { return $false }
    try {
        $p = [Diagnostics.Process]::Start($psi)
        if ($p) { $p.Dispose() }
        return $true
    } catch { return $false }
}

# A button that opens one of the five pages (its key in $script:QacAiLinks).
function New-QacAiButton([string]$Text, [bool]$Primary, [string]$Key) {
    $b = New-QacLookButton $Text $Primary
    $b.Tag = $script:QacAiLinks[$Key]
    $b.Margin = '0,0,12,8'
    [Windows.Automation.AutomationProperties]::SetAutomationId($b, ('Ai-' + $Key))
    $b.Add_Click({ param($s, $e) [void](Open-QacAiLink ([string]$s.Tag)) })
    return $b
}

# A row of buttons (they wrap onto a second line in a narrow window).
function New-QacAiButtons($Buttons, [string]$Margin = '0,18,0,0') {
    $row = New-Object Windows.Controls.WrapPanel
    $row.Margin = $Margin
    foreach ($b in $Buttons) { [void]$row.Children.Add($b) }
    return $row
}

# Small, faint words (where a button goes).
function New-QacAiSmall([string]$Text) {
    $t = New-QacWrapText $Text 13.5 '#5E6A62'
    $t.Margin = '0,4,0,0'
    return $t
}

# A card's title, in the sign typeface.
function New-QacAiTitle([string]$Text, [string]$Margin = '0,0,0,0') {
    $h = New-QacSignText $Text 20 '#15201A'
    $h.Margin = $Margin
    return $h
}

# Builds the page (it keeps nothing, so it is simply drawn afresh each time).
function Show-QacAiPage($Panel) {
    $Panel.Children.Clear()
    [void]$Panel.Children.Add((New-QacSignText 'Learn about AI' 34 '#15201A'))
    $s = New-QacWrapText 'A free online course from the Government of Canada explains artificial intelligence (AI) in plain words: what it is, how to use it, and how to stay safe with it.' 16 '#4F5B53'
    $s.Margin = '0,6,0,20'
    [void]$Panel.Children.Add($s)

    # The course.
    $card = New-QacCard '28,24,28,22'
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text 'FREE COURSE' 12.5 '#0E5C3A' 'Bold'))
    $t = New-QacSignText 'AI for All: Essentials for Canadians' 28 '#15201A'
    $t.Margin = '0,4,0,0'
    [void]$sp.Children.Add($t)
    $pills = New-Object Windows.Controls.WrapPanel
    $pills.Margin = '0,12,0,0'
    foreach ($p in @(@{ text = 'Free'; kind = 'good' }, @{ text = 'Online'; kind = 'ready' }, @{ text = 'English and French'; kind = 'neutral' })) {
        $pl = New-QacPill $p.text $p.kind
        $pl.Margin = '0,0,8,0'
        [void]$pills.Children.Add($pl)
    }
    [void]$sp.Children.Add($pills)
    $x = New-QacWrapText 'Six chapters you can take online, in English or French. It is free for everyone in Canada.' 16 '#36413A'
    $x.Margin = '0,14,0,0'
    [void]$sp.Children.Add($x)
    $fr = New-QacAiButton ('Le cours en fran' + [char]0x00E7 + 'ais') $false 'french'
    $fr.Language = [Windows.Markup.XmlLanguage]::GetLanguage('fr-CA')
    [void]$sp.Children.Add((New-QacAiButtons @((New-QacAiButton 'Start the course' $true 'course'), $fr) '0,20,0,0'))
    [void]$sp.Children.Add((New-QacAiSmall 'Opens canadians.ailiteracyforall.ca in your web browser. The French button opens the French version of the course.'))
    $card.Child = $sp
    [void]$Panel.Children.Add($card)

    # The six chapters: 1 to 3 on the left, 4 to 6 on the right, each row lined up.
    $card2 = New-QacCard '28,24,28,10'
    $card2.Margin = '0,16,0,0'
    $sp2 = New-Object Windows.Controls.StackPanel
    [void]$sp2.Children.Add((New-QacAiTitle 'What the six chapters cover' '0,0,0,16'))
    $list = New-Object Windows.Controls.Grid
    Add-QacColumns $list @('*', '*')
    $rows = [int][Math]::Ceiling($script:QacAiChapters.Count / 2)
    for ($r = 0; $r -lt $rows; $r++) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = 'Auto'; $list.RowDefinitions.Add($rd) }
    $n = 0
    foreach ($c in $script:QacAiChapters) {
        $g = New-Object Windows.Controls.Grid
        $g.Margin = $(if ($n -lt $rows) { '0,0,14,14' } else { '14,0,0,14' })
        Add-QacColumns $g @('Auto', '*')
        $num = New-Object Windows.Controls.Border
        $num.Width = 30; $num.Height = 30; $num.CornerRadius = 15
        $num.Background = Get-Brush '#E6F0EA'
        $num.VerticalAlignment = 'Top'; $num.Margin = '0,0,14,0'
        $nt = New-QacSignText ([string]($n + 1)) 15 '#0E5C3A'
        $nt.HorizontalAlignment = 'Center'; $nt.VerticalAlignment = 'Center'
        $num.Child = $nt
        [void]$g.Children.Add($num)
        $tx = New-Object Windows.Controls.StackPanel
        $tx.Margin = '0,4,0,0'
        [Windows.Controls.Grid]::SetColumn($tx, 1)
        [void]$tx.Children.Add((New-QacWrapText $c.title 15.5 '#15201A' 'SemiBold'))
        $d = New-QacWrapText $c.text 14.5 '#4F5B53'
        $d.Margin = '0,2,0,0'
        [void]$tx.Children.Add($d)
        [void]$g.Children.Add($tx)
        [Windows.Controls.Grid]::SetRow($g, ($n % $rows))
        [Windows.Controls.Grid]::SetColumn($g, [int][Math]::Floor($n / $rows))
        [void]$list.Children.Add($g)
        $n++
    }
    [void]$sp2.Children.Add($list)
    $card2.Child = $sp2
    [void]$Panel.Children.Add($card2)

    # Is it really from the Government of Canada?
    $card3 = New-QacCard '28,24,28,24'
    $card3.Margin = '0,16,0,0'
    $g3 = New-Object Windows.Controls.Grid
    Add-QacColumns $g3 @('Auto', '*')
    $tile = New-QacTile 'shield' 'green' 44
    $tile.VerticalAlignment = 'Top'; $tile.Margin = '0,0,18,0'
    [void]$g3.Children.Add($tile)
    $sp3 = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($sp3, 1)
    [void]$sp3.Children.Add((New-QacAiTitle 'Is it really from the Government of Canada?' '0,9,0,0'))
    $p3 = New-QacWrapText 'Yes. Innovation, Science and Economic Development Canada, a Government of Canada department, lists this course on its own website. The course is made by Amii, the Alberta Machine Intelligence Institute, with funding from the Government of Canada.' 15.5 '#36413A'
    $p3.Margin = '0,10,0,0'
    [void]$sp3.Children.Add($p3)
    [void]$sp3.Children.Add((New-QacAiButtons @((New-QacAiButton 'See the Government of Canada page' $false 'proof'))))
    [void]$sp3.Children.Add((New-QacAiSmall 'Opens ised-isde.canada.ca in your web browser.'))
    $box = New-QacWhatToDo 'Government of Canada websites almost always end in .canada.ca or .gc.ca, with a dot right before, as in www.canada.ca. Check the address at the top of your browser before you trust a page or an email that says it is from the government.' 'Good to know:'
    $box.Margin = '0,18,0,0'
    [void]$sp3.Children.Add($box)
    [void]$g3.Children.Add($sp3)
    $card3.Child = $g3
    [void]$Panel.Children.Add($card3)

    # Stay safe from AI scams: a few habits, two columns, and what to do if it happened.
    $card5 = New-QacCard '28,24,28,24'
    $card5.Margin = '0,16,0,0'
    $sp5 = New-Object Windows.Controls.StackPanel
    $g5 = New-Object Windows.Controls.Grid
    Add-QacColumns $g5 @('Auto', '*')
    $tile5 = New-QacTile 'bell' 'green' 44
    $tile5.VerticalAlignment = 'Top'; $tile5.Margin = '0,0,18,0'
    [void]$g5.Children.Add($tile5)
    $hs5 = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($hs5, 1)
    [void]$hs5.Children.Add((New-QacAiTitle 'Stay safe from AI scams' '0,9,0,0'))
    $p5 = New-QacWrapText 'Criminals now use AI to copy a person''s voice, make fake videos and write convincing messages. These habits help keep you safe.' 15.5 '#36413A'
    $p5.Margin = '0,10,0,0'
    [void]$hs5.Children.Add($p5)
    [void]$g5.Children.Add($hs5)
    [void]$sp5.Children.Add($g5)
    $list5 = New-Object Windows.Controls.Grid
    $list5.Margin = '0,20,0,0'
    Add-QacColumns $list5 @('*', '*')
    $rows5 = [int][Math]::Ceiling($script:QacAiScamHabits.Count / 2)
    for ($r = 0; $r -lt $rows5; $r++) { $rd = New-Object Windows.Controls.RowDefinition; $rd.Height = 'Auto'; $list5.RowDefinitions.Add($rd) }
    $n = 0
    foreach ($c in $script:QacAiScamHabits) {
        $g = New-Object Windows.Controls.Grid
        $g.Margin = $(if ($n -lt $rows5) { '0,0,14,14' } else { '14,0,0,14' })
        Add-QacColumns $g @('Auto', '*')
        $num = New-Object Windows.Controls.Border
        $num.Width = 30; $num.Height = 30; $num.CornerRadius = 15
        $num.Background = Get-Brush '#E6F0EA'
        $num.VerticalAlignment = 'Top'; $num.Margin = '0,0,14,0'
        $nt = New-QacSignText ([string]($n + 1)) 15 '#0E5C3A'
        $nt.HorizontalAlignment = 'Center'; $nt.VerticalAlignment = 'Center'
        $num.Child = $nt
        [void]$g.Children.Add($num)
        $tx = New-Object Windows.Controls.StackPanel
        $tx.Margin = '0,4,0,0'
        [Windows.Controls.Grid]::SetColumn($tx, 1)
        [void]$tx.Children.Add((New-QacWrapText $c.title 15.5 '#15201A' 'SemiBold'))
        $d = New-QacWrapText $c.text 14.5 '#4F5B53'
        $d.Margin = '0,2,0,0'
        [void]$tx.Children.Add($d)
        [void]$g.Children.Add($tx)
        [Windows.Controls.Grid]::SetRow($g, ($n % $rows5))
        [Windows.Controls.Grid]::SetColumn($g, [int][Math]::Floor($n / $rows5))
        [void]$list5.Children.Add($g)
        $n++
    }
    [void]$sp5.Children.Add($list5)
    $box5 = New-QacWhatToDo 'Call your bank first, then the Canadian Anti-Fraud Centre at 1-888-495-8501. Being tricked is nothing to be ashamed of: these scams fool careful people.' 'If it happened:'
    $box5.Margin = '0,4,0,0'
    [void]$sp5.Children.Add($box5)
    # The scam safety lessons: a page of this app (not a web link).
    $lb = New-QacLookButton 'Take the scam safety lessons' $false
    $lb.HorizontalAlignment = 'Left'
    $lb.Margin = '0,18,0,0'
    [Windows.Automation.AutomationProperties]::SetAutomationId($lb, 'Ai-lessons')
    $lb.Add_Click({ param($s, $e) Show-Page 'lessons' })
    [void]$sp5.Children.Add($lb)
    $card5.Child = $sp5
    [void]$Panel.Children.Add($card5)

    # Also free: for students and teachers.
    $card4 = New-QacCard '28,24,28,16'
    $card4.Margin = '0,16,0,0'
    $sp4 = New-Object Windows.Controls.StackPanel
    [void]$sp4.Children.Add((New-QacAiTitle 'Also free: courses for students and teachers'))
    $p4 = New-QacWrapText 'A 3-hour course for college and university students, and a course for teachers from kindergarten to grade 12.' 15.5 '#36413A'
    $p4.Margin = '0,8,0,0'
    [void]$sp4.Children.Add($p4)
    [void]$sp4.Children.Add((New-QacAiButtons @((New-QacAiButton 'For students' $false 'students'), (New-QacAiButton 'For teachers' $false 'teachers'))))
    $card4.Child = $sp4
    [void]$Panel.Children.Add($card4)

    # Nothing is sent.
    $pg = New-Object Windows.Controls.Grid
    $pg.Margin = '2,22,0,0'
    Add-QacColumns $pg @('Auto', '*')
    $li = New-QacIcon 'lock' 16 '#5E6A62'
    $li.Margin = '0,1,8,0'; $li.VerticalAlignment = 'Top'
    [void]$pg.Children.Add($li)
    $pt = New-QacWrapText 'The web buttons only open the pages named on them. Nothing from this computer is sent anywhere.' 13 '#5E6A62'
    [Windows.Controls.Grid]::SetColumn($pt, 1)
    [void]$pg.Children.Add($pt)
    [void]$Panel.Children.Add($pg)
}
