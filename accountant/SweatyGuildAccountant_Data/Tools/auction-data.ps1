# grabs Blizzard's auction listings for every auction house your characters use, compares them
# to the last copy to guess what sold, and leaves the result where the game can read it
# (AddOns\SweatyGuildAccountant_Data\Data.lua). data (c) Blizzard Entertainment
# your API keys come from the addon's settings, by way of the file the game saves when you
# log out or /reload. they never get printed, or written anywhere else
#   -Setup   run it now, then every 30 minutes
#   -Remove  stop doing that, and delete the data
param(
  [switch]$Setup,
  [switch]$Remove,
  [string]$StateFolder = (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Sweaty Guild Accountant'),
  [string]$DataFolder = (Join-Path $PSScriptRoot '..'),
  [string]$WtfFolder = (Join-Path $PSScriptRoot '..\..\..\..\WTF'),
  [string]$TokenUrl = 'https://oauth.battle.net/token',
  [string]$ApiUrl # only for testing; it follows the region otherwise
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$TaskName = 'Sweaty Guild Accountant auction data'
$DataFile = Join-Path $DataFolder 'Data.lua'
$StatusFile = Join-Path $DataFolder 'Status.lua'
$LogFile = Join-Path $StateFolder 'log.txt'
$KeepDays = 7      # days of sales behind "sold per day"
$MaxGapHours = 3   # copies further apart say too little about what sold
$utf8 = New-Object System.Text.UTF8Encoding($false)
$epoch = New-Object DateTime(1970, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc))

function Write-Log([string]$text) {
  Write-Host $text
  $old = @(if (Test-Path $LogFile) { Get-Content $LogFile -Tail 200 })
  [IO.File]::WriteAllLines($LogFile, [string[]]($old + "$(Get-Date -Format 'yyyy-MM-dd HH:mm')  $text"), $utf8)
}

function Write-Status([string]$text) {
  Write-Log $text
  $now = [long]([DateTime]::UtcNow - $epoch).TotalSeconds
  Write-Lines $StatusFile @("SweatyGuildAccountantFeedStatus = { t = $now, text = `"$($text -replace '[\\"\r\n]', ' ')`" }",
    "SweatyGuildAccountantBackups = { $($backups -join ', ') }")
}

# every WoW account has its own file. the keys come from the one you played last that has them, the houses from all
function Read-Settings {
  $files = Get-ChildItem -Path (Join-Path $WtfFolder 'Account') -Directory |
    ForEach-Object { Join-Path $_.FullName 'SavedVariables\SweatyGuildAccountant_Data.lua' } |
    Where-Object { Test-Path $_ } | Get-Item | Sort-Object LastWriteTime -Descending
  $settings = @{}
  $houses = foreach ($file in $files) {
    $own = @{ clientId = ''; secret = ''; faction = ''; neutral = ''; region = 'us' }
    $text = [IO.File]::ReadAllText($file.FullName)
    foreach ($name in @($own.Keys)) {
      if ($text -match "\[`"$name`"\]\s*=\s*`"?(\w+)`"?") { $own[$name] = $Matches[1] }
    }
    if (-not $settings.clientId) { $settings = $own }
    # older versions of the addon only saved the two of one character. it may not have been on since the update
    $own.faction; $own.neutral
    if ($text -match '\["houses"\]\s*=\s*"([\d ]+)"') { $Matches[1] -split ' ' }
  }
  $settings.houses = @($houses | Where-Object { $_ } | Sort-Object -Unique)
  $settings
}

# never leave a half-written file behind for the game or the next run
function Write-Lines([string]$path, $lines) {
  [IO.File]::WriteAllLines("$path.tmp", [string[]]$lines, $utf8)
  Move-Item -LiteralPath "$path.tmp" -Destination $path -Force
}

# the addon loads one of these copies when you ask for new data without a reload
$Spares = 1..3 | ForEach-Object { Join-Path $DataFolder "..\SweatyGuildAccountant_Data$_" }
# there were eight up to 1.0.6
$OldSpares = 4..8 | ForEach-Object { Join-Path $DataFolder "..\SweatyGuildAccountant_Data$_" }

