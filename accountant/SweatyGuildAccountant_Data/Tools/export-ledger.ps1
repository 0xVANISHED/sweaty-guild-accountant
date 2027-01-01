# makes spreadsheets, the discord reports and backups out of the ledger the game saved
#   -Auto  for the auction data helper: does nothing unless the game saved something newer. says how old the backups are
# has to work with the powershell that comes with windows
param(
  [string]$WtfFolder = (Join-Path $PSScriptRoot '..\..\..\..\WTF'),
  [string]$OutFolder = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Sweaty Guild Accountant'),
  [switch]$Auto,
  [string]$MarkFile
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
$utf8 = New-Object System.Text.UTF8Encoding($false)
$epoch = New-Object DateTime(1970, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc))

function ConvertFrom-LuaString([string]$s) {
  [regex]::Replace($s, '\\(\d{1,3}|.)', {
    param($m) $c = $m.Groups[1].Value
    if ($c -match '^\d') { [string][char][int]$c } elseif ($c -eq 'n') { "`n" } elseif ($c -eq 'r') { '' } else { $c }
  })
}

# the export is a flat list of strings: "#book|folder/file", "#sheet|name", then rows "a|b|c",
# and "#text|folder/file" or "#backup|folder/file|time" followed by plain lines. the folder is the guild, or
# "Everything (private)"
function Read-Books([string]$path) {
  $books = New-Object System.Collections.ArrayList
  $inExport = $false
  $text = $null
  foreach ($line in [IO.File]::ReadAllLines($path, $utf8)) {
    if ($line -match '^SweatyGuildAccountantExport\s*=') { $inExport = $true; continue }
    if (-not $inExport) { continue }
    if ($line -match '^\}') { break }
    if ($line -notmatch '^\s*(?:\[\d+\]\s*=\s*)?"(.*)",?(\s*--.*)?$') { continue }
    $value = ConvertFrom-LuaString $Matches[1]
    $cells = @($value -split '\|')
    if ($cells[0] -in '#text', '#backup') {
      $text = New-Object System.Collections.ArrayList
      [void]$books.Add(@{ file = $cells[1]; text = $text; time = $cells[2] })
    } elseif ($cells[0] -eq '#book') {
      $text = $null
      $sheets = New-Object System.Collections.ArrayList
      [void]$books.Add(@{ file = $cells[1]; sheets = $sheets })
    } elseif ($null -ne $text) { [void]$text.Add($value)
    } elseif ($cells[0] -eq '#sheet') {
      $rows = New-Object System.Collections.ArrayList
      [void]$sheets.Add(@{ name = $cells[1]; rows = $rows })
    } else { [void]$rows.Add($cells) }
  }
  , $books
}

function Get-ColumnName([int]$n) {
  $s = ''
  while ($n -gt 0) { $n--; $s = [string][char](65 + $n % 26) + $s; $n = [int][math]::Floor($n / 26) }
  $s
}

