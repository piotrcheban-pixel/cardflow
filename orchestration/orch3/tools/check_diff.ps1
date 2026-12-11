param(
  [string]$Root = 'C:\Users\piotr\OneDrive\Desktop\CardFlow',
  [string]$CodeCsv = 'orchestration\orch3\baseline\hashes_start.csv',
  [string]$Orch3Csv = 'orchestration\orch3\baseline\hashes_orch3_start.csv'
)
$ErrorActionPreference = 'Stop'
function Compare-Manifest([string]$csv, [string]$label) {
  $full = Join-Path $Root $csv
  if (-not (Test-Path $full)) { Write-Output "$($label): NO_MANIFEST ($csv)"; return }
  $rows = Import-Csv $full
  $changed = @(); $deleted = @()
  foreach ($r in $rows) {
    $p = Join-Path $Root ($r.Path -replace '/','\')
    if (-not (Test-Path $p)) { $deleted += $r.Path; continue }
    if ((Get-FileHash $p -Algorithm SHA256).Hash -ne $r.SHA256) { $changed += $r.Path }
  }
  Write-Output "$($label): MODIFIED=$($changed.Count) DELETED=$($deleted.Count)"
  if ($changed.Count) { Write-Output "$($label) CHANGED:"; $changed | Sort-Object | ForEach-Object { Write-Output "  $_" } }
  if ($deleted.Count) { Write-Output "$($label) DELETED:"; $deleted | Sort-Object | ForEach-Object { Write-Output "  $_" } }
}
function List-New([string]$dir, [string]$csv) {
  $full = Join-Path $Root $csv
  $seen = @{}
  if (Test-Path $full) { Import-Csv $full | ForEach-Object { $seen[$_.Path] = $true } }
  $base = Join-Path $Root $dir
  if (-not (Test-Path $base)) { return }
  $new = Get-ChildItem $base -Recurse -File -ErrorAction SilentlyContinue |
    ForEach-Object { $_.FullName.Substring($Root.Length+1).Replace('\','/') } |
    Where-Object { -not $seen.ContainsKey($_) }
  if ($new) { Write-Output "NEW under ${dir}:"; $new | Sort-Object | ForEach-Object { Write-Output "  $_" } }
}
Compare-Manifest $CodeCsv 'CODE'
Compare-Manifest $Orch3Csv 'ORCH3'
List-New 'orchestration/orch3' $Orch3Csv