function Copy-ToSpares {
  $toc = [IO.File]::ReadAllLines((Join-Path $DataFolder 'SweatyGuildAccountant_Data.toc'))
  $new = $false
  foreach ($folder in $Spares) {
    if (-not (Test-Path $folder)) { New-Item -ItemType Directory -Path $folder | Out-Null; $new = $true }
    $name = Split-Path $folder -Leaf
    $lines = $toc -replace '^(## Title: .*)', "`$1 $($name[-1])" `
      -replace '^## Notes: .*', '## Notes: The same auction data again, so new data can be loaded without a reload. Leave it on.' `
      -replace '^## SavedVariables: .*', "## LoadOnDemand: 1`n## Dependencies: SweatyGuildAccountant"
    Write-Lines (Join-Path $folder "$name.toc") $lines
    foreach ($file in $DataFile, $StatusFile) {
      $target = Join-Path $folder (Split-Path $file -Leaf)
      if ((Test-Path $target) -and (Get-Item $target).LastWriteTimeUtc -eq (Get-Item $file).LastWriteTimeUtc) { continue }
      Copy-Item -LiteralPath $file -Destination "$target.tmp" -Force
      Move-Item -LiteralPath "$target.tmp" -Destination $target -Force
    }
  }
  $OldSpares | Where-Object { Test-Path $_ } | Remove-Item -Recurse -Force
  if ($new) { Write-Host 'Made the data folders. If the game is running, quit and start it again so it finds them.' }
}

function Get-Token([string]$id, [string]$secret) {
  $basic = [Convert]::ToBase64String($utf8.GetBytes("${id}:$secret"))
  (Invoke-RestMethod -Method Post -Uri $TokenUrl -Headers @{ Authorization = "Basic $basic" } -Body @{ grant_type = 'client_credentials' }).access_token
}

# the converter in Windows' own PowerShell can refuse files this big, so go around it
function Read-Json([string]$json) {
  if ($PSVersionTable.PSVersion.Major -gt 5) { return ConvertFrom-Json $json }
  Add-Type -AssemblyName System.Web.Extensions
  $reader = New-Object System.Web.Script.Serialization.JavaScriptSerializer
  $reader.MaxJsonLength = [int]::MaxValue
  $reader.DeserializeObject($json)
}

function Get-Listings([string]$token, [string]$region, [string]$path, [long]$since) {
  $api = if ($ApiUrl) { $ApiUrl } else { "https://$region.api.blizzard.com" }
  $request = [Net.HttpWebRequest]::Create("$api/data/wow/ruleset/$path`?namespace=dynamic-forever-$region")
  $request.Headers.Add('Authorization', "Bearer $token")
  $request.AutomaticDecompression = [Net.DecompressionMethods]'GZip, Deflate'
  $request.Timeout = 120000
  if ($since -gt 0) { $request.IfModifiedSince = $epoch.AddSeconds($since) }
  try { $response = $request.GetResponse() }
  catch {
    $web = $_.Exception.GetBaseException()
    while ($web -and -not ($web -is [Net.WebException])) { $web = $web.InnerException }
    if (-not $web) { $web = $_.Exception.InnerException }
    if ($web -is [Net.WebException] -and $web.Response -and [int]$web.Response.StatusCode -eq 304) { return }
    throw
  }
  try {
    $reader = New-Object IO.StreamReader($response.GetResponseStream(), $utf8)
    $json = $reader.ReadToEnd()
    $made = [long]($response.LastModified.ToUniversalTime() - $epoch).TotalSeconds
  } finally { $response.Close() }
  if ($made -le $since) { return }
  @{ time = $made; auctions = @((Read-Json $json).auctions) }
}

# the same key the addon uses: the item ID, plus the bonuses that make it "of the Falcon"
function Get-ItemKey($item) {
  if ($item.bonus_lists) { return "$($item.id)+" + ((@($item.bonus_lists) | Sort-Object { [int]$_ }) -join '+') }
  "$($item.id)"
}

# could this listing have run out since the last copy? Blizzard only gives rough times
function Test-Expired([string]$timeLeft, [double]$gapHours) {
  switch ($timeLeft) {
    'SHORT' { $true }
    'MEDIUM' { $gapHours -ge 0.5 }
    'LONG' { $gapHours -ge 2 }
    default { $false }
  }
}

# a smaller stack is a sale. a listing that went away early sold if it was as cheap as
# anything left, and was cancelled if not
function Get-Sold($before, $after, $cheapest, [double]$gapHours) {
  $sold = @{}
  foreach ($id in $before.Keys) {
    $old = $before[$id]
    $units = 0
    if ($after.ContainsKey($id)) { $units = $old.qty - $after[$id].qty }
    elseif (-not (Test-Expired $old.left $gapHours)) {
      $left = $cheapest[$old.key]
      if ($null -eq $left -or $old.unit -le $left) { $units = $old.qty }
    }
    if ($units -gt 0) { $sold[$old.key] = [long]$sold[$old.key] + $units }
  }
  $sold
}