function Get-SheetXml($rows) {
  $types = @($rows[0] | ForEach-Object { if ($_ -match '~(.)$') { $Matches[1] } else { 's' } })
  $widths = @($rows[0] | ForEach-Object { ($_ -replace '~.$', '').Length + 4 })
  foreach ($row in $rows) {
    for ($c = 0; $c -lt $types.Count; $c++) { if ($c -lt $row.Count) { $widths[$c] = [math]::Min(45, [math]::Max($widths[$c], $row[$c].Length + 2)) } }
  }
  $x = New-Object System.Text.StringBuilder
  [void]$x.Append('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
  [void]$x.Append('<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols>')
  for ($c = 0; $c -lt $types.Count; $c++) { [void]$x.Append("<col min=`"$($c+1)`" max=`"$($c+1)`" width=`"$($widths[$c])`" customWidth=`"1`"/>") }
  [void]$x.Append('</cols><sheetData>')
  for ($r = 0; $r -lt $rows.Count; $r++) {
    [void]$x.Append("<row r=`"$($r+1)`">")
    for ($c = 0; $c -lt $types.Count; $c++) {
      $v = if ($c -lt $rows[$r].Count) { $rows[$r][$c] } else { '' }
      $ref = "$(Get-ColumnName ($c+1))$($r+1)"
      if ($r -eq 0) { $v = $v -replace '~g$', ' (gold)' -replace '~i$', '' }
      if ($r -gt 0 -and $types[$c] -ne 's') {
        if ($v -ne '') { [void]$x.Append("<c r=`"$ref`" s=`"$(if ($types[$c] -eq 'g') { 2 } else { 3 })`"><v>$v</v></c>") }
      } elseif ($v -ne '') {
        $style = if ($r -eq 0) { 1 } else { 0 }
        [void]$x.Append("<c r=`"$ref`" s=`"$style`" t=`"inlineStr`"><is><t>$([Security.SecurityElement]::Escape($v))</t></is></c>")
      }
    }
    [void]$x.Append('</row>')
  }
  [void]$x.Append("</sheetData><autoFilter ref=`"A1:$(Get-ColumnName $types.Count)$($rows.Count)`"/></worksheet>")
  $x.ToString()
}

function Write-Workbook([string]$path, $sheets) {
  $ns = 'http://schemas.openxmlformats.org'
  $head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
  $types = "$head<Types xmlns=`"$ns/package/2006/content-types`"><Default Extension=`"rels`" ContentType=`"application/vnd.openxmlformats-package.relationships+xml`"/><Default Extension=`"xml`" ContentType=`"application/xml`"/><Override PartName=`"/xl/workbook.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml`"/><Override PartName=`"/xl/styles.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml`"/>"
  $book = "$head<workbook xmlns=`"$ns/spreadsheetml/2006/main`" xmlns:r=`"$ns/officeDocument/2006/relationships`"><sheets>"
  $rels = "$head<Relationships xmlns=`"$ns/package/2006/relationships`">"
  $files = @{}
  for ($i = 1; $i -le $sheets.Count; $i++) {
    $types += "<Override PartName=`"/xl/worksheets/sheet$i.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml`"/>"
    $book += "<sheet name=`"$($sheets[$i-1].name)`" sheetId=`"$i`" r:id=`"rId$i`"/>"
    $rels += "<Relationship Id=`"rId$i`" Type=`"$ns/officeDocument/2006/relationships/worksheet`" Target=`"worksheets/sheet$i.xml`"/>"
    $files["xl/worksheets/sheet$i.xml"] = Get-SheetXml $sheets[$i-1].rows
  }
  $files['[Content_Types].xml'] = "$types</Types>"
  $files['xl/workbook.xml'] = "$book</sheets></workbook>"
  $files['xl/_rels/workbook.xml.rels'] = "$rels<Relationship Id=`"rIdStyles`" Type=`"$ns/officeDocument/2006/relationships/styles`" Target=`"styles.xml`"/></Relationships>"
  $files['_rels/.rels'] = "$head<Relationships xmlns=`"$ns/package/2006/relationships`"><Relationship Id=`"rId1`" Type=`"$ns/officeDocument/2006/relationships/officeDocument`" Target=`"xl/workbook.xml`"/></Relationships>"
  $files['xl/styles.xml'] = "$head<styleSheet xmlns=`"$ns/spreadsheetml/2006/main`"><numFmts count=`"1`"><numFmt numFmtId=`"164`" formatCode=`"#,##0.00##`"/></numFmts><fonts count=`"2`"><font><sz val=`"11`"/><name val=`"Calibri`"/></font><font><b/><sz val=`"11`"/><name val=`"Calibri`"/></font></fonts><fills count=`"3`"><fill><patternFill patternType=`"none`"/></fill><fill><patternFill patternType=`"gray125`"/></fill><fill><patternFill patternType=`"solid`"><fgColor rgb=`"FFFFE699`"/></patternFill></fill></fills><borders count=`"1`"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count=`"1`"><xf numFmtId=`"0`" fontId=`"0`" fillId=`"0`" borderId=`"0`"/></cellStyleXfs><cellXfs count=`"4`"><xf numFmtId=`"0`" fontId=`"0`" fillId=`"0`" borderId=`"0`" xfId=`"0`"/><xf numFmtId=`"0`" fontId=`"1`" fillId=`"2`" borderId=`"0`" xfId=`"0`" applyFont=`"1`" applyFill=`"1`"/><xf numFmtId=`"164`" fontId=`"0`" fillId=`"0`" borderId=`"0`" xfId=`"0`" applyNumberFormat=`"1`"/><xf numFmtId=`"3`" fontId=`"0`" fillId=`"0`" borderId=`"0`" xfId=`"0`" applyNumberFormat=`"1`"/></cellXfs><cellStyles count=`"1`"><cellStyle name=`"Normal`" xfId=`"0`" builtinId=`"0`"/></cellStyles></styleSheet>"

  $stream = [IO.File]::Open($path, 'Create')
  $zip = New-Object IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Create)
  try {
    foreach ($name in $files.Keys) {
      $out = $zip.CreateEntry($name).Open()
      $bytes = $utf8.GetBytes($files[$name])
      $out.Write($bytes, 0, $bytes.Length)
      $out.Dispose()
    }
  } finally { $zip.Dispose(); $stream.Dispose() }
}

# the last backup of a day, for the last 5 days that have one. files with another name aren't ours
function Remove-OldBackups([string]$folder) {
  Get-ChildItem -LiteralPath $folder -Filter *.txt | Where-Object { $_.Name -match '^\d{4}-\d\d-\d\d, \d+ rows( \(other account\))?\.txt$' } |
    Group-Object { $_.Name -replace ', \d+ rows', '' } | Group-Object { $_.Name -replace '^.{10}', '' } | ForEach-Object {
      $days = @($_.Group | Sort-Object Name -Descending)
      for ($i = 0; $i -lt $days.Count; $i++) {
        @($days[$i].Group | Sort-Object LastWriteTimeUtc -Descending) | Select-Object -Skip ([int]($i -lt 5)) | Remove-Item -Force -ErrorAction SilentlyContinue
      }
    }
}

# ["guild"] = when its newest backup was made
function Get-BackupTimes {
  foreach ($guild in Get-ChildItem -LiteralPath $OutFolder -Directory -ErrorAction SilentlyContinue) {
    $folder = Join-Path $guild.FullName 'Backups'
    $newest = if (Test-Path -LiteralPath $folder) { Get-ChildItem -LiteralPath $folder -Filter *.txt | Sort-Object LastWriteTimeUtc | Select-Object -Last 1 }
    if ($newest) { "[`"$($guild.Name)`"] = $([long]($newest.LastWriteTimeUtc - $epoch).TotalSeconds)" }
  }
}

# one for each WoW account
$saved = @(Get-ChildItem -Path (Join-Path $WtfFolder 'Account') -Directory |
  ForEach-Object { Join-Path $_.FullName 'SavedVariables\SweatyGuildAccountant.lua' } |
  Where-Object { Test-Path $_ } | Get-Item | Sort-Object FullName)
if (-not $saved) {
  if ($Auto) { return }
  Write-Host 'No saved ledger yet. Log in with the addon on, then log out, and run this again.'
  exit 1
}
$stamp = "$($saved.LastWriteTimeUtc.Ticks)"
if ($Auto -and (Test-Path $MarkFile) -and [IO.File]::ReadAllText($MarkFile) -eq $stamp) { Get-BackupTimes; return }
Write-Host "Ledger saved by the game on $($saved.LastWriteTime -join ' and '). It saves when you log out."
$complete = $true
$written = @{}
$private = Join-Path $OutFolder 'Everything (private)'
New-Item -ItemType Directory -Force -Path $OutFolder, $private | Out-Null
# up to 1.0.6 your own ledger was in the guild's folder
foreach ($old in Get-ChildItem -Path (Join-Path $OutFolder '*\My personal ledger.xlsx'), (Join-Path $OutFolder '*\My personal ledger (other account).xlsx')) {
  $name = $old.Name -replace 'ledger', "ledger, $($old.Directory.Name)"
  Move-Item -LiteralPath $old.FullName -Destination (Join-Path $private $name) -Force -ErrorAction SilentlyContinue
}
foreach ($book in $saved | ForEach-Object { Read-Books $_.FullName } | ForEach-Object { $_ }) {
  $extension = if ($book.text) { 'txt' } else { 'xlsx' }
  $target = $OutFolder
  foreach ($part in $book.file -split '/') { $target = Join-Path $target ($part -replace '[\\:*?"<>|]', '_') }
  # two accounts in the same guild have a ledger each
  while ($written["$target.$extension"]) { $target += ' (other account)' }
  $target += ".$extension"
  $written[$target] = $true
  try {
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    if ($book.text) { [IO.File]::WriteAllText($target, ($book.text -join "`r`n"), $utf8) } else { Write-Workbook $target $book.sheets }
    if ($book.time) { [IO.File]::SetLastWriteTimeUtc($target, $epoch.AddSeconds($book.time)) }
    Write-Host "Wrote $target"
  }
  catch [IO.IOException] { Write-Host "Couldn't write $target. Close it in Excel and run this again."; $complete = $false }
}
Get-ChildItem -LiteralPath $OutFolder -Directory | ForEach-Object { Join-Path $_.FullName 'Backups' } |
  Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { Remove-OldBackups $_ }
if ($Auto) {
  if ($complete) { [IO.File]::WriteAllText($MarkFile, $stamp) } # otherwise try again next time
  Get-BackupTimes
  return
}
if ($env:OS -eq 'Windows_NT') { Invoke-Item $OutFolder }
