# One-shot Windows Pi worker. Task data goes to stdin, never to cmd.exe arguments.
[CmdletBinding(DefaultParameterSetName='Run')]
param(
    [Parameter(Mandatory, ParameterSetName='Probe')][switch]$Probe,
    [Parameter(Mandatory, ParameterSetName='Run')][ValidateNotNullOrEmpty()][string]$TaskText,
    [Parameter(Mandatory, ParameterSetName='Run')]
    [ValidateSet('low','medium','high','xhigh','max')][string]$Thinking,
    [Parameter(ParameterSetName='Run')]
    [ValidateSet('read','grep','find','ls')][string[]]$Tools
)
$ErrorActionPreference = 'Stop'
$pi = (Get-Command pi.cmd -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$provider = 'cc-switch-deep-seek'
$model = 'deepseek-flash'
$flags = @('--no-session','--no-approve','--no-context-files','--no-skills',
           '--no-mcp','--no-extensions','--no-prompt-templates','--no-themes')
if ($Probe) {
    $list = & $pi @flags --no-tools --offline --list-models $model
    if ($LASTEXITCODE -ne 0 -or !($list -match "^\s*$provider\s+$model(\s|$)")) {
        throw "Pi cannot list $provider/$model. No task submitted."
    }
    "Local model found: $provider/$model. API not tested."
    return
}
if ([string]::IsNullOrWhiteSpace($TaskText)) { throw 'Empty task.' }
if ($Tools) { $flags += @('--tools', ($Tools -join ',').ToLowerInvariant()) }
else { $flags += '--no-tools' }
$flags += @('--mode','json','--provider',$provider,'--model',$model,
            '--thinking',$Thinking.ToLowerInvariant())
$oldEncoding = [Console]::OutputEncoding
try {
    $OutputEncoding = [Text.UTF8Encoding]::new($false)
    [Console]::OutputEncoding = $OutputEncoding
    $brief = "You are a Swarm worker. Do only this task. No subdelegation, new tasks or external actions. Return the result, evidence and gaps. Escalate blockers to the coordinator.`n$TaskText"
    # Only keep the final public answer and receipt fields, never raw event logs.
    $settled = $false
    $tokens = 0L
    $reported = $false
    $reply = $null
    $brief | & $pi @flags | ForEach-Object {
        if ($_ -match '"type"\s*:\s*"(message_end|agent_start|agent_settled)"') {
            try { $event = ConvertFrom-Json -InputObject $_ -AsHashtable -ErrorAction Stop }
            catch { throw 'Unreadable Pi event. No raw events retained.' }
            if ($event.type -eq 'agent_start') { $settled = $false; $reply = $null }
            if ($event.type -eq 'agent_settled') { $settled = !$event.aborted }
            if ($event.type -eq 'message_end' -and $event.message.role -eq 'assistant') {
                $msg = $event.message
                $reply = ($msg.content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join "`n"
                if ($msg.usage.totalTokens -gt 0) { $tokens += [long]$msg.usage.totalTokens; $reported = $true }
            }
        }
    }
    $usage = if ($reported) { "$tokens reported" } else { 'unknown' }
    Write-Information "Pi receipt: $($msg.provider)/$($msg.model), thinking requested=$Thinking (actual unverified), tokens=$usage, stop=$($msg.stopReason)" -InformationAction Continue
    if ($LASTEXITCODE -ne 0 -or !$settled -or $msg.stopReason -ne 'stop') { throw 'Pi failed, aborted, or returned incomplete output.' }
    if ($msg.provider -ne $provider -or $msg.model -ne $model) { throw 'Pi returned a different or unverified model.' }
    if ([string]::IsNullOrWhiteSpace($reply)) { throw 'Pi returned no result.' }
    $reply
} finally {
    [Console]::OutputEncoding = $oldEncoding
}
