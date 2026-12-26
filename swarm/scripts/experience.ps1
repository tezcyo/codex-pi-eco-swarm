# Single writer, one keyed Markdown line per finding. Most recently updated first.
[CmdletBinding(DefaultParameterSetName='Save')]
param(
    [Parameter(Mandatory)][ValidatePattern('^[\p{L}\p{N}_.-]{1,48}\z')][string]$Key,
    [Parameter(Mandatory, ParameterSetName='Save')][ValidateNotNullOrEmpty()][string]$Note,
    [Parameter(Mandatory, ParameterSetName='Forget')][switch]$Forget,
    [Parameter(Mandatory, ParameterSetName='Measure')][ValidateSet('Pass','Rework')][string]$Outcome,
    [Parameter(Mandatory, ParameterSetName='Measure')][ValidateSet('Fit','Gap','None')][string]$ToolFit,
    [Parameter(ParameterSetName='Measure')][ValidateSet('Low','Medium','High')][string]$Cost
)
$ErrorActionPreference = 'Stop'
$base = Split-Path -Path $PSScriptRoot -Parent
$folder = Join-Path $base 'references'
$path = Join-Path $folder 'experience.md'
$tmp = "$path.tmp"
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$limit = 8192
$threshold = [Math]::Ceiling(0.8 * $limit)
foreach ($item in @($folder,$path)) {
    if ((Get-Item -LiteralPath $item -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'Refusing to update linked experience storage.'
    }
}
if ($Key -match '^(sk-|ghp_)') { throw 'Use a task category, never a credential.' }
if ($Outcome) {
    if (($Outcome -eq 'Rework') -ne [bool]$Cost) { throw 'Supply a cost band for rework only.' }
    $Key = "ds.$Key"
    if ($Key.Length -gt 48) { throw 'Use a category up to 45 characters.' }
} elseif (!$Forget) {
    if ($Key -like 'ds.*') { throw 'Use -Outcome to update DeepSeek statistics.' }
    $Note = ($Note -replace '\s+', ' ').Trim()
    if (!$Note -or $utf8.GetByteCount($Note) -gt 512) { throw 'Use a concise note (1-512 UTF-8 bytes).' }
    if ($Note -match '(?i)(?:\b(?:sk|ghp)[-_][A-Za-z0-9_-]{12,}|\bbearer\s+\S{8,}|(?:password|api[_-]?key|token|secret)\s*[:=]\s*\S+|-----BEGIN .*PRIVATE KEY)') {
        throw 'Possible secret. Nothing written.'
    }
}
# Exclusive temporary file also serializes simultaneous writers; never remove another writer's file.
$committed = $false
$stream = [IO.File]::Open($tmp, 'CreateNew', 'Write', 'None')
try {
    $old = [IO.File]::ReadAllLines($path, $utf8)
    if ($old[0] -cne '# Swarm') { throw 'Unexpected header. Original unchanged.' }
    if ($Outcome) {
        $stats = [ordered]@{ Pass=0; Rework=0; Low=0; Medium=0; High=0; Fit=0; Gap=0; None=0 }
        $prefix = "- [$Key] "
        foreach ($row in $old) {
            if (!$row.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { continue }
            foreach ($field in @($stats.Keys)) {
                if ($row -notmatch " $field=(\d+)\b") { throw 'Unknown stats format. Original unchanged.' }
                $stats[$field] = [int]$Matches[1]
            }
            break
        }
        $stats[$Outcome]++
        $stats[$ToolFit]++
        if ($Cost) { $stats[$Cost]++ }
        $totalItems = $stats.Pass + $stats.Rework
        $percent = [Math]::Round(100.0 * $stats.Pass / $totalItems, 1)
        $Note = "n=$totalItems firstPass=$percent% " + (($stats.Keys | ForEach-Object { "$_=$($stats[$_])" }) -join ' ')
    }
    $lines = [Collections.Generic.List[string]]::new()
    $seen = @{}
    $seen[$Key] = $true
    if (!$Forget) { $lines.Add("- [$Key] $Note") }
    foreach ($line in ($old | Select-Object -Skip 1)) {
        if (!$line.Trim()) { continue }
        if ($line -notmatch '^- \[([\p{L}\p{N}_.-]{1,48})\] (.+)$') { throw 'Unknown line format. Original unchanged.' }
        if (!$seen.ContainsKey($Matches[1]) -and ($Forget -or $Outcome -or $Matches[2] -cne $Note)) {
            $lines.Add($line)
            $seen[$Matches[1]] = $true
        }
    }
    $data = "# Swarm`n"
    $total = $utf8.GetByteCount($data + ($lines -join "`n") + "`n")
    $target = if ($total -ge $threshold) { 6144 } else { $limit }
    $removed = 0
    foreach ($line in $lines) {
        if ($utf8.GetByteCount($data + $line + "`n") -le $target) { $data += "$line`n" }
        else { $removed++ }
    }
    $bytes = $utf8.GetBytes($data)
    if ($bytes.Length -gt $limit) { throw 'Storage limit exceeded.' }
    $stream.Write($bytes,0,$bytes.Length)
    $stream.Flush($true)
    $stream.Dispose()
    [IO.File]::Replace($tmp, $path, [System.Management.Automation.Language.NullString]::Value)
    $committed = $true
    "Experience: $($bytes.Length)/$limit bytes. Pruned for size: $removed."
} finally {
    $stream.Dispose()
    if (!$committed -and [IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }
}
