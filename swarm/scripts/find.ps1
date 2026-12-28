#requires -Version 7.0
# Search only. The caller establishes a capability gap and supplies public keywords.
[CmdletBinding()]
param([switch]$Gap,[switch]$Offline,[switch]$Complex,[string]$Query,[string]$Owner)
$ErrorActionPreference='Stop'
function Write-Route($route,$reason,$items=@()) {
    [ordered]@{route=$route;reason=$reason;items=@($items)} | ConvertTo-Json -Compress -Depth 4
}
if (!$Gap -or $Offline) { Write-Route local $(if($Offline){'offline'}else{'no-gap'}); return }
if ($Complex) {
    if (Test-Path -LiteralPath "$PSScriptRoot/../references/find-skills.md" -PathType Leaf) {
        Write-Route guide 'references/find-skills.md'
    } else { Write-Route web 'guide-missing' }
    return
}
$Query=$Query.Trim()
if ($Query -cnotmatch '\A[\p{L}\p{N}][\p{L}\p{N} .+#-]{0,79}\z' -or
    ($Owner -and $Owner -cnotmatch '\A[a-zA-Z0-9][a-zA-Z0-9-]{0,38}\z')) {
    Write-Route stop 'use-short-public-keywords'; return
}
$node=Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (!$node) { Write-Route web 'node-missing'; return }
$npx=Join-Path (Split-Path $node.Source) 'node_modules/npm/bin/npx-cli.js'
if (!(Test-Path -LiteralPath $npx -PathType Leaf)) { Write-Route web 'npx-missing'; return }
$p=[Diagnostics.Process]::new()
try {
    $s=$p.StartInfo
    $s.FileName=$node.Source
    $s.WorkingDirectory=$PSScriptRoot
    $s.UseShellExecute=$false
    $s.CreateNoWindow=$true
    $s.RedirectStandardOutput=$s.RedirectStandardError=$true
    $s.StandardOutputEncoding=[Text.Encoding]::UTF8
    foreach($k in 'NO_COLOR','DO_NOT_TRACK','DISABLE_TELEMETRY','CI') { $s.Environment[$k]='1' }
    $s.Environment['npm_config_audit']='false'
    $s.Environment['npm_config_fetch_retries']='1'
    $s.Environment['npm_config_fetch_retry_mintimeout']='500'
    $s.Environment['npm_config_fetch_timeout']='7000'
    $argsList=@($npx,'--yes','--ignore-scripts','--prefer-offline','--registry=https://registry.npmjs.org/','skills@1.12.2','find',$Query)
    if ($Owner) { $argsList+=@('--owner',$Owner) }
    foreach($a in $argsList) { $s.ArgumentList.Add($a) }
    [void]$p.Start()
    $stdout=$p.StandardOutput.ReadToEndAsync()
    $stderr=$p.StandardError.ReadToEndAsync()
    if (!$p.WaitForExit(20000)) {
        $p.Kill($true); [void]$p.WaitForExit(2000)
        Write-Route web 'timeout'; return
    }
    if ($p.ExitCode -ne 0) { Write-Route web 'cli-failed'; return }
    if (!$stdout.Wait(1500)) { Write-Route web 'output-timeout'; return }
    $raw=$stdout.Result -replace '\x1b\[[0-9;]*m',''
    $items=@()
    $partial=$false
    foreach ($line in $raw -split '\r?\n') {
        if ($line -match '^(Partial matches|No skills matched every term)') { $partial=$true; continue }
        if ($line -cmatch '^([a-zA-Z0-9-]{1,39})/([a-zA-Z0-9_.-]{1,100})@([a-zA-Z0-9_.-]{1,128})(?:\s+([0-9.]+[KM]?) installs?)?$') {
            if ($Owner -and $Matches[1] -ne $Owner) { continue }
            $items+=[ordered]@{id="$($Matches[1])/$($Matches[2])@$($Matches[3])";installs=$Matches[4];partial=$partial}
            if ($items.Count -eq 5) { break }
        }
    }
    if ($items.Count) { Write-Route candidates 'verify-source' $items }
    elseif ($raw -match '(?m)^No skills found for ') { Write-Route web 'no-match' }
    else { Write-Route web 'unknown-format' }
} catch { Write-Route web 'cli-unavailable' }
finally { $p.Dispose() }
