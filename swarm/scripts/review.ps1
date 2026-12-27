#Requires -Version 7.0
[CmdletBinding(DefaultParameterSetName='Json')]
param(
 [Parameter(Mandatory,ParameterSetName='Json')][string]$PlanFile,
 [Parameter(Mandatory,ParameterSetName='Text')][string]$Table,
 [Parameter(Mandatory,ParameterSetName='Markdown')][string]$TableFile,
 [ValidateSet('Plan','Runtime','Final')][string]$Phase='Plan',
 [string]$ReceiptDir,[string]$ZeroReview,[string]$MainReview
)
$ErrorActionPreference='Stop'
$issues=[Collections.Generic.List[object]]::new()
$missing=[Collections.Generic.HashSet[string]]::new()
function Add-Issue($level,$id,$reason) {
    $issues.Add([ordered]@{level=$level;task=$id;reason=$reason})
}
function Test-DS($model) { [string]$model -match '(?i)(^|[/._ -])deep[-_ ]?seek(?:$|[ /_.+-]|v\d)|^cc-switch-deep-seek/' }
function Test-Detail($value) {
    $s=([string]$value).Trim()
    $s.Length -ge 5 -and $s -notmatch '^(无法判断|缺少实绩|存在质量风险|Codex 更强|难点多[，, ]*低档不够|未核实|未知|N/A)[。.]?$'
}
function Test-Fact($s) {
    # A specific observation, failure or measured trade-off. Require more than a preference.
    (Test-Detail $s) -and $s -match '(?i)(\d|权限|禁用|隐私|授权|离线|沙箱|超时|依赖|阻塞|限流|失败|不可|接口|日志|缺少|无法|回滚|测试|校验|复现|误差|竞态|漏|冲突|验证|资源|成本|费用|预算|额度|工具|带宽|排队|输入|传输|上下文|不支持|回执|锁|本地|用户指定|error|fail|test|log|quota|deadline|budget|timeout|local|denied|private|limit|dependency)'
}
function Test-Proof($value) {
    if ($value -isnot [string] -or !(Test-Detail $value)) { return $false }
    $v=$value.Normalize([Text.NormalizationForm]::FormKC) -replace '\s+',''
    # Negative evidence contradicts "pass". Zero failure counts are valid.
    $v=$v -replace '(?i)(?<!\d)(0|零|无)(项|个|处)?(失败|错误|不合格|未通过|异常|failures?|errors?)',''
    $v=$v -replace '(失败|错误|异常)(数|次数)?(为|:|=)0(?!\d)',''
    return $v -notmatch '(?i)未(通过|达标|完成|执行|启动|验收|验证|核实|运行)|没(有)?(通过|完成|启动|运行|执行|达标)|不(合格|符合|通过|达标)|尚未|失败|阻塞|已取消|待验收|未能|无法(完成|验收|验证)|未满足|拒绝交付|notpass|notrun|didnot|reject(ed)?$|failed|failure|pending|cancelled|canceled|unverified|incomplete'
}
function Test-Elapsed($n) {
    return (($n -is [int] -or $n -is [long] -or $n -is [double]) -and $n -ge 0 -and [double]::IsFinite([double]$n))
}
function Assert-Flags($obj,$fields,$id) {
    foreach ($k in $fields.Split(' ')) {
        if ($obj.Contains($k) -and $obj[$k] -isnot [bool]) {
            Add-Issue Block $id "$k 必须是 JSON 布尔值"
            $obj[$k]=$false
        }
    }
}
function Read-Json($path) {
    ConvertFrom-Json -InputObject ([IO.File]::ReadAllText([IO.Path]::GetFullPath($path))) -AsHashtable
}
function Test-Level($t,$level,$source,$evidence,$approval) {
    if ($level -in 'ultra','persistent','>max','max+' -and ($approval -isnot [bool] -or !$approval)) {
        Add-Issue Block $t.id "$source 超过 Max 须明确授权"
    }
    if ($level -in 'xhigh','max','ultra','persistent','>max','max+' -and !(Test-Fact $evidence)) {
        Add-Issue Review $t.id "$source 高档需具体障碍和低档证据"
    }
    if ($level -eq 'max' -and !(Test-Fact $t.maxEvidence)) { Add-Issue Review $t.id 'Max 缺少实际失败、可比实绩或特殊依据' }
    if ($level -notin 'off','minimal','low','medium','high','xhigh','max','ultra','persistent','>max','max+','继承','inherit','unknown','未核实') {
        Add-Issue Review $t.id "$source 档位不明，核对宿主映射和授权"
    }
}
function Read-Legacy($text) {
    $i=0
    foreach ($line in ($text -split '\r?\n')) {
        $s=$line.Trim() -replace '^\|','' -replace '(?<!\\)\|$',''
        if (!$s -or $s -match '^[-:| ]+$' -or $s -match '^\s*(任务|task|work)\s*\|') { continue }
        $fields=@([regex]::Split($s,'(?<!\\)\|') | ForEach-Object { $_.Trim().Replace('\|','|') })
        $i++
        if ($fields.Count -notin 7,8,10,11) { Add-Issue Review $i '旧表列数错误'; continue }
        if ($fields.Count -in 8,11) {
            $name,$owner,$tools,$pair,$gain,$model,$effort,$why,$used,$actual,$result=$fields
        } else {
            $name,$tools,$pair,$gain,$model,$effort,$why,$used,$actual,$result=$fields
            $owner=if ($model -eq '本地') {'local'} elseif (Test-DS $model) {'ds'} else {'unknown'}
        }
        $risk=$null;$ds=$null
        if ($pair -match '^(\d{1,3}(?:\.\d+)?)%?\s*/\s*(75|80|85|88)%?$') {
            $ds=[double]$Matches[1];$risk=@{'75'='A';'80'='B';'85'='C';'88'='D'}[$Matches[2]]
        }
        $owner=switch -Regex ($owner) {'^主控$' {'main';break} '^本地$' {'local';break} '^子' {'child';break} '^DeepSeek' {'ds';break} default {$owner}}
        @{id="t$i";name=$name;owner=$owner;tools=$tools;risk=$risk;ds=$ds;gain=$gain;model=$model;effort=$effort;why=$why;result=$result;used=$used;actual=$actual}
    }
}
if ($PlanFile) { $plan=Read-Json $PlanFile }
else {
    if ($TableFile) { $Table=[IO.File]::ReadAllText([IO.Path]::GetFullPath($TableFile)) }
    $plan=@{level='L3';tasks=@(Read-Legacy $Table)}
    Add-Issue Info '-' '旧表只作迁移参考，请用 JSON 补充实际执行者、复核和回执'
}
if (!$ZeroReview) { $ZeroReview=$plan.zeroReview }
if (!$MainReview) { $MainReview=$plan.mainReview }
if ($plan.level -notin 'L0','L1','L2','L3') { Add-Issue Block '-' '缺任务规模' }
if (!$plan.tasks -or $plan.tasks -isnot [array]) { Add-Issue Block '-' '需要非空 tasks 数组' }
if ($plan.level -ne 'L3' -and ($plan.complex -or $plan.large) -and !(Test-Detail $plan.scaleReason)) { Add-Issue Review '-' '复核规模及降级理由' }
$gates=@{A=75;B=80;C=85;D=88}
$tol=@{A=10;B=8;C=5;D=3}
$planned=0;$main=0;$actualMain=0;$confirmed=0;$attempts=0
$byId=@{};$claimed=@{};$verified=@{};$seen=@{}
$valid=@{};$passed=@{};$units=@{};$identity=@{};$byCall=@{}
Assert-Flags $plan 'large complex' '-'
$final=$Phase -eq 'Final'
$winner=@{}
$childCount=@($plan.tasks | Where-Object { $_.owner -eq 'child' }).Count
if ($childCount -gt 1 -and $plan.dispatch -isnot [Collections.IDictionary]) {
    Add-Issue Review '-' '多项 Codex 分工需比较派发间隔和上下文复用'
}
if (!$PlanFile -and $Phase -ne 'Plan') { Add-Issue Review '-' '旧表仅供迁移，执行验收需 JSON' }
if ($plan.Contains('dispatch') -and $plan.dispatch -isnot [Collections.IDictionary]) { Add-Issue Review '-' 'dispatch 应为对象' }
if ($plan.dispatch -is [Collections.IDictionary]) {
    $d=$plan.dispatch
    Assert-Flags $d 'parallel sharedContext compact' '-'
    foreach ($k in 'gapMs','shortestMs','overlapMs') {
        if ($d.Contains($k) -and (!(Test-Elapsed $d[$k]) -or ($k -eq 'shortestMs' -and $d[$k] -eq 0))) {
            Add-Issue Review '-' "$k 应为有效毫秒值，未知时省略"
            $d.Remove($k)
        }
    }
    if ($childCount -gt 1) {
        foreach ($k in 'parallel','sharedContext','compact') {
            if (!$d.Contains($k)) { Add-Issue Review '-' "多个 Codex 项需明确 $k" }
        }
        if ($d.parallel -and (!$d.Contains('gapMs') -or !$d.Contains('shortestMs')) -and !(Test-Fact $d.reason)) {
            Add-Issue Review '-' '无法估计派发间隔时提供收益或独立验收依据'
        }
    }
    if ($d.parallel -and $d.Contains('gapMs') -and $d.Contains('shortestMs') -and
        $d.gapMs -ge $d.shortestMs -and !(Test-Fact $d.reason)) {
        Add-Issue Review '-' '派发间隔可覆盖短任务，优先合并或解释并行收益'
    }
    if ($d.sharedContext -and !$d.compact -and !(Test-Fact $d.reason)) {
        Add-Issue Review '-' '先合并同源小任务，或只传必要片段'
    }
    if ($Phase -ne 'Plan' -and $d.parallel -and $d.Contains('overlapMs') -and $d.overlapMs -le 0) {
        Add-Issue Warning '-' '没有实测重叠，后续批次重算收益'
    }
}
foreach ($t in $plan.tasks) {
    $id=$t.id
    if (!$id -or $id -notmatch '^[\w.-]{1,64}$' -or $byId.ContainsKey($id)) { Add-Issue Block '-' '任务 ID 缺失或重复';continue }
    $byId[$id]=$t
    Assert-Flags $t 'trivial unauthorized costAlarm unsafe dsAlias aboveMaxApproved verifiable reversible cheapFix offPath pilot potential stale savesQuota needsTakeover accepted' $id
    $count=1
    if ($t.Contains('parts')) {
        if ([string]$t.parts -notmatch '^[1-9]\d{0,5}$') { Add-Issue Block $id 'parts 必须为正整数' }
        else { $count=[int]$t.parts }
    }
    if ($t.name -match '([1-9]\d{0,5}|[二两三四五六七八九十])\s*个?\s*(?:独立)?(?:场景|模块|交付项|子任务|成果|scenes|modules)') {
        $hint=if ($Matches[1] -as [int]) { [int]$Matches[1] } else {2}
        $count=[math]::Max($count,$hint)
    }
    if ($t.units) {
        if ($t.units -isnot [array] -or $t.units.Count -lt $count) { Add-Issue Review $id '独立验收项清单与数量不符' }
        $count=[math]::Max($count,$t.units.Count)
        foreach ($unit in $t.units) {
            if ($unit -isnot [string] -or $unit -notmatch '^[\w.-]{1,64}$' -or $units.ContainsKey($unit)) { Add-Issue Review $id '验收项编号无效或重复' }
            else { $units[$unit]=$id }
        }
    } elseif ($count -gt 1 -or ($t.owner -eq 'main' -and !$t.trivial)) {
        Add-Issue Review $id '主控实作与多项批次须列明独立验收项 units'
    }
    if ($t.trivial -and $count -gt 1) { Add-Issue Review $id '不可把多项交付标成零碎工作' }
    $t['unitCount']=$count
    $t['close']=$false
    if (!$t.name -or !$t.tools -or !(Test-Detail $t.why)) { Add-Issue Review $id '缺任务、工具或具体决策依据' }
    if ($t.owner -notin 'local','main','child','ds') { Add-Issue Review $id '执行者须区分主控、子体、DeepSeek、本地' }
    if ($t.unauthorized -or $t.costAlarm -or $t.unsafe) { Add-Issue Block $id '越权、费用或风险异常' }
    if ($t.owner -eq 'local' -and $t.model -and $t.model -notin 'local','本地','-') { Add-Issue Review $id '本地计算不能标为模型调用' }
    if ($t.parts -gt 1 -and !(Test-Detail $t.batchReason)) { Add-Issue Review $id '说明同类批次可合并的依据，分离独立验收项' }
    if ($t.owner -eq 'main' -and !$t.trivial) {
        $main+=$count
        if ($t.mainKind -notin 'integration','probe','takeover','host') { Add-Issue Review $id '核对主控亲做边界' }
    }
    if ($t.owner -eq 'ds') { $planned++ }
    if ($t.effort -eq 'max' -and $t.owner -eq 'main' -and $t.hostLimit) { Add-Issue Info $id '主会话档位受宿主控制，按真实成本比较委托' }
    if ($t.owner -ne 'local') {
        if (!$t.model -or $t.model -in 'Codex','-','未核实','主控') { Add-Issue Review $id '缺可用计划模型' }
        if (((Test-DS $t.model) -or $t.dsAlias) -ne ($t.owner -eq 'ds')) { Add-Issue Review $id '模型与执行者不一致' }
        Test-Level $t $t.effort '计划' $t.obstacle $t.aboveMaxApproved
        if ($t.effort -in 'unknown','未核实' -or (($t.effort -in 'inherit','继承' -or $t.model -in 'inherit','继承') -and !(Test-Detail $t.hostLimit))) { Add-Issue Review $id '明确档位或说明宿主限制' }
        if (!$t.risk -or !$gates.ContainsKey($t.risk) -or $null -eq $t.ds -or [string]$t.ds -notmatch '^\d{1,3}(\.\d+)?$' -or [double]$t.ds -gt 100) { Add-Issue Review $id '缺 A-D 风险或有效的 DeepSeek 首过率'; continue }
        $gate=$gates[$t.risk];$ds=[double]$t.ds
        if ($t.threshold -and $t.threshold -ne $gate) { Add-Issue Review $id '门槛与风险分级不符' }
        $flags=@()
        if ($gate -ge 85) { $flags+='高门槛的验收障碍' }
        if ($ds -lt $gate -and $ds -ge ($gate-5)) { $flags+='临界分' }
        if ($t.n -ge 5 -and $null -ne $t.history -and $null -ne $t.base -and [Math]::Abs([double]$t.base-[double]$t.history) -gt 15) { $flags+='实绩偏差' }
        if ($flags -and !(Test-Fact $t.review)) { Add-Issue Review $id ("合并复核 "+($flags -join '、')) }
        if ($t.gain -notin '正','平','负','未知','受限','未达标') { Add-Issue Review $id '缺收益结论' }
        if ($t.gain -in '平','负','未知','受限' -and !(Test-Detail $t.compare)) { Add-Issue Review $id '解释直接做、委托与关键路径成本或具体限制' }
        if ($t.gain -eq '未达标' -and $ds -ge $gate) { Add-Issue Review $id '预测已达标' }
        if ($t.gain -eq '平' -and $t.owner -in 'main','child' -and ($null -eq $t.codex -or !$t.Contains('savesQuota'))) { Add-Issue Review $id '持平选 Codex 需候选首过率及是否节省额度' }
        if ($null -ne $t.codex) {
            if ([string]$t.codex -notmatch '^\d{1,3}(\.\d+)?$' -or [double]$t.codex -gt 100) { Add-Issue Review $id 'Codex 预测值须为百分数'; continue }
            $t['close']=([math]::Abs($ds-[double]$t.codex) -le $tol[$t.risk])
            if ($t.owner -in 'child','main' -and [double]$t.codex -lt $gate) { Add-Issue Review $id '所选 Codex 也需满足相同标准' }
        }
        if ($t.owner -eq 'ds') {
            $safe=$gate -le 80 -and $t.verifiable -and $t.reversible -and $t.cheapFix -and $t.offPath
            if ($ds -lt ($gate-5)) { Add-Issue Block $id '首次通过率低于例外下限，先重拆或换执行者' }
            $pilot=$safe -and $t.pilot -and $t.Contains('n') -and [string]$t.n -match '^\d+$' -and ($t.n -lt 10 -or $t.stale) -and $t.potential
            if ($t.gain -in '负','受限','未达标') { Add-Issue Block $id '当前不能委托 DeepSeek' }
            if ($t.pilot -and !$pilot) { Add-Issue Review $id '探索条件不足' }
            if ($ds -lt $gate -and !($safe -and ($t.gain -eq '正' -or $pilot))) { Add-Issue Block $id '低于门槛且不满足例外' }
            if ($t.gain -eq '未知' -and !$pilot) { Add-Issue Review $id '收益未知须重新拆分或满足探索条件' }
            if ($t.gain -eq '平' -and !$t.savesQuota -and !$pilot -and !$t.close) { Add-Issue Review $id '说明持平时的选择收益' }
        } elseif ($ds -ge $gate -and ($t.gain -eq '正' -or ($t.gain -eq '平' -and ($t.savesQuota -or $t.close)))) {
            if ($t.exceptionKind -notin 'access','privacy','deadline','cost','dependency','user','capability' -or !(Test-Fact $t.exception)) { Add-Issue Review $id '优先 DeepSeek，说明例外阻碍' }
        }
    }

    if ($Phase -ne 'Plan') {
        $owners=@()
        $fixes=0
        if ($t.calls -and $t.calls -isnot [array]) { Add-Issue Review $id 'calls 必须为按发起顺序登记的数组';continue }
        if ($t.calls) {
            $winner[$id]=$t.calls[-1].id
            if ($t.Contains('finalCallId') -and $t.finalCallId -ne $winner[$id]) {
                $winner[$id]=$t.finalCallId
                if (!(Test-Fact $t.selectionReason)) { Add-Issue Review $id '保留早期成果须解释撤回或重派依据' }
            }
        }
        foreach ($c in $t.calls) {
            Assert-Flags $c 'selfFix aboveMaxApproved successful' $id
            foreach ($level in @($c.requestedEffort,$c.actualEffort)) {
                if ($level -in 'ultra','persistent','>max','max+' -and !$c.aboveMaxApproved) { Add-Issue Block $id '超档调用未授权' }
            }
            $owners+=$c.owner
            if ($c.selfFix) { $fixes++ }
            if ($c.id -isnot [string] -or $c.id -notmatch '^[\w.-]{1,128}$') { Add-Issue Review $id '调用编号无效';continue }
            $selected=$c.id -eq $winner[$id]
            if ($final -and $selected) {
                if ($c.blockedReason -or ($c.Contains('status') -and ($c.status -isnot [string] -or $c.status -ne 'completed')) -or
                    ($c.Contains('successful') -and !$c.successful) -or ($c.fault)) {
                    Add-Issue Review $id '交付调用被阻塞、取消或执行未成功'
                }
                if ($t.needsTakeover -and $c.owner -notin 'main','child') { Add-Issue Review $id '接管结果缺少成功的 Codex 交付调用' }
                if ($c.evidence -and !(Test-Proof $c.evidence)) { Add-Issue Review $id '调用证据与完成结论冲突' }
            }
            if ($c.owner -notin 'local','ds','child','main') { Add-Issue Review $id '补充实际执行者'; continue }
            $pair="$id/$($c.id)"
            if ($c.id) {
                if ($byCall.ContainsKey($pair)) { Add-Issue Review $id '同一验收任务重复关联调用'; continue }
                $byCall[$pair]=$c
                $sig="$($c.owner)|$($c.requestedModel)|$($c.actualModel)|$($c.requestedEffort)|$($c.actualEffort)"
                if ($identity.ContainsKey($c.id) -and $identity[$c.id] -ne $sig) { Add-Issue Review $id '共享调用的配置或归属不一致' }
                $identity[$c.id]=$sig
            }
            $isDS=(Test-DS $c.actualModel) -or (Test-DS $c.requestedModel) -or ($t.dsAlias -and ($c.actualModel -eq $t.model -or $c.requestedModel -eq $t.model))
            if ($isDS -ne ($c.owner -eq 'ds')) { Add-Issue Review $id '实际执行者与模型身份矛盾' }
            if ($c.owner -eq 'local') {
                if ($selected -and !$isDS -and $c.status -eq 'completed' -and !$c.blockedReason -and (Test-Proof $c.evidence) -and $c.successful -eq $true) { $valid[$id]=$true }
                continue
            }
            if (!$c.id) { Add-Issue Review $id '缺调用编号'; continue }
            if ($c.owner -eq 'ds' -or $isDS) { $claimed[$pair]=$true }
            elseif ($selected -and (Test-Proof $c.evidence) -and $c.successful -eq $true) { $valid[$id]=$true }
            if ($c.owner -ne 'ds' -and !(Test-Detail $c.evidence)) { Add-Issue Review $id '缺宿主回执摘要或受限原因' }
            foreach ($field in 'requestedEffort','actualEffort') {
                if (!$c[$field] -or $c[$field] -in 'unknown','未核实') { $null=$missing.Add($id); continue }
                Test-Level $t $c[$field] $field $c.obstacle $c.aboveMaxApproved
            }
            if (!$c.actualModel -or $c.actualModel -in 'unknown','未核实') { $null=$missing.Add($id) }
            if (!$c.requestedModel -or !$c.requestedEffort) { Add-Issue Review $id '补齐请求配置' }
            if ($c.requestedModel -ne $t.model -or $c.requestedEffort -ne $t.effort -or
                ($c.actualModel -and $c.actualModel -notin 'unknown','未核实',$c.requestedModel) -or
                ($c.actualEffort -and $c.actualEffort -notin 'unknown','未核实',$c.requestedEffort) -or $c.owner -ne $t.owner) {
                Add-Issue Warning $id '计划、请求或实际有变化，报告并调整后续分工'
            }
        }
        if ($fixes -gt 1) { Add-Issue Block $id '同一任务只允许一次质量自修' }
        if ($owners -contains 'main' -and !$t.trivial) { $actualMain+=$count }
        if ($t.needsTakeover -and !($owners -contains 'child' -or $owners -contains 'main') -and !$t.blockedReason) { Add-Issue Review $id '缺接管记录' }
        if ($final) {
            if ($t.status -isnot [string] -or $t.status -ne 'completed' -or $t.blockedReason -or $t.accepted -ne $true -or
                $t.result -isnot [string] -or $t.result -notin 'pass','通过' -or !(Test-Proof $t.evidence)) {
                Add-Issue Review $id '交付需 completed、accepted=true、result=pass、验收证据且无阻塞'
            } else { $passed[$id]=$true }
            if ($count -gt 1) {
                if ($t.unitResults -isnot [Collections.IDictionary]) { Add-Issue Review $id '多项验收需 unitResults 对象';continue }
                foreach ($u in $t.units) {
                    if (!$t.unitResults -or $t.unitResults[$u] -isnot [bool] -or !$t.unitResults[$u]) { Add-Issue Review $id "缺少 $u 单项通过证据" }
                }
            }
            if ($t.owner -ne 'local' -and !$owners -and !$t.blockedReason) { Add-Issue Review $id '补实际调用或未启动原因' }
        }
    }
}
if ($Phase -ne 'Plan') {
    if ($ReceiptDir) {
        foreach ($file in (Get-ChildItem -LiteralPath $ReceiptDir -File -Filter '*.receipt.json')) {
            $rec=Read-Json $file.FullName
            Assert-Flags $rec 'submitted responded' 'receipt'
            foreach ($tier in @($rec.requestedEffort,$rec.actualEffort)) {
                if ($tier -in 'ultra','persistent','>max','max+') {
                    if (!$rec.tasks) { Add-Issue Block '-' '回执超档且无关联任务' }
                    foreach ($taskId in $rec.tasks) {
                        if ($byCall["$taskId/$($rec.id)"].aboveMaxApproved -ne $true) { Add-Issue Block $taskId '真实回执显示未授权超档' }
                    }
                }
            }
            if (!$rec.id -or $seen.ContainsKey($rec.id)) { Add-Issue Review '-' '回执编号空或重复';continue }
            $seen[$rec.id]=$true
            if ($rec.submitted) { $attempts++ }
            $consistent=$true
            if ($rec.status -isnot [string] -or !$rec.tasks -or $rec.tasks -isnot [array] -or ($rec.responded -and (!$rec.submitted -or !$rec.actualModel)) -or
                ($rec.status -eq 'completed' -and (!$rec.responded -or $rec.fault)) -or $rec.status -notin 'completed','cancelled','failed','interrupted') {
                $consistent=$false; Add-Issue Review $rec.id '回执状态、提交、响应或归属相互矛盾'
            }
            $receiptIds=@{}
            $linked=$false
            $aliasMatch=$false
            foreach ($id in $rec.tasks) {
                $pair="$id/$($rec.id)"
                if (!$claimed[$pair]) { Add-Issue Review $id '回执与任务记录未关联';continue }
                if ($receiptIds[$id]) { Add-Issue Review $id '一份回执重复关联相同任务';continue }
                $receiptIds[$id]=$true
                $verified[$pair]=$true
                $linked=$true
                $t=$byId[$id]
                if ($t.dsAlias -and $rec.actualModel -eq $t.model) { $aliasMatch=$true }
                $call=$byCall[$pair]
                $okModel=(Test-DS $rec.actualModel) -or ($t.dsAlias -and $rec.actualModel -eq $t.model)
                if ($rec.actualEffort -and $rec.actualEffort -ne $call.actualEffort -and $rec.actualEffort -in 'xhigh','max') {
                    Test-Level $t $rec.actualEffort '回执' $call.obstacle $call.aboveMaxApproved
                }
                if ($call.requestedModel -ne $rec.requestedModel -or $call.requestedEffort -ne $rec.requestedEffort -or
                    ($rec.actualModel -and $call.actualModel -ne $rec.actualModel) -or
                    (!$rec.actualModel -and $call.actualModel -and $call.actualModel -notin 'unknown','未核实') -or
                    ($rec.actualEffort -and $call.actualEffort -ne $rec.actualEffort) -or
                    (!$rec.actualEffort -and $call.actualEffort -and $call.actualEffort -notin 'unknown','未核实')) { Add-Issue Review $id '记录与 Pi 回执不符' }
                elseif ($winner[$id] -eq $rec.id -and $consistent -and $okModel -and $rec.status -eq 'completed' -and $call.owner -eq 'ds' -and $call.successful -ne $false) { $valid[$id]=$true }
                if ($rec.status -ne 'completed' -and !$call.disposition) { Add-Issue Review $id '缺异常调用处置' }
            }
            if ($consistent -and $linked -and $rec.submitted -and $rec.responded -and $rec.actualModel -and ((Test-DS $rec.actualModel) -or $aliasMatch)) { $confirmed++ }
        }
    }
    foreach ($pair in $claimed.Keys) {
        if (!$verified[$pair] -and $final) { Add-Issue Review $pair '没有匹配的 Pi 回执，不能计为已核实' }
    }
    if ($missing.Count) { Add-Issue Info '-' "模型或档位未核实，共 $($missing.Count) 项" }
}
if ($final) {
    foreach ($id in $passed.Keys) {
        if (!$winner[$id] -or !$byCall["$id/$($winner[$id])"]) { Add-Issue Review $id '缺少交付调用编号或关联记录' }

        if (!$valid[$id]) { Add-Issue Review $id '无成功回执或已核实的替代交付证据' }
    }
}
if ($Phase -eq 'Runtime' -and $main -ge 2 -and !(Test-Fact $MainReview) -and $actualMain -lt 2) { Add-Issue Review '-' '新增主控亲做任务需先复审' }
if ($plan.level -eq 'L3' -and (($Phase -eq 'Plan' -and !$planned) -or ($final -and !$confirmed))) {
    if (!(Test-Fact $ZeroReview) -or !(Test-Fact $plan.splitReview)) { Add-Issue Review '-' '复核拆分、可验证项和替代成本，说明零委托原因' }
}
if ((($Phase -eq 'Plan' -and $main -ge 2) -or ($Phase -ne 'Plan' -and $actualMain -ge 2)) -and !(Test-Fact $MainReview)) {
    Add-Issue Review '-' '复审主控亲做工作与委托替代方案'
}
$clear=($issues.level -notcontains 'Block' -and $issues.level -notcontains 'Review')
$accepted=$final -and $clear -and $passed.Count -eq $byId.Count -and $byId.Count -gt 0
[ordered]@{checksPassed=$clear;deliveryAccepted=$accepted;phase=$Phase;tasks=$byId.Count;mainPlanned=$main;mainActual=$actualMain;dsPlanned=$planned
    dsSubmitted=$attempts;dsResponses=$confirmed;issues=$issues} | ConvertTo-Json -Depth 6 -Compress
if ($issues.level -contains 'Block') { exit 3 }
if ($issues.level -contains 'Review') { exit 2 }
