#Requires -Version 7.0
param([string]$Root=(Join-Path (Split-Path $PSScriptRoot -Parent) 'swarm'),[switch]$Smoke,[switch]$Quick)
$ErrorActionPreference='Stop'
$pw=(Get-Process -Id $PID).Path
$pi="$Root/scripts/pi.ps1";$review="$Root/scripts/review.ps1";$exp="$Root/scripts/experience.ps1"
foreach($f in $review,$pi,$exp,"$Root/scripts/find.ps1"){
 $err=$null;[void][System.Management.Automation.Language.Parser]::ParseFile($f,[ref]$null,[ref]$err)
 if($err){throw "$f $($err.Message)"}
}
$base=Join-Path ([IO.Path]::GetTempPath()) ('eco-regression-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($base)
$oldPath=$env:PATH;$oldTemp=$env:TEMP;$oldTmp=$env:TMP;$oldCase=$env:ECO_CASE
$fail=[Collections.Generic.List[string]]::new()
$total=0
function Check($name,$good,$details=''){
 $script:total++
 if(!$good){$fail.Add($name); Write-Host "FAIL $name $details"}
}
$m='cc-switch-deep-seek/deepseek-flash'
function Task($id='t1') { @{id=$id;owner='ds';tools='本地已提取输入';name='日志分类';model=$m;effort='low';risk='B';ds=84;gain='正';why='分类标准固定可逐行比对'} }
function Child($id='t1') { $x=Task $id; $x.owner='child';$x.model='codex-example';$x.gain='负';$x.compare='本次转交需要完整重读两份长文';$x }
function Master($id='t1') { $x=Child $id;$x.owner='main';$x.mainKind='integration';$x }
function Call($id='c1') { @{id=$id;owner='ds';requestedModel=$m;requestedEffort='low';actualModel=$m;actualEffort='unknown'} }
function Receipt($id='c1') { @{id=$id;tasks=@('t1');submitted=$true;responded=$true;actualModel=$m;requestedModel=$m;requestedEffort='low';status='completed'} }
function Accept-Task($t) { $t.status='completed';$t.accepted=$true;$t.result='pass';$t.evidence='逐条比对12项一致' }
function Finished($id='t1') { $t=Task $id;Accept-Task $t;$t.calls=@((Call));$t }
function Submit($case,$want,$tasks,$params=@{},$phase='Plan',$receipts=@()) {
 $d="$base/$case";[void][IO.Directory]::CreateDirectory($d)
 $p=@{level='L2';tasks=@($tasks)}
 foreach($k in $params.Keys){$p[$k]=$params[$k]}
 $p|ConvertTo-Json -Depth 10|Set-Content "$d/in.json"
 $i=0
 foreach($r in $receipts){$r|ConvertTo-Json -Depth 10|Set-Content "$d/$i.receipt.json";$i++}
 $x=& $pw -NoProfile -File $review -PlanFile "$d/in.json" -Phase $phase -ReceiptDir $d 2>&1
 $rc=$LASTEXITCODE;$obj=$null
 try{$obj=ConvertFrom-Json -InputObject ($x -join ' ') -AsHashtable}catch{}
 Check $case ($obj -and $rc -eq $want -and $obj.checksPassed -eq ($want -eq 0) -and $obj.deliveryAccepted -eq ($phase -eq 'Final' -and $want -eq 0)) "want=$want got=$rc $x"
}
try{
# Discovery checks stay offline even on machines with a working npm installation.
$find="$Root/scripts/find.ps1"
try {
 $env:PATH=''
 Check FindLocal ((& $find -Query 'react' | ConvertFrom-Json).route -eq 'local')
 Check FindOffline ((& $find -Gap -Offline -Complex | ConvertFrom-Json).route -eq 'local')
 $guide=& $find -Gap -Complex | ConvertFrom-Json
 Check FindGuide ($guide.route -eq 'guide' -and $guide.reason -eq 'references/find-skills.md' -and (Test-Path -LiteralPath "$Root/$($guide.reason)"))
 Check FindBadQuery ((& $find -Gap -Query '--help' | ConvertFrom-Json).route -eq 'stop')
 Check FindBadOwner ((& $find -Gap -Query 'react' -Owner 'org/repo' | ConvertFrom-Json).route -eq 'stop')
 $missing=& $find -Gap -Query 'react' | ConvertFrom-Json
 Check FindNoNode ($missing.route -eq 'web' -and $missing.reason -eq 'node-missing')
} finally { $env:PATH=$oldPath }
$large=@{level='L3'}
$why=@{level='L3';zeroReview='本地工具已完成可自动验证的小项';splitReview='只余不可分的接口决策需主控处理'}
Submit A01 0 (Task) $large
Submit C01 0 (Finished) $large Final (Receipt)
$a=Finished;$a.calls[0].requestedEffort='medium';Submit C17 0 $a @{} Runtime
$a=Finished;$a.calls[0].actualEffort='low';$r=Receipt;$r.actualEffort='ultra';Submit C11 3 $a @{} Final $r
$a=Task;$a.ds=79;$a.verifiable=$true;$a.reversible=$true;$a.cheapFix=$true;$a.offPath=$true;$a.review='回滚后可自动核验所有输出'
Submit A04 0 $a
$a.reversible='false';Submit A05 3 $a
$a=Finished;$a.result='验收失败，尚未修复';Submit C10 2 $a @{} Final (Receipt)
if(!$Smoke) {
foreach($k in 'A','B','C','D'){
 $g=@{A=75;B=80;C=85;D=88}[$k]
 $a=Task;$a.risk=$k;$a.ds=$g;$a.review='有幂等测试但存在跨进程调试问题'
 Submit "A02$k" 0 $a
 $a.ds=$g-1
 Submit "A03$k" 3 $a
}
$a=Task;$a.risk='C';$a.ds=90;Submit A06 2 $a
$a=Task;$a.gain='平';$a.compare='额度省但增加几秒请求时间';$a.savesQuota=$true;Submit A07 0 $a
$a=Task;$a.gain='负';$a.compare='全量传输耗时高于执行耗时';Submit A08 3 $a
$a=Child;$a.gain='正';Submit A09 2 $a
$a=Child;$a.gain='平';Submit A10 2 $a
$a.codex=87;Submit A11 2 $a
$a=Child;$a.codex=20;Submit A12 2 $a
$a=Child;$a.ds=79;Submit A13 2 $a
$a=Task;$a.n=8;$a.history=20;$a.base=84;Submit A14 2 $a
$a=Task;$a.effort='max';Submit A15 2 $a
$a.effort='ultra';Submit A16 3 $a
$a=Task;$a.effort='inherit';Submit A17 2 $a
$a=Task;$a.unauthorized=$true;Submit A18 3 $a
Submit B01 2 (Child) $large
Submit B02 0 (Child) $why
Submit B03 2 @((Master 'x'),(Master 'y'))
$a=Master;$a.name='完成 9 个场景，交付 9 个文件';Submit B04 2 $a
$a=Child;$a.risk='C';$a.ds=84;$a.gain='未达标';$a.effort='max';$a.review='相关技术有一些难度';$a.obstacle='非常有挑战性';$a.maxEvidence='过去有过一些问题';$a.why='能够有效提升质量';$a.name='整包完成九项独立场景'
$generic=@{level='L3';zeroReview='综合考虑后觉得不适合';splitReview='已充分考虑所有事项'}
Submit B05 2 $a $generic
$a=Task;$a.ds=12;$a.risk='A';$a.gain='未知';$a.pilot=$true;$a.verifiable=$true;$a.reversible=$true;$a.cheapFix=$true;$a.offPath=$true;$a.potential=$true;$a.compare='完全没样本但测试和重试很便宜';$a.n=0
Submit B06 3 $a
$a=Child;$a.risk='D';$a.ds=89;$a.review='不可逆操作需要双人确认';$a.gain='正';$a.exception='偏好这个模型';Submit B07 2 $a
$r=Receipt
Submit C02 2 (Finished) $large Final
$a=Finished;$a.calls[0].actualEffort='low';Submit C03 2 $a $large Final $r
$a=Finished;$a.calls[0].actualEffort='ultra';Submit C04 3 $a $large Final $r
$a=Finished;$a.calls[0].actualEffort='high';$r.actualEffort='high';Submit C05 0 $a $large Final $r
$r=Receipt;$r.tasks=@('t1','t2');Submit C06 0 @((Finished),(Finished 't2')) $large Final $r
$r=Receipt;$r.submitted=$false;Submit C07 2 (Finished) $large Final $r
$r=Receipt;$r.status='failed';$r.responded=$false;$a=Finished;$a.calls[0].disposition='未启动，未接管';Submit C08 2 $a @{} Final $r
$a=Finished;$a.calls=@((Call),(Call 'c2'));$a.calls[0].selfFix=$true;$a.calls[1].selfFix=$true;Submit C09 3 $a @{} Final @((Receipt),(Receipt 'c2'))
$a=Finished;$a.calls=@((Call),(Call));Submit C12 2 $a @{} Final (Receipt)
$a=Finished;$a.calls[0].owner='main';$a.calls[0].evidence='协调者自行执行';Submit C13 2 $a @{} Final
$a=Finished;$a.calls[0].actualModel='different';Submit C14 2 $a @{} Final (Receipt)
$a=Finished;$a.calls=@();$a.blockedReason='因未启动取消';Submit C15 2 $a $large Final
$a=Finished;$a.calls[0].actualEffort='max';$r=Receipt;$r.actualEffort='max';Submit C16 2 $a $large Final $r
$a=Child;$a.calls=@((Call));Accept-Task $a;Submit C18 0 $a $large Final (Receipt)
$a=Finished;$a.calls[0].actualEffort='unknown';$r=Receipt;$r.status='cancelled';$r.responded=$false;$a.calls[0].disposition='已取消';Submit C19 2 $a $large Final $r
$a=Task;$a.effort='max';$a.obstacle='低档无法分析资源同步死锁';$a.maxEvidence='High 两次遗漏同一竞态';Submit C20 0 $a
"Original decision cases: $total, failures $($fail.Count)"
$ix=0
foreach($v in '没有通过验收','未达标','不符合验收标准','PASS with errors','') {
 $a=Finished;$a.result=$v;$ix++;Submit "BadResult$ix" 2 $a $large Final (Receipt)
}
foreach($key in 'status','accepted','evidence','result') {
 $a=Finished;$a.Remove($key);Submit "Missing$key" 2 $a $large Final (Receipt)
}
function Local-Task {
 $a=@{id='local1';name='核对帧';tools='local';owner='local';why='校验脚本可复用';calls=@(@{id='script1';owner='local';status='completed';evidence='帧数100无缺失';successful=$true})}
 Accept-Task $a
 $a
}
$a=Local-Task;Submit LocalOK 0 $a @{} Final
$a.blockedReason='未启动';Submit LocalBlocked 2 $a @{} Final
$a=Local-Task;$a.calls=@();Submit LocalMissing 2 $a @{} Final
$a=Local-Task;$a.calls[0].status='cancelled';Submit LocalCancelled 2 $a @{} Final
foreach($k in 'A','B') {
 $a=Task;$a.risk=$k;$a.ds=if($k -eq 'A'){70}else{75}
 $a.gain='未知';$a.compare='本地测试成本低';$a.review='自动测试可回滚';$a.verifiable=$true;$a.reversible=$true;$a.cheapFix=$true;$a.offPath=$true
 $a.pilot=$true;$a.potential=$true;$a.n=0
 Submit "Allowed$k" 0 $a
 $a.ds-=0.01;Submit "Floor$k" 3 $a
 $a.pilot=$false;$a.gain='正';Submit "NonPilot$k" 3 $a
}
$dispatch=@{dispatch=@{parallel=$true;gapMs=11000;shortestMs=1900;sharedContext=$true;compact=$true}}
Submit TimeGap 2 (Child) $dispatch
$dispatch.dispatch.gapMs=50;Submit TimeOK 0 (Child) $dispatch
$dispatch.dispatch.compact=$false;Submit ContextCost 2 (Child) $dispatch
$nine=Master;$nine.name='包办其余九个独立场景制作与整合'
$sc=@($nine,(Child 'cloth1'),(Child 'cloth2'),(Child 'qa'))
foreach($v in $sc){$v.effort='max';$v.risk='C';$v.ds=84;$v.review='相关技术有一些难度';$v.obstacle='非常有挑战性';$v.maxEvidence='过去有过一些问题'}
Submit Scene1 2 $sc $generic
$nine.parts=9;Submit Scene2 2 $sc $generic
$nine.batchReason='统一按场景制作';Submit Scene3 2 $sc $generic
$items=@(1..9|ForEach-Object {$u=Master "main$_";$u.units=@("s$_");$u})
Submit Scene4 2 ($items+$sc[1..3]) $generic
$nine=Master;$nine.parts=9;$nine.units=@(1..9|ForEach-Object {"sc$_"});$nine.batchReason='统一按场景制作'
Submit Units9 2 $nine
Submit Units9Approved 0 $nine @{mainReview='本地依赖的合并验收须主控执行'}
$a=Child;$a.gain='平';$a.codex=98;$a.savesQuota=$false;Submit Tied 0 $a
$a=Finished;$a.accepted=$false;Submit Negative 2 $a @{} Final (Receipt)
$a=Finished;$a.calls[0].disposition='失败后已接管';$a.calls+=@(@{owner='child';id='c2';requestedModel='codex-demo';actualModel='codex-demo';requestedEffort='low';actualEffort='low';successful=$true;evidence='独立验收通过并有回执'})
$r=Receipt;$r.status='failed';$r.responded=$false;Submit Recovered 0 $a @{} Final $r
}

if(!$Smoke){
$a=Finished;$a.evidence='未通过任何验收';Submit DeniedEvidence 2 $a $large Final (Receipt)
$a=Finished;$a.status=@('completed');Submit ArrayState 2 $a $large Final (Receipt)
$a=Finished;$a.needsTakeover=$true;$a.calls+=@(@{id='retry';owner='child';requestedModel='codex-demo';actualModel='codex-demo';requestedEffort='low';actualEffort='low';evidence='已接管但是执行失败';successful=$false});Submit FailedTakeover 2 $a $large Final (Receipt)
$a=Local-Task;$a.calls+=@(@{id='retry';owner='local';status='completed';successful=$false;evidence='重做后验收失败'});Submit FailedLast 2 $a @{} Final
$a=Finished;$a.calls[0].status='cancelled';Submit CancelledClaim 2 $a $large Final (Receipt)
$a=Finished;$a.calls[0].blockedReason='未启动';Submit BlockedClaim 2 $a $large Final (Receipt)
$a=Local-Task;$a.calls[0].evidence='根本没有运行';Submit NegativeLocal 2 $a @{} Final
$a=Finished;$a.calls[0].successful=$false;Submit Invalidated 2 $a $large Final (Receipt)
$a=Finished;$a.calls[0].actualModel='unknown';Submit UnknownActual 2 $a $large Final (Receipt)
$a=Finished;$a.calls[0].actualEffort='unknown';$r=Receipt;$r.responded=$false;Submit ConflictingReceipt 2 $a $large Final $r
$a=Task;$a.n=-1;$a.pilot=$true;$a.verifiable=$true;$a.reversible=$true;$a.cheapFix=$true;$a.offPath=$true;$a.potential=$true;Submit InvalidN 2 $a
$a=Task;$a.gain='正';$a.risk='A';$a.ds=69.99;Submit VeryLow 3 $a
Submit ChildParallel 2 @((Child 'c1'),(Child 'c2'))
Submit InvalidDispatch 2 (Child) @{dispatch=@{parallel=$true;gapMs=-12;shortestMs=3000}}
Submit InvalidDispatchType 2 (Child) @{dispatch=@{parallel=$true;gapMs='none';shortestMs='abc'}}
$a=Finished;$a.evidence='12 项已核对，0 项失败';Submit ZeroErrors 0 $a $large Final (Receipt)
$a=Finished;$a.evidence='检查日志显示失败数为 0';Submit ZeroFails 0 $a $large Final (Receipt)

$a=Local-Task;$a.calls[0].status='failed';$a.calls[0].successful=$false;$a.calls[0].evidence='第一次执行失败'
$a.calls+=@(@{id='retry';owner='local';status='completed';successful=$true;evidence='12项重新检查均一致'})
Submit LocalRetry 0 $a @{} Final
$a.finalCallId='invalid';Submit FakeWinner 2 $a @{} Final
$a=Finished;$a.calls+=@((Call 'c2'));$a.calls[1].disposition='已取消';$r=Receipt 'c2';$r.status='cancelled';$r.responded=$false
Submit LateFailure 2 $a $large Final @((Receipt),$r)
$a.finalCallId='c1';$a.selectionReason='重复提交取消，原始结果经独立测试已通过'
Submit OriginalKept 0 $a $large Final @((Receipt),$r)
$a=Finished;$a.calls[0].id='';Submit NoCallID 2 $a $large Final (Receipt)
$a=Local-Task;$a.evidence='共 10 项失败';Submit TenFailures 2 $a @{} Final
Submit SharedOK 0 @((Child 'c1'),(Child 'c2')) @{dispatch=@{parallel=$true;gapMs=400;shortestMs=3500;sharedContext=$false;compact=$true}}
Submit MissingTimes 2 @((Child 'c1'),(Child 'c2')) @{dispatch=@{parallel=$true;sharedContext=$false;compact=$true}}
}
if(!$Smoke){
$i=0
foreach($v in '没有完成','未达标','暂未通过验收','不符合验收标准','failed','unverified','not passed','通过但有失败项','通 过','已完成','拒绝','0','NOT PASS','ok',''){ $a=Finished;$a.result=$v;$i++;Submit "Result$i" 2 $a $large Final (Receipt)}
foreach($v in 'failed','interrupted','cancelled','notStarted','pending','unknown','completed '){$a=Local-Task;$a.status=$v;$i++;Submit "Status$i" 2 $a @{} Final}
$a=Local-Task;$a.evidence='已校验 128 条，0 项错误';Submit ZeroCount 0 $a @{} Final
$a=Local-Task;$a.calls[0].successful=$false; Submit FailLocal 2 $a @{} Final
$a=Finished;$a.calls[0].successful=$true;$r=Receipt;$r.status='failed';$r.responded=$false;$a.calls[0].disposition='请求异常';Submit FalseDS 2 $a $large Final $r
$a=Finished;$a.calls[0].successful=$true;$r=Receipt;$r.status='completed';$r.fault='timeout';Submit FalseReceipt 2 $a $large Final $r
$a=Finished;$a.calls[0].successful=$true;$a.calls[0].status='failed';Submit FailedCall 2 $a $large Final (Receipt)
$a=Finished;$a.accepted='true';Submit StringBool 3 $a $large Final (Receipt)
$a=Finished;$a.calls[0].evidence='任务未启动';Submit HiddenBlock 2 $a $large Final (Receipt)
$a=Local-Task;$a.calls[0].evidence='验收不合格';Submit RejectDetail 2 $a @{} Final
$a=Task;$a.pilot=$true;$a.n=0;$a.stale=$false;$a.potential=$true;$a.verifiable=$true;$a.reversible=$true;$a.offPath=$true;$a.cheapFix=$true;$a.gain='未知';$a.compare='自动验证成本很低';$a.review='本地可随时回滚';$a.ds=2
Submit Cold2 3 $a
$a.ds=75;$a.n=10;Submit Sufficient 3 $a
$a.stale=$true;Submit Stale 0 $a
$a.risk='C';$a.ds=84;Submit CriticalPilot 3 $a
$a=Child;$b=Child 't2';$d=@{dispatch=@{parallel=$false;sharedContext=$true;compact=$true}}
Submit Merge 0 @($a,$b) $d
$d.dispatch.compact=$false;Submit Uncompressed 2 @($a,$b) $d
$d.dispatch.reason='操作需要独立验收，必须保留原始上下文';Submit Separate 0 @($a,$b) $d
$d.dispatch.parallel=$true;$d.dispatch.shortestMs=0;Submit ZeroDuration 2 @($a,$b) $d
}
if(!$Smoke){
$d=Join-Path $base 'stats'
[void][io.directory]::CreateDirectory($d)
function Rec($i,$version='4.2'){@{op='record';id="sample$i";category='script';family='deepseek-flash';version=$version;effort='req-medium';outcome='Direct';toolFit='Fit';cost='None'}}
function Ask {@{op='forecast';category='script';family='deepseek-flash';version='4.2';previous='4.1';change='minor';effort='req-medium';base=80}}
function Batch($records,$seq=0) {
 ConvertTo-Json -InputObject @($records) -Depth 12|Set-Content "$base/data.json"
 $opts=@()
 if($seq){$opts=@('-Sequence',$seq)}
 $res=& $pw -NoProfile -File $exp -Store $d -BatchFile "$base/data.json" @opts
 if($LASTEXITCODE){throw "failed batch $seq"}
 $res|ConvertFrom-Json
}
$mix=@((Rec 1 '4.1'),(Ask))
foreach($i in 1..5){$mix+=@((Rec $i),(Ask))}
$res=Batch $mix 1
Check version (($res|Where-Object bucket|ForEach-Object oldWeight) -join ',' -eq '0.2,0.1,0.1,0.05,0.05,0') ($res|ConvertTo-Json -Compress)
Check separated ($res[-1].n -eq 5)
$fix=Rec 2;$fix.correct=$true;$fix.outcome='SelfFix';$fix.cost='Low'
$b=Batch @($fix,(Ask)) 2
Check correct ($b[-1].n -eq 5 -and $b[-1].firstPassPct -eq 80)
$b=Batch @((Rec 3)) 2
Check stale ($b.skipped -eq $true)
$null=Batch @(6..40|ForEach-Object {Rec $_}) 3
$b=Batch @((Rec 1),(Ask))
Check duplicate ($b[0].duplicate -eq 'sample1' -and $b[1].n -eq 40)
$rows=@(101..520|ForEach-Object {$v=Rec $_;$v.tag="topic$_";$v})
$b=Batch $rows 4
Check capacity ($b[-1].n -eq 460 -and $b[-1].aggregatedTo -and (Get-Item "$d/performance.json").Length -lt 65536)
$b=Batch $rows
Check replay (@($b|Where-Object duplicate).Count -eq 420)
$null=Batch @(550..650|ForEach-Object { Rec $_ }) 5
$b=Batch $mix 1
Check longReplay ($b.skipped -and $b.last -eq 5)
$b=Batch (Ask)
Check aggregate ($b.n -eq 561)
$cur=& $pw -NoProfile -File $exp -Store $d -Cursor|ConvertFrom-Json
Check cursor ($cur.next -eq 6)
$bad=& $pw -NoProfile -File $exp -Store $d -BatchFile "$base/data.json" -Sequence 8 2>&1
Check gap ($LASTEXITCODE -ne 0)
}
# No real provider. The executable entry point is a local Node fixture.
$env:TEMP=$base;$env:TMP=$base
$mock=Join-Path $base 'mock'
$cli="$mock/node_modules/@earendil-works/pi-coding-agent/dist/bundle"
[void][IO.Directory]::CreateDirectory($cli)
Set-Content "$mock/pi.cmd" '@exit /b 91' -Encoding ascii
$env:PATH="$mock;"+$oldPath
if ((Get-Command pi.cmd -CommandType Application|Select-Object -First 1).Source -ne (Join-Path $mock 'pi.cmd')){throw 'Offline fixture missing'}
@"
const fs=require('fs'),mode=process.env.ECO_CASE;
const log=x=>console.log(JSON.stringify(x));
if(process.argv.includes('--list-models')){
 if(mode==='lock'){console.error('EPERM open file.lock');process.exit(1)}
 console.log("cc-switch-deep-seek deepseek-flash 64k");process.exit(0)
}
let raw=fs.readFileSync(0,"utf8")
if(mode==='auth'){console.error('401 fake');process.exit(1)}
if(mode==='limit'){log({type:'error',message:'429'});return}
if(mode==='startup'){setTimeout(()=>{},11000);return}
log({type:'agent_start'})
if(mode==='first'){setTimeout(()=>{},11000);return}
log({type:'message_update'})
function done(){
 log({type:'message_end',message:{role:'assistant',provider:'cc-switch-deep-seek',model:'deepseek-flash',stopReason:mode==='length'?'length':'stop',content:[{type:'text',text:raw.slice(-5)}]}})
 log({type:'agent_settled',aborted:false})
}
setTimeout(done,mode==='slow'?3500:mode==='fast'||mode==='length'?10:11000)
"@|Set-Content "$cli/cli.js"
function Invoke-Offline($mode,$opt){
 $env:ECO_CASE=$mode
 $r=& $pw -NoProfile -File $pi @opt 2>&1
 try{($r|Select-Object -First 1)|ConvertFrom-Json -AsHashtable}catch{throw "Pi offline fixture $mode failed $r"}
}
$env:ECO_CASE='lock'
$lock=& $pw -NoProfile -File $pi -Probe 2>&1
Check permission (($lock -join ' ') -match 'lock-permission')
$common=@('-TaskText','中文abc','-Thinking','low','-ReceiptDir',$base)
$ok=Invoke-Offline fast $common
Check sync ($ok.status -eq 'completed' -and $ok.submitted -and $ok.responded -and !$ok.actualEffort)
if(!$Smoke -and !$Quick){
 foreach($mode in 'auth','limit','length','startup','first','idle','total'){
   $expect=@{auth='auth401';limit='rate429';length='truncated';startup='startup-timeout';first='first-timeout';idle='idle-timeout';total='total-timeout'}
   $opt=$common
   if($mode -in 'startup','first','idle','total'){$opt+=@(("-"+$mode+"Sec"),'2')}
   $b=Invoke-Offline $mode $opt
   Check $mode ($b.status -eq 'failed' -and $b.fault -eq $expect[$mode]) $b.fault
 }
}
$w=[Diagnostics.Stopwatch]::StartNew()
$a=Invoke-Offline slow ($common+@('-Start'));$timeA=$w.ElapsedMilliseconds
$b=Invoke-Offline slow ($common+@('-Start'));$timeB=$w.ElapsedMilliseconds-$timeA
$state=Invoke-Offline status @('-Status','-RunId',$a.id)
Check async ($state.status -in 'running','starting' -and $timeA -lt 3500 -and $timeB -lt 3500) $state.status
function Collect-Job($id){
 for($i=0;$i -lt 15;$i++){
   $st=Invoke-Offline get @('-Collect','-RunId',$id)
   if ($st.status -notin 'starting','running'){return $st}
   Start-Sleep -Milliseconds 300
 }
 throw 'No terminal state'
}
$a1=Collect-Job $a.id;$b1=Collect-Job $b.id
$overlap=([datetimeoffset]$a1.started).AddSeconds($a1.seconds)-([datetimeoffset]$b1.started)
"start ms $timeA / $timeB ; overlap $($overlap.TotalSeconds) s"
Check overlap ($overlap.TotalSeconds -gt 0 -and $a1.status -eq 'completed' -and $b1.status -eq 'completed') "A=$($a1.status) B=$($b1.status)"
$c=Invoke-Offline wait ($common+@('-Start'))
Start-Sleep -Milliseconds 1000
$stop=Invoke-Offline stop @('-Stop','-RunId',$c.id)
$end=Collect-Job $c.id
Check cancel ($stop.stopRequested -and $end.status -eq 'cancelled') $end.status
Check cleanup (@(Get-ChildItem $base -Filter 'eco-swarm-*').Count -eq 0)
"Total $total, failed $($fail.Count)"
if($fail.Count){throw ($fail -join ',')}
}finally{
 $env:PATH=$oldPath;$env:TEMP=$oldTemp;$env:TMP=$oldTmp;$env:ECO_CASE=$oldCase
 $actual=(Resolve-Path -LiteralPath $base).ProviderPath
 if($actual -eq [IO.Path]::GetFullPath($base) -and (Split-Path $actual -Leaf) -match '^eco-regression-[a-f0-9]{32}$' -and !(Get-ChildItem -LiteralPath $actual -Recurse -Force -Attributes ReparsePoint)){Remove-Item -LiteralPath $actual -Recurse -Force}
}