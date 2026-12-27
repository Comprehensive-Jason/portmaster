# Tests the app of the installed fork with the real service: it must not load a web view in the
# background, open and unload the dashboard, and show a prompt window that answers connections.
# Called by test-installer.ps1, which adds the API key to the settings. Returns nothing, uses Check.
param([Parameter(Mandatory)][string]$Screenshots)
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Text; using System.Runtime.InteropServices;
public static class AppWindow {
  delegate bool Each(IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(Each e, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr w, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w, out uint p);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr w, uint m, IntPtr a, IntPtr b);
  public static IntPtr Find(uint pid, string title) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((w, l) => { uint p; GetWindowThreadProcessId(w, out p); var s = new StringBuilder(200); GetWindowText(w, s, 200);
      if (p == pid && IsWindowVisible(w) && s.ToString() == title) { found = w; return false; } return true; }, IntPtr.Zero);
    return found;
  }
  public static void Close(IntPtr w) { PostMessage(w, 16, IntPtr.Zero, IntPtr.Zero); }
}
"@

function Wait-Until([int]$seconds, [scriptblock]$condition) {
    $end = (Get-Date).AddSeconds($seconds)
    do { if (& $condition) { return $true }; Start-Sleep -Milliseconds 250 } while ((Get-Date) -lt $end)
    $false
}
function Window($title) { [AppWindow]::Find($app.Id, $title) }
function IsOpen($title) { (Window $title) -ne [IntPtr]::Zero }
function WebViews {
    # web view processes that descend from the app
    $all = Get-CimInstance Win32_Process
    $ids = @($app.Id); $new = $ids
    while ($new) { $new = @(($all | Where-Object { $new -contains $_.ParentProcessId -and $ids -notcontains $_.ProcessId }).ProcessId | Where-Object { $_ }); $ids += $new }
    @($all | Where-Object { $_.Name -eq 'msedgewebview2.exe' -and $ids -contains $_.ProcessId }).Count
}
function Screenshot($name) {
    $area = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $image = [Drawing.Bitmap]::new($area.Width, $area.Height)
    try { [Drawing.Graphics]::FromImage($image).CopyFromScreen($area.Location, [Drawing.Point]::Empty, $area.Size); $image.Save("$Screenshots\$name.png") }
    catch { Write-Host "No screenshot: $_" }
}
function PressButton($title, $text) {
    # The window can close at any moment, which is not an error.
    try {
        $window = Window $title
        if ($window -eq [IntPtr]::Zero) { return $false }
        $byName = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty, $text)
        $button = [Windows.Automation.AutomationElement]::FromHandle($window).FindFirst([Windows.Automation.TreeScope]::Descendants, $byName)
        if (-not $button) { return $false }
        $button.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
        $true
    } catch { $false }
}

function ButtonsFit($title) {
    # The Allow and Block buttons must be inside the window, without scrolling sideways.
    try {
        $window = [Windows.Automation.AutomationElement]::FromHandle((Window $title))
        $area = $window.Current.BoundingRectangle
        foreach ($text in 'Allow', 'Block') {
            $byName = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty, $text)
            # With many prompts, some are further down. That is fine, so only look at the visible rows.
            $boxes = @($window.FindAll([Windows.Automation.TreeScope]::Descendants, $byName) | ForEach-Object { $_.Current.BoundingRectangle } |
                Where-Object { -not $_.IsEmpty -and $_.Top -lt $area.Bottom })
            if (-not $boxes -or ($boxes | Where-Object { $_.Left -lt $area.Left -or $_.Right -gt $area.Right })) { return $false }
        }
        $true
    } catch { $false }
}

