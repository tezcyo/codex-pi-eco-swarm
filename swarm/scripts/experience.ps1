# Single writer, one keyed Markdown line per finding. Most recently updated first.
[CmdletBinding(DefaultParameterSetName='Save')]
param(
    [Parameter(Mandatory)][ValidatePattern('^[\p{L}\p{N}_.-]{1,48}\z')][string]$Key,
    [Parameter(Mandatory, ParameterSetName='Save')][ValidateNotNullOrEmpty()][string]$Note,
    [Parameter(Mandatory, ParameterSetName='Forget')][switch]$Forget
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
if (!$Forget) {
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
    $lines = [Collections.Generic.List[string]]::new()
    $seen = @{}
    $seen[$Key] = $true
    if (!$Forget) { $lines.Add("- [$Key] $Note") }
    foreach ($line in ($old | Select-Object -Skip 1)) {
        if (!$line.Trim()) { continue }
        if ($line -notmatch '^- \[([\p{L}\p{N}_.-]{1,48})\] (.+)$') { throw 'Unknown line format. Original unchanged.' }
        if (!$seen.ContainsKey($Matches[1]) -and ($Forget -or $Matches[2] -cne $Note)) {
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
