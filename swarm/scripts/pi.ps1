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
$flags += @('--print','--mode','text','--provider',$provider,'--model',$model,
            '--thinking',$Thinking.ToLowerInvariant())
$oldEncoding = [Console]::OutputEncoding
try {
    $OutputEncoding = [Text.UTF8Encoding]::new($false)
    [Console]::OutputEncoding = $OutputEncoding
    $brief = "You are a Swarm worker. Do only this task. No subdelegation, new tasks or external actions. Return the result, evidence and gaps. Escalate blockers to the coordinator.`n$TaskText"
    $reply = $brief | & $pi @flags
    if ($LASTEXITCODE -ne 0) { throw "Pi failed or returned incomplete output (exit $LASTEXITCODE)." }
    if ([string]::IsNullOrWhiteSpace(($reply -join ''))) { throw 'Pi returned no result.' }
    $reply
} finally {
    [Console]::OutputEncoding = $oldEncoding
}