function Read-Snapshot([string]$path) {
  $snapshot = @{ time = [long]0; listings = @{} }
  if (-not (Test-Path $path)) { return $snapshot }
  $lines = [IO.File]::ReadAllLines($path)
  $snapshot.time = [long]$lines[0]
  for ($i = 1; $i -lt $lines.Length; $i++) {
    $f = $lines[$i].Split("`t")
    $snapshot.listings[$f[0]] = @{ key = $f[1]; qty = [long]$f[2]; unit = [long]$f[3]; left = $f[4] }
  }
  $snapshot
}

# there used to be two houses, called faction and neutral. now it's their numbers: faction-items is 124-items
function Rename-Feed([string]$feed, $settings) {
  $side, $kind = $feed -split '-'
  if ($side -in 'faction', 'neutral' -and $settings.$side) { "$($settings.$side)-$kind" } else { $feed }
}
function Rename-Snapshots($settings) {
  foreach ($file in Get-ChildItem -Path $StateFolder -Filter '*-*.tsv') {
    $target = Join-Path $StateFolder "$(Rename-Feed $file.BaseName $settings).tsv"
    if ($target -ne $file.FullName) { Move-Item -LiteralPath $file.FullName -Destination $target -Force }
  }
}

# sales.tsv holds one line per day, feed and item: day, feed, item, units sold.
# item "*" is the number of minutes watched that day
function Read-Sales([string]$path, [long]$today, $settings) {
  $sales = @{}
  if (Test-Path $path) {
    foreach ($line in [IO.File]::ReadAllLines($path)) {
      $f = $line.Split("`t")
      if ([long]$f[0] -gt $today - $KeepDays) { $sales["$($f[0])`t$(Rename-Feed $f[1] $settings)`t$($f[2])"] = [long]$f[3] }
    }
  }
  $sales
}

