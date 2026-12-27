#Requires -Version 7.0
[CmdletBinding(DefaultParameterSetName='Batch')]
param(
 [Parameter(Mandatory,ParameterSetName='Batch')][string]$BatchFile,
 [Parameter(ParameterSetName='Batch')][ValidateRange(1,9007199254740991)][long]$Sequence,
 [Parameter(Mandatory,ParameterSetName='Cursor')][switch]$Cursor,
 [Parameter(Mandatory,ParameterSetName='Note')][string]$Key,
 [Parameter(ParameterSetName='Note')][string]$Note,
 [Parameter(ParameterSetName='Note')][switch]$Forget,
 [Parameter(Mandatory,ParameterSetName='Migrate')][switch]$Migrate,
 [Parameter(Mandatory,ParameterSetName='Recover')][ValidateSet('experience.md','performance.json')][string]$Recover,
 [string]$Store = (Join-Path (Split-Path $PSScriptRoot -Parent) 'references')
)
$ErrorActionPreference='Stop'
$utf=[Text.UTF8Encoding]::new($false,$true)
# Resolve a managed Skill directory once. Personal files and subdirectories must remain regular.
if (!$PSBoundParameters.ContainsKey('Store')) {
    $skillDir=Get-Item -LiteralPath (Split-Path $PSScriptRoot -Parent) -Force
    if ($skillDir.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        $realDir=[string]($skillDir.Target | Select-Object -First 1)
        if (!$realDir) { throw 'Cannot resolve managed Skill directory. Specify an authorized -Store.' }
        if (![IO.Path]::IsPathRooted($realDir)) { $realDir=Join-Path $skillDir.Parent.FullName $realDir }
        $Store=Join-Path $realDir 'references'
    }
}
$Store=[IO.Path]::GetFullPath($Store)
$notes=Join-Path $Store 'experience.md'
$db=Join-Path $Store 'performance.json'
$now=[DateTime]::UtcNow
function Assert-RegularPath($p) {
    $item=Get-Item -LiteralPath $p -Force
    while ($item) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked storage refused.' }
        if ($item.PSIsContainer) { $item=$item.Parent } else { $item=$item.Directory }
    }
}
Assert-RegularPath $Store
foreach ($p in @($notes,$db,"$notes.bak","$db.bak")) {
    if (Test-Path -LiteralPath $p) { Assert-RegularPath $p }
}
function Read-Text($p) { [IO.File]::ReadAllText([IO.Path]::GetFullPath($p),$utf) }
function Convert-Compact($x) { ConvertTo-Json -InputObject $x -Depth 15 -Compress }
function Save-Atomic($p,$s,$limit) {
    if ($utf.GetByteCount($s) -gt $limit) { throw 'Capacity exceeded. Keep original data.' }
    $tmp="$p.$([guid]::NewGuid().ToString('N')).tmp"
    $f=[IO.File]::Open($tmp,'CreateNew','Write','None')
    try {
        try { $bytes=$utf.GetBytes($s); $f.Write($bytes,0,$bytes.Length); $f.Flush($true) }
        finally { $f.Dispose() }
        if ([IO.File]::Exists($p)) { [IO.File]::Replace($tmp,$p,"$p.bak") }
        else { [IO.File]::Move($tmp,$p) }
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
}
function Read-Stats($p) {
    $d=ConvertFrom-Json -InputObject (Read-Text $p) -AsHashtable
    if ($d.schema -ne 1 -or $d.rows -isnot [Collections.IDictionary] -or
        $d.legacy -isnot [Collections.IDictionary] -or $d.recent -isnot [array]) { throw 'Unknown statistics schema.' }
    foreach ($r in $d.rows.Values) {
        if ($r.n -lt 1 -or $r.pass -lt 0 -or $r.pass -gt $r.n -or $r.ew -lt 0 -or $r.ew -gt 1 -or !$r.day) { throw 'Invalid aggregate.' }
    }
    return $d
}
function Read-Notes($p) {
    $lines=[IO.File]::ReadAllLines($p,$utf)
    if ($lines[0] -cne '# Swarm') { throw 'Unknown experience format.' }
    foreach ($line in ($lines | Select-Object -Skip 1)) {
        if (!$line.Trim()) { continue }
        if ($line -notmatch '^- \[([\p{L}\p{N}_.-]{1,48})\] (.+)$') { throw 'Preserve unrecognized note.' }
        $line
    }
}
function Get-AgeWeight($r) {
    $days=($now.Date-[datetime]::ParseExact([string]$r.day,'yyyyMMdd',[cultureinfo]::InvariantCulture)).Days
    if ($days -le 30) {return 1.0}
    if ($days -le 90) {return 0.85}
    if ($days -le 180) {return 0.65}
    if ($days -le 365) {return 0.40}
    return 0.20
}
function Get-History($r) { 100*(0.6*$r.ew+0.4*$r.pass/$r.n) }
function Get-Bucket($q) {
    if ($q.category -notin ('extract research writing data script coding debug test review visual design planning'.Split(' '))) { throw 'Unknown category.' }
    foreach ($v in @($q.family,$q.version,$q.effort)) {
        if (!$v -or $v -notmatch '^[\w.+-]{1,64}$' -or $v -match '^(sk-|ghp_)') { throw 'Use normalized model identifiers.' }
    }
    if ($q.effort -notmatch '^(req-)?(off|minimal|low|medium|high|xhigh|max|ultra|persistent|unknown)$') { throw 'Unknown effort.' }
    if ($q.tag -and $q.tag -notmatch '^[a-z0-9_-]{1,20}$') { throw 'Invalid tag.' }
    return (@($q.category,$q.tag,$q.family,$q.version,$q.effort) -join '|').ToLowerInvariant()
}
function Get-Forecast($q,$bucket,$r) {
    if ($null -eq $q.base -or [double]$q.base -lt 0 -or [double]$q.base -gt 100) { throw 'Expected base percentage.' }
    $n=[int]$r.n
    $w=if ($n -ge 20) {0.75} elseif ($n -ge 10) {0.6} elseif ($n -ge 5) {0.4} elseif ($n) {0.2} else {0}
    $hist=$null; $rate=$null; $oldWeight=0.0; $oldValue=0.0; $fresh=0
    if ($n) {
        $fresh=Get-AgeWeight $r
        $w*=$fresh
        $hist=Get-History $r
        $rate=[math]::Round(100*$r.pass/$n,1)
    }
    if ($n -lt 5 -and $q.previous -and $q.previous -ne $q.version) {
        $parts=$bucket.Split('|')
        if ($q.previous -notmatch '^[\w.+-]{1,64}$') { throw 'Bad previous version.' }
        $parts[3]=$q.previous.ToLowerInvariant()
        $old=$stats.rows[($parts -join '|')]
        if ($old) {
            $cap=switch ($q.change) { 'minor' {0.20} 'major' {0.10} 'generation' {0.05} 'different' {0} default {0.10} }
            $fade=if ($n -eq 0) {1} elseif ($n -le 2) {0.50} else {0.25}
            $oldWeight=$cap*$fade*(Get-AgeWeight $old)
            $oldValue=Get-History $old
        }
    }
    $forecast=(1-$w-$oldWeight)*[double]$q.base+$w*[double]$hist+$oldWeight*$oldValue
    [ordered]@{bucket=$bucket;n=$n;firstPassPct=$rate;historyPct=$hist;historyWeight=$w;oldWeight=$oldWeight
      ageFactor=$fresh;forecast=[math]::Round($forecast,2);cost=$r.cost;tools=$r.tools;outcomes=$r.outcomes}
}
function Update-Metric($r,$event,$sign) {
    foreach ($name in @('cost','tools','outcomes')) {
        $k=$event[$name]
        $r[$name][$k]=[int]$r[$name][$k]+$sign
    }
    $r.pass+=$sign*$event.y
}
function Get-Stamp($bucket,$id) {
    # Do not log raw user identifiers. Namespace by task class, model family, version and effort.
    $p=$bucket.Split('|')
    $scope=(@($p[0],$p[2],$p[3],$p[4],$id) -join '|').ToLowerInvariant()
    $h=[Security.Cryptography.SHA256]::Create()
    try { [Convert]::ToBase64String($h.ComputeHash($utf.GetBytes($scope)),0,12) } finally { $h.Dispose() }
}
function Update-Measure($q,$bucket) {
    if ($q.exclusion) {
        if ($q.exclusion -notin 'infra','cancelled','changed','invalid','unverified','probe','notStarted') { throw 'Unknown exclusion.' }
        return @{excluded=$q.exclusion}
    }
    if (!$q.id -or $q.id -notmatch '^[a-z0-9_-]{6,64}$' -or $q.outcome -notin 'Direct','LocalFix','SelfFix','Takeover','Failed' -or
        $q.toolFit -notin 'Fit','Gap','None' -or $q.cost -notin 'None','Low','Medium','High') { throw 'Incomplete quality record.' }
    $y=[int]($q.outcome -eq 'Direct')
    if (($y -eq 1) -ne ($q.cost -eq 'None')) { throw 'Pass requires None. Rework needs a cost band.' }
    $e=@{id=$q.id;b=$bucket;y=$y;cost=$q.cost;tools=$q.toolFit;outcomes=$q.outcome}
    $r=$stats.rows[$bucket]
    $stamp=Get-Stamp $bucket $q.id
    $prior=$stats.recent | Where-Object { $_.id -eq $q.id -and (Get-Stamp $_.b $_.id) -ceq $stamp } | Select-Object -First 1
    if ($q.Contains('correct') -and $q.correct -isnot [bool]) { throw 'correct requires a JSON boolean' }
    if (!$q.correct -and $seenIds.Contains($stamp)) { return @{duplicate=$q.id} }
    if ($prior) {
        if (!$q.correct) { return @{duplicate=$q.id} }
        if ($prior.b -ne $bucket -or !$r) { throw 'Correction must use the original bucket.' }
        Update-Metric $r $prior -1
        $r.ew+=($y-$prior.y)*$prior.factor
        foreach ($k in $e.Keys) { $prior[$k]=$e[$k] }
    } else {
        if ($q.correct) { throw 'Correction outside recent window. Do not count twice.' }
        [void]$seenIds.Add($stamp)
        $fifo.Enqueue($stamp)
        if (!$r) {
            $r=@{n=0;pass=0;ew=0.0;cost=@{};tools=@{};outcomes=@{}}
            $stats.rows[$bucket]=$r
        }
        $r.n++
        $a=if ($r.n -eq 1) {1.0} elseif ($r.n -lt 5) {0.25} elseif ($r.n -lt 10) {0.20} elseif ($r.n -lt 20) {0.15} else {0.10}
        $r.ew=$a*$y+(1-$a)*$r.ew
        $r.day=$now.ToString('yyyyMMdd')
        foreach ($v in $stats.recent) { if ($v.b -eq $bucket) { $v.factor*=(1-$a) } }
        $e.factor=$a
        $stats.recent=@(@($e)+@($stats.recent) | Select-Object -First 32)
    }
    Update-Metric $r $e 1
    $r.ew=[math]::Min(1.0,[math]::Max(0.0,[double]$r.ew))
    $dirty.Value=$true
    return @{id=$q.id;n=$r.n;pass=$r.pass}
}

$requests=@()
if ($BatchFile) {
    $requests=@(ConvertFrom-Json -InputObject (Read-Text $BatchFile) -AsHashtable)
    if (!$requests.Count) { throw 'Empty batch.' }
}
$writing=$Migrate -or $Recover -or $Key -or ($requests.op -contains 'record')
$mutex=$null
$owned=$false
$changed=$false
$dirty=[ref]$changed
try {
    if ($writing) {
        # Exclusive OS handle releases on process exit, including interrupted writes.
        $lock=Join-Path $Store '.swarm.lock'
        if (Test-Path -LiteralPath $lock) { Assert-RegularPath $lock }
        $mutex=[IO.FileStream]::new($lock,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None,4096,[IO.FileOptions]::DeleteOnClose)
        $owned=$true
        $owner=$utf.GetBytes("$PID $((Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks)")
        $mutex.SetLength(0); $mutex.Write($owner,0,$owner.Length); $mutex.Flush()
    }
    if ($Recover) {
        $p=Join-Path $Store $Recover
        $backup="$p.bak"
        if ($p -eq $db) { $null=Read-Stats $backup; $limit=65536 } else { $null=Read-Notes $backup; $limit=8192 }
        if ((Get-Item -LiteralPath $backup).Length -gt $limit) { throw 'Backup too large.' }
        if ([IO.File]::Exists($p)) {
            $bad="$p.$([guid]::NewGuid().ToString('N')).preserved"
            [IO.File]::Copy($p,$bad,$false)
        }
        $tmp="$p.$([guid]::NewGuid().ToString('N')).tmp"
        [IO.File]::Copy($backup,$tmp,$false)
        [IO.File]::Move($tmp,$p,$true)
        "Restored $Recover. Previous file preserved if present."
        return
    }
    if ($Migrate -or $BatchFile -or $Cursor) {
        if ([IO.File]::Exists($db)) { $stats=Read-Stats $db }
        else { $stats=@{schema=1;rows=@{};recent=@();legacy=@{}} }
    }
    if ($Cursor) {
        Convert-Compact @{last=[long]$stats.last;next=([long]$stats.last+1)}
        return
    }
    if ($Sequence) {
        if (!$writing) { throw 'Sequence requires a write batch.' }
        if ($Sequence -le [long]$stats.last) {
            Convert-Compact @{skipped=$true;sequence=$Sequence;last=$stats.last;reason='already applied or stale'}
            return
        }
        if ($Sequence -ne ([long]$stats.last+1)) { throw 'Missing earlier batch. No write.' }
    }
    if ($Key -or $Migrate) {
        $lines=@(Read-Notes $notes)
        $keep=[Collections.Generic.List[string]]::new()
        $seen=@{}
        if ($Key) {
            if ($Key -notmatch '^[\p{L}\p{N}_.-]{1,48}$' -or $Key -match '^(ds\.|sk-|ghp_)') { throw 'Use a non-sensitive note key.' }
            if (!$Forget) {
                $Note=($Note -replace '\s+',' ').Trim()
                if (!$Note -or $utf.GetByteCount($Note) -gt 512 -or $Note -match '(?i)(sk-|ghp_|bearer\s+|private key|(?:password|token|secret|api[_-]?key)\s*[:=])') { throw 'Use a short non-sensitive note.' }
                $keep.Add("- [$Key] $Note")
            }
            $seen[$Key]=$true
        }
        foreach ($line in $lines) {
            $null=$line -match '^- \[([^\]]+)\] (.+)$'
            $k=$Matches[1]; $body=$Matches[2]
            if ($k -like 'ds.*') {
                if (!$Migrate) { throw 'Run -Migrate before editing legacy statistics.' }
                if ($body -notmatch '^n=\d+ firstPass=[\d.,]+% (?:[A-Za-z]+=\d+\s*)+$') { throw 'Unrecognized legacy line.' }
                $stats.legacy[$k]=$body; $changed=$true
                continue
            }
            if (!$seen[$k] -and ($Forget -or !$Note -or $body -cne $Note -or $k -like 'pin.*')) { $keep.Add($line) }
            $seen[$k]=$true
        }
        if ($Migrate -and $changed) {
            Save-Atomic $db (Convert-Compact $stats) 65536
        }
        $header="# Swarm`n"
        $size=$utf.GetByteCount($header+($keep -join "`n")+"`n")
        $target=if ($size -ge 6554) { 5488 } else { 8192 }
        $data=$header
        $orderedLines=@($keep | Where-Object { $_ -match '^- \[pin\.' })+@($keep | Where-Object { $_ -notmatch '^- \[pin\.' })
        $removed=0
        foreach ($line in $orderedLines) {
            if ($utf.GetByteCount($data+$line+"`n") -le $target) { $data+="$line`n" }
            elseif ($line -match '^- \[pin\.' -or ($Key -and $line.StartsWith("- [$Key] "))) { throw 'Merge protected notes before saving.' }
            else { $removed++ }
        }
        if ($data -cne (Read-Text $notes)) { Save-Atomic $notes $data 8192 }
        "Notes saved. Trimmed $removed."
        return
    }
    $results=[Collections.Generic.List[object]]::new()
    $protected=@{}
    $fifo=[Collections.Generic.Queue[string]]::new()
    $seenIds=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($stamp in $stats.stamps) { if ($stamp -and $seenIds.Add($stamp)) { $fifo.Enqueue($stamp) } }
    foreach ($ev in $stats.recent) {
        $stamp=Get-Stamp $ev.b $ev.id
        if ($seenIds.Add($stamp)) { $fifo.Enqueue($stamp) }
    }
    $newKeys=@{}
    foreach ($q in $requests) {
        if ($q.op -eq 'record' -and !$q.exclusion) { $newKeys[(Get-Bucket $q)]=$true }
    }
    $fold=$newKeys.Count -gt 120
    foreach ($q in $requests) {
        if ($q.op -eq 'record' -and $q.exclusion) { $results.Add((Update-Measure $q '')); continue }
        $bucket=Get-Bucket $q
        $sourceBucket=$bucket
        if ($q.tag -and !$stats.rows[$bucket]) {
            $parts=$bucket.Split('|'); $parts[1]=''
            $primary=$parts -join '|'
            if ($fold -or (($q.op -eq 'forecast' -or $q.correct) -and $stats.rows[$primary])) { $bucket=$primary }
        }
        $protected[$bucket]=$true
        if ($q.op -eq 'forecast') { $results.Add((Get-Forecast $q $bucket $stats.rows[$bucket])) }
        elseif ($q.op -eq 'record') { $results.Add((Update-Measure $q $bucket)) }
        else { throw 'Use forecast or record.' }
        if ($bucket -ne $sourceBucket) { $results[$results.Count-1]['aggregatedTo']=$bucket }
    }
    if ($changed -or $Sequence) {
        if ($Sequence) { $stats['last']=$Sequence }
        while ($fifo.Count -gt 512) { [void]$fifo.Dequeue() }
        $stats['stamps']=$fifo.ToArray()
        $json=Convert-Compact $stats
        if ($utf.GetByteCount($json) -ge 52429) {
            foreach ($ev in $stats.recent) { $protected[$ev.b]=$true }
            $sorted=@($stats.rows.Keys | Where-Object { !$protected[$_] } | Sort-Object { $stats.rows[$_].day },{ $stats.rows[$_].n })
            foreach ($b in $sorted) {
                if ($utf.GetByteCount($json) -le 44564) { break }
                $stats.rows.Remove($b)
                $json=Convert-Compact $stats
            }
        }
        if ($utf.GetByteCount($json) -gt 65536) {
            throw "Capacity exceeded. No changes committed for all $($requests.Count) requests, sequence $Sequence unchanged. Split the original batch into groups of at most 64 model buckets, preserving IDs and assigning consecutive sequences."
        }
        Save-Atomic $db $json 65536
    }
    Convert-Compact ($results.ToArray())
} finally {
    if ($owned) { $mutex.Dispose() }
}