# Portmaster's database API
$socket = [Net.WebSockets.ClientWebSocket]::new()
$socket.Options.SetRequestHeader('Authorization', 'Bearer fork-test')
$socket.ConnectAsync('ws://127.0.0.1:817/api/database/v1', [Threading.CancellationToken]::None).Wait()
function Send($text) { $socket.SendAsync([ArraySegment[byte]]::new([Text.Encoding]::UTF8.GetBytes($text)), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).Wait() }
function Receive {
    $buffer = [ArraySegment[byte]]::new([byte[]]::new(65536)); $data = [IO.MemoryStream]::new()
    do {
        $part = $socket.ReceiveAsync($buffer, [Threading.CancellationToken]::None)
        if (-not $part.Wait(15000)) { throw 'The core did not answer' }
        $data.Write($buffer.Array, 0, $part.Result.Count)
    } until ($part.Result.EndOfMessage)
    [Text.Encoding]::UTF8.GetString($data.ToArray())
}
function ProbeProfile {
    Send '1|query|query core:profiles/local/'
    $found = $null
    while (($message = Receive) -notmatch '^1\|(done|error)') {
        if ($message -match '(?s)^1\|ok\|([^|]+)\|J(.*fork-probe.*)$') { $found = @{ Key = $Matches[1]; Value = $Matches[2] | ConvertFrom-Json -AsHashtable } }
    }
    $found
}
function Probe($url) {
    Start-Process $probePath -PassThru -WindowStyle Hidden -RedirectStandardOutput "$env:TEMP\fork-probe.txt" `
        -ArgumentList '-s', '-m', '20', '--retry', '3', '--retry-delay', '2', '--retry-all-errors', '-o', 'NUL', '-w', '"%{errormsg} %{http_code}"', $url
}
function ProbeResult($process) { if (-not $process.WaitForExit(90000)) { $process.Kill() }; "$(Get-Content "$env:TEMP\fork-probe.txt" -Tail 1)" }

# Skip the screens that the app shows on its first start and when the dashboard is first closed.
Send '0|create|core:ui/v1|J{"hideExitScreen":true,"introScreenFinished":true}'
Check 'first-run screens are off' ((Receive) -match '^0\|success')

$app = Get-Process portmaster
$null = Wait-Until 30 { (WebViews) -eq 0 }
Start-Sleep 5
$count = WebViews
Check 'no web view in the background' ($count -eq 0) "$count processes, $([math]::Round($app.PrivateMemorySize64 / 1MB)) MB private"

Start-Process "$pm\portmaster.exe"
Check 'dashboard opens' (Wait-Until 60 { IsOpen 'Portmaster' })
Start-Sleep 10
Screenshot 'dashboard'
[AppWindow]::Close((Window 'Portmaster'))
Check 'dashboard is unloaded when closed' (Wait-Until 30 { -not (IsOpen 'Portmaster') -and (WebViews) -eq 0 })

# Windows has curl. A copy gets its own app profile, so nothing else on this machine is asked about.
# Its path is long, because the prompt window has to fit those too.
$probePath = "$env:TEMP\A program with a long name\resources\app\a-folder-name-without-any-spaces-in-it\bin\fork-probe.exe"
$null = New-Item -ItemType Directory -Force (Split-Path $probePath)
Copy-Item "$env:SystemRoot\System32\curl.exe" $probePath -Force
$code = ProbeResult (Probe 'https://github.com')
Check 'test program connects' ($code -match '200$') $code
$probe = $null
$null = Wait-Until 20 { $script:probe = ProbeProfile; $script:probe }
if (-not $probe) { throw 'The test program has no app profile' }
$probe.Value.Config = @{ filter = @{ defaultAction = 'ask' } }
Send "2|update|$($probe.Key)|J$($probe.Value | ConvertTo-Json -Depth 20 -Compress)"
Check 'test program is set to ask' ((Receive) -match '^2\|success')

foreach ($case in @(@{ Button = 'Allow'; Url = 'https://www.debian.org'; Rule = '+' }, @{ Button = 'Block'; Url = 'https://www.kernel.org'; Rule = '-' })) {
    $name = $case.Button.ToLower()
    $before = @((ProbeProfile).Value.Config.filter.endpoints)
    $start = Get-Date
    $process = Probe $case.Url
    Check "prompt window opens ($name)" (Wait-Until 60 { IsOpen 'Portmaster Prompt' }) "$([math]::Round(((Get-Date) - $start).TotalSeconds, 1)) s"
    Start-Sleep 1
    Check "buttons are inside the prompt window ($name)" (Wait-Until 5 { ButtonsFit 'Portmaster Prompt' })
    Screenshot "prompt-$name"
    # One connection can ask more than once: for the address, and for the domain.
    $answers = 0
    $null = Wait-Until 90 { if (PressButton 'Portmaster Prompt' $case.Button) { $script:answers++; Start-Sleep 1 }; $process.HasExited }
    Check "prompts can be answered ($name)" ($answers -gt 0) "$answers"
    $code = ProbeResult $process
    Check "connection result ($name)" (($code -match '[23]\d\d$') -eq ($name -eq 'allow')) $code
    $rules = @((ProbeProfile).Value.Config.filter.endpoints | Where-Object { $_ -and $before -notcontains $_ })
    Check "answer is saved ($name)" ($rules -and -not ($rules | Where-Object { -not $_.StartsWith($case.Rule) })) ($rules -join ', ')
    Check "prompt window is unloaded ($name)" (Wait-Until 60 { -not (IsOpen 'Portmaster Prompt') -and (WebViews) -eq 0 })
}
Check 'app kept running' (-not $app.HasExited)
$socket.Dispose()