function Update-Data {
  $settings = Read-Settings
  if (-not $settings.clientId -or -not $settings.secret) {
    Write-Status "No keys yet. Enter them in the addon's settings (the cog), then log out."
    return
  }
  if (-not $settings.houses) {
    Write-Status "Which auction house? Pick your realm type in the addon's settings (the cog), then log out."
    return
  }
  try { $token = Get-Token $settings.clientId $settings.secret }
  catch {
    $answer = $_.Exception.Response
    if ($answer -and [int]$answer.StatusCode -in 400, 401, 403) { Write-Status "Blizzard didn't accept the keys. Check them in the addon's settings (the cog)." }
    else { Write-Status "Couldn't reach Blizzard. It will try again." }
    return
  }
  $salesFile = Join-Path $StateFolder 'sales.tsv'
  $today = [long][math]::Floor(([DateTime]::UtcNow - $epoch).TotalDays)
  Rename-Snapshots $settings
  $sales = Read-Sales $salesFile $today $settings
  $changed = $false
  $failed = 0
  $tables = @{}
  $times = @{}

  foreach ($house in $settings.houses) {
    $table = $tables[$house] = @{}
    $times[$house] = [long]0
    foreach ($kind in 'items', 'commodities') {
      $feed = "$house-$kind"
      $file = Join-Path $StateFolder "$feed.tsv"
      $old = Read-Snapshot $file
      # Blizzard ignores the ruleset (the 1); the auction house number decides
      $path = "1/auctions/$house"
      if ($kind -eq 'commodities') { $path += '/commodities' }
      $new = $null
      try { $new = Get-Listings $token $settings.region $path $old.time }
      catch { $failed++; Write-Log "${feed}: $($_.Exception.Message)" } # keep the last copy, try again next time
      $listings = $old.listings
      $time = $old.time

      if ($new) {
        $changed = $true
        $listings = @{}
        $cheapest = @{}
        $time = $new.time
        foreach ($a in $new.auctions) {
          $qty = [long]$a.quantity
          $unit = if ($a.unit_price) { [long]$a.unit_price } elseif ($a.buyout -and $qty -gt 0) { [long][math]::Floor($a.buyout / $qty) } else { 0 }
          if ($unit -le 0) { continue } # bids only
          $key = Get-ItemKey $a.item
          $listings["$($a.id)"] = @{ key = $key; qty = $qty; unit = $unit; left = $a.time_left }
          if ($null -eq $cheapest[$key] -or $unit -lt $cheapest[$key]) { $cheapest[$key] = $unit }
        }
        $gap = ($time - $old.time) / 3600
        if ($old.time -gt 0 -and $gap -le $MaxGapHours) {
          $sold = Get-Sold $old.listings $listings $cheapest $gap
          $sold['*'] = [long][math]::Round($gap * 60)
          foreach ($key in $sold.Keys) { $sales["$today`t$feed`t$key"] = [long]$sales["$today`t$feed`t$key"] + $sold[$key] }
        }
        $lines = New-Object System.Collections.Generic.List[string]
        $lines.Add("$time")
        foreach ($id in $listings.Keys) { $l = $listings[$id]; $lines.Add("$id`t$($l.key)`t$($l.qty)`t$($l.unit)`t$($l.left)") }
        Write-Lines $file $lines
        Write-Log "${feed}: $($listings.Count) listings"
      }

      if ($time -gt $times[$house]) { $times[$house] = $time }
      foreach ($l in $listings.Values) {
        $row = $table[$l.key]
        if (-not $row) { $row = @{ price = $l.unit; listed = [long]0; sold = [long]0; feed = $feed }; $table[$l.key] = $row }
        if ($l.unit -lt $row.price) { $row.price = $l.unit }
        $row.listed += $l.qty
      }
    }
  }
  if ($failed -eq 2 * $settings.houses.Count) { Write-Status "Blizzard's auction data didn't answer. It will try again."; return }
  if (-not $changed) { Write-Status 'No newer copy yet.'; return }

  $lines = New-Object System.Collections.Generic.List[string]
  foreach ($k in $sales.Keys) { $lines.Add("$k`t$($sales[$k])") }
  Write-Lines $salesFile $lines

  $minutes = @{}
  foreach ($k in $sales.Keys) {
    $f = $k.Split("`t")
    if ($f[2] -eq '*') { $minutes[$f[1]] = [long]$minutes[$f[1]] + $sales[$k]; continue }
    $table = $tables[$f[1].Split('-')[0]]
    if (-not $table) { continue }
    $row = $table[$f[2]]
    if (-not $row) { $row = @{ price = 0; listed = 0; sold = [long]0; feed = $f[1] }; $table[$f[2]] = $row }
    $row.sold += $sales[$k]
  }

  # one string per item keeps the game's memory use low: price, listed, sold, minutes watched
  $out = New-Object System.Collections.Generic.List[string]
  $out.Add('-- written by Tools\auction-data.ps1. auction data (c) Blizzard Entertainment.')
  $out.Add('SweatyGuildAccountantFeed = { version = 2, houses = {')
  foreach ($house in $settings.houses) {
    $out.Add("[$house] = { t = $($times[$house]),")
    foreach ($key in $tables[$house].Keys) {
      $r = $tables[$house][$key]
      $out.Add("[`"$key`"]=`"$($r.price),$($r.listed),$($r.sold),$([long]$minutes[$r.feed])`",")
    }
    $out.Add('},')
  }
  $out.Add('} }')
  if ($settings.faction) {
    # until the game reloads, the older version of the addon looks here
    $out.Add('local feed = SweatyGuildAccountantFeed')
    $out.Add("feed.faction, feed.neutral = feed.houses[$($settings.faction)], feed.houses[$($settings.neutral)]")
    $out.Add('feed.t = feed.faction and feed.faction.t')
  }
  Write-Lines $DataFile $out
  Write-Status 'Fetched a newer copy.'
}

if ($Remove) {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
  if (Test-Path $StateFolder) { Remove-Item $StateFolder -Recurse -Force }
  Write-Lines $DataFile @('-- Turned off.')
  Write-Lines $StatusFile @('-- Turned off.')
  $Spares + $OldSpares | Where-Object { Test-Path $_ } | Remove-Item -Recurse -Force
  Write-Host "Stopped, and the data is deleted. To delete the keys too, click Forget keys in the addon's settings (the cog)."
  exit
}

New-Item -ItemType Directory -Force -Path $StateFolder | Out-Null
$backups = @()
try { $backups = @(& (Join-Path $PSScriptRoot 'export-ledger.ps1') -Auto -WtfFolder $WtfFolder -MarkFile (Join-Path $StateFolder 'exported.txt')) }
catch { Write-Log "Spreadsheets: $($_.Exception.Message)" }
try { Update-Data }
catch { Write-Status "Failed: $($_.Exception.Message)" }
try { Copy-ToSpares }
catch { Write-Log "Copies: $($_.Exception.Message)" }

if ($Setup) {
  # conhost --headless keeps a window from popping up over the game
  $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
  $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(30) -RepetitionInterval (New-TimeSpan -Minutes 30)
  $options = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -Priority 8 -ExecutionTimeLimit (New-TimeSpan -Minutes 15)
  Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $options -Force `
    -Description 'Copies Blizzard auction listings for the Sweaty Guild Accountant addon.' | Out-Null
  Write-Host 'Set up. It now checks for new data every 30 minutes while you are logged in to Windows.'
}
