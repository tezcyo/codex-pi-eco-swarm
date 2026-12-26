# Reuse the coordinator's Markdown table. No network, storage or model calls.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Table,
    [ValidateSet('Plan','Final')][string]$Phase = 'Plan',
    [string]$ZeroReview
)
$ErrorActionPreference = 'Stop'
$final = $Phase -eq 'Final'
$issues = [Collections.Generic.List[string]]::new()
$planned = 0
$actual = 0
$count = 0
foreach ($line in ($Table -split '\r?\n')) {
    if (!$line.Trim() -or $line -match '^\s*\|?\s*任务\s*\|' -or $line -match '^[-:| ]+$') { continue }
    $fields = $line.Trim().Trim('|').Split('|').Trim()
    $task,$tools,$pair,$gain,$model,$level,$why,$used,$effort,$result = $fields
    $count++
    if ($fields.Count -notin 7,10 -or ($final -and $fields.Count -ne 10)) {
        $issues.Add("第 $count 行需要计划七列或交付十列")
        continue
    }
    if (!$task -or !$tools -or !$model -or $why -in '','-','无法判断','缺少实绩','质量风险','Codex 更强') {
        $issues.Add("$task 缺任务、工具、模型或具体依据")
    }
    if ($model -eq '本地') {
        if ($pair -ne '-' -or $gain -ne '-' -or $level -ne '-') { $issues.Add("$task 纯计算行的评分、收益与档位应为 -") }
    } else {
        if ($model -eq 'DeepSeek') { $planned++ }
        if ($model -in '-','Codex','主控','未核实') { $issues.Add("$task 计划须指定实际可选的模型名或说明宿主限制并填继承") }
        if ($pair -notmatch '^(\d{1,2}|100)\s*/\s*(85|88)$') {
            $issues.Add("$task 缺 DeepSeek 预测分或门槛，应如 85/85")
        } else {
            $ok = [int]$Matches[1] -ge [int]$Matches[2]
            if ($gain -notin '正','平','负','受限','未达标' -or ($ok -and $gain -eq '未达标')) { $issues.Add("$task 净收益与评分不符") }
            if ($model -eq 'DeepSeek' -and (!$ok -or $gain -ne '正')) { $issues.Add("$task 未过分数和收益双条件") }
            if ($ok -and $gain -eq '正' -and $model -ne 'DeepSeek') { $issues.Add("$task 过线且有收益应选 DeepSeek，有实际阻碍则标受限并说明") }
        }
        if ($level -in '','-','默认','未核实') { $issues.Add("$task 未单独选择档位") }
        if (($level -eq '继承' -or $model -eq '继承') -and $why -notmatch '宿主|不支持|不可调') { $issues.Add("$task 继承须写明宿主限制") }
        if ($level -match 'xhigh|max|ultra|更高' -and ($why -notmatch '难点' -or $why -notmatch '低档')) {
            $issues.Add("$task 高档须写明难点与低档不足的证据")
        }
    }
    if (!$final) { continue }
    if ($used -eq 'DeepSeek') { $actual++ }
    if ($used -in '','-' -or !$effort -or ($effort -eq '-' -and $used -notin '本地','未调用') -or $result -in '','-','待定') {
        $issues.Add("$task 缺实际执行、档位或验收结果")
    }
    if ($used -ne $model -or $effort -ne $level -or $used -eq '未核实' -or $effort -eq '未核实') {
        Write-Warning "$task 计划 $model/$level，实际 $used/$effort。请报告差异与处理结果。"
    }
    if ($used -eq 'DeepSeek' -and $result -match '质量失败|不合格|验收失败' -and $result -notmatch 'Codex|接管|转交') {
        $issues.Add("$task 质量失败需记录 Codex 接管或无法接管原因")
    }
}
if (!$count) { $issues.Add('没有分工行') }
if ((!$planned -or ($final -and !$actual)) -and (([string]$ZeroReview).Trim().Length -lt 4 -or $ZeroReview -in '无法判断','缺少实绩','质量风险')) {
    $issues.Add('缺少零委托复审。复核拆分、可测部分和成本后用 -ZeroReview 说明具体原因。')
}
if ($issues.Count) { throw ($issues -join [Environment]::NewLine) }
"分工表 $Phase 共 $count 组，DeepSeek 计划 $planned 组。"
if ($final) { "记录为 DeepSeek 实际执行 $actual 组。按回执核实，组数不等于调用次数。" }
