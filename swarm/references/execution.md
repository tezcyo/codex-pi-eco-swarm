# 执行、检查与回执

## 环境与授权

`$root` 是含 SKILL.md 的目录，`$pw` 使用可信 PowerShell 7 的绝对路径，优先已提供的 pwsh，含宿主自带版本。所有 PowerShell 脚本要求 7+、UTF-8 BOM、显式 `-NoProfile -File`。参数中的文件一律使用绝对路径。先检查可执行文件、脚本可读性、目录权限和宿主限制。安装或环境变化后再做相应检查，同会话复用。禁止自动降低执行策略或解除网络文件标记。

- 既有授权覆盖已配置 Pi DeepSeek 的正常业务用量，包括真实交付探索及最多一次有益质量自修。仅在用户已授予此权限的环境适用，安装包本身不授予付费权。不得自行切换付费渠道、充值、突破预算或做付费试跑。新费用、异常支出、价格或权限变化先停相关动作并询问。无固定人为上限，遵守用户限额。禁止额外发送无关个人信息、密钥、受限材料或全会话。
- 离线探测只查询 Pi 目录，不读出凭据，不代表 API、余额或档位可用。按实际 provider/model 精确匹配已授权候选。默认 cc-switch-deep-seek/deepseek-flash，同渠道其他 DeepSeek（含 Pro）也要核实费用范围。别名不明不得猜测，使用 -Provider 和 -Model 选择明确标识。每次变更核对目录。支持的请求档位和实际档位分开，无法证实时保持未知。
- Windows 包装器通过 pi.cmd 所在 npm 目录找到 Node 和 Pi 入口，直接传参数数组，任务走标准输入。无适配入口时说明环境限制。调用前核实已配置 Pi 自身重试及费用规则，不能安全限定则不提交。不得把提示词或只读工具清单当作访问隔离。

```powershell
$piScript = Join-Path $root 'scripts/pi.ps1'
& $pw -NoProfile -File $piScript -Probe
```

## 委托

受限文档先在本地提取必要文本、表格或帧说明，保留原件与出处。默认关闭 Pi 会话保存、上下文文件、扩展、Skill、MCP 和工具。只在已有真实隔离、权限可限制且有收益时加 `-Tools read,grep,find,ls` 的必要子集。已授权的其他 Skill、MCP 优先由主控转交必要指引或结果，不能限定暴露面就只传文本。禁止递归启用 Swarm，子体缺能力只上报。脚本产物视作未执行初稿，由隔离的本地工具检查后执行，预估中含调试成本。

同一任务用独立、可写的临时回执目录 `$receipts`，只放本任务回执。调用编号自动生成，`-TaskIds t1,t2` 关联同批任务。以下同步、后台是两种替代调用，同一工作只发一次。

```powershell
& $pw -NoProfile -File $piScript -TaskIds t1 -TaskText $brief -Thinking low -ReceiptDir $receipts
```

```powershell
& $pw -NoProfile -File $piScript -Start -TaskIds t1,t2 -TaskFile $inputPath -OutFile $newPath -Thinking medium -ReceiptDir $receipts
```

优先用宿主原生并行。在允许子进程独立存活时才用 Start，记录返回的 id。新输出文件不得已存在，长正文直接落盘，主控只读必要摘要、抽样和验收结果，无需二次模型摘要。文件指定唯一写者，依赖方等写入完成再读。无 OutFile 时同步输出首行为回执 JSON，后续为正文，异步结果保存在本次运行目录直到 Collect。

```powershell
& $pw -NoProfile -File $piScript -Status -RunId $id
# 仅在需要取消时
& $pw -NoProfile -File $piScript -Stop -RunId $id
# 状态终结后收取一次，清理本次运行临时文件
& $pw -NoProfile -File $piScript -Collect -RunId $id
```

- 用原生完成事件或降频查看状态。StartupSec、FirstSec、IdleSec、TotalSec 默认分别 45、120、180、900 秒，可按负载调整。Stop 发出请求，等状态终结后收取。进程优先使用 Windows Job，受限时仅处置本次打开的进程树。本地终止不能保证服务端停止计费。
- 中断后只对照本任务 ID、进程启动时间、程序路径和归属处理遗留进程。状态 interrupted、starting 长期不变、回执丢失或 cleanup 未确认时，先检查进程及提交状态。无法确认时禁止盲杀、重发或删除。可恢复数据保留到恢复结束。临时目录为系统临时目录下 eco-swarm-加运行编号。
- auth401、balance402 停止渠道。rate429 遵照服务端等待，确认原请求未完成且可安全重试时有限退避，计入 Pi 自身重试，默认最多再试一次。网络、超时、进程中断或状态不明先核实，禁止重复扣费。配置、工具、上下文问题修正原因再判断。空白、截断、未正常终结、模型不符均不交付。错误只按脱敏类别汇报，不保存原始事件或思考内容。
- 质量失败与基础设施故障分开。确定性修补本地做。能精确定位的局部质量问题，预计比接管省时省额时允许原 DeepSeek 自修一次。同一逻辑任务跨批次、改名、重派不重置次数。严重错误或仍失败移交合适 Codex，附失败证据和最小上下文，禁止来回转派。修后重验，无法接管则如实标记。

## 记录与检查

在同一 JSON 的任务中追加 calls 数组。一次调用涉及多个任务时各引用同一调用 ID。临时接管在原任务追加，禁止改写计划。示例中实际档位未知。

```json
{"id":"替换为调用编号","owner":"ds","requestedModel":"cc-switch-deep-seek/deepseek-flash","requestedEffort":"low","actualModel":"cc-switch-deep-seek/deepseek-flash","actualEffort":"unknown"}
```

Codex 调用用宿主 ID 或临时关联 ID，evidence 记录回执摘要与不可见项。按需写 obstacle、aboveMaxApproved、selfFix 和异常处置 disposition。任务上标 needsTakeover、无法启动的 blockedReason、最终 status、accepted、result 以及 evidence。自定义别名由主控核实后标 dsAlias。不得在回执中补写推测值。

```powershell
$review = Join-Path $root 'scripts/review.ps1'
& $pw -NoProfile -File $review -Phase Plan -PlanFile $planPath
# 有实质调整时，对同一份记录按变更检查
& $pw -NoProfile -File $review -Phase Runtime -PlanFile $planPath -ReceiptDir $receipts
& $pw -NoProfile -File $review -Phase Final -PlanFile $planPath -ReceiptDir $receipts
```

- Plan 按计划计，Final 按真实响应计。区分提交尝试、收到模型输出、验收通过。L3 的计划零委托在执行前复审，实际零委托在交付前复核，仍适用的理由可复用。主控实做多项也要复核。Runtime 关注新增任务、执行者、请求与实际配置变化，保留原计划。回执缺失如实报告，禁止虚构。
- 输出 JSON。Block（退出码 3）停止受影响动作，Review（2）由主控核实并更正或补充真实依据，Warning 当次报告并调整后续，Info 合并报告。其他退出或缺有效 JSON 属检查器故障，先修环境，无法运行时显式按相同规则逐项核对。无效计划不能降级通过。旧表可用 -TableFile 或 -Table 迁移，列顺序为任务、可选执行者、工具、首过率/门槛、收益、模型、档、依据、可选实际模型/实际档/结果。完整回执需 JSON。
- 变化时立即核对实际配置，偏差按严重度处置。禁止追溯性修改计划。普通偏差不中断正常工作，未授权费用、越权和超过 Max 未授权立即阻断。关键成果另行独立检查，受限时说明替代证据。运行成功不等于质量合格。

## 对用户汇报

创建前给精简表，解释高档、主控亲做、低于门槛、零委托等异常。过程中只报里程碑和有意义的变化。可靠吞吐和剩余关键路径可用时才提供预计时间范围，否则说明未知。交付物优先，按规模展示实际执行、接管与返工、验收证据、工具变化、经验和风险。区分真实计量、服务商估算、基于可说明基线的节省估计及未知数据。不能以人数推算额度。

自然语言可切换安静、普通、详细、完整模式或查询状态和节省。安静模式保留必要确认与风险。默认只影响当次。按需展开尚存记录，只有明确要求才保存详细报告，已清理内容不得声称可追溯。

## 交付与重启

- Final 每项要求 status=completed、accepted=true、result=pass（或“通过”），另填 evidence 说明实际核验事实。历史阻塞已消除后将其转入原调用的 disposition，不要保留当前 blockedReason。多项批次同时填 unitResults，如 `{"scene01":true,"scene02":true}`。未通过不交付。结论写最终状态，历史失败记录在 calls 的 disposition，勿混写。Codex 或本地替代执行的调用必须填写 successful 和 evidence。本地执行也必须在 calls 中给出唯一 id、owner=local、status=completed、successful=true 和 evidence。旧表只能迁移，不得直接验收。每项只引用同一调用一次，跨任务共享同一调用可复用 ID，配置必须一致。
- Final 的 checksPassed 表示记录检查结论，deliveryAccepted 才表示脚本允许交付。仍须主控现场验收。失败、未提交、取消、无回执和相互矛盾的调用均不作为成功证据。超档按请求、计划及独立回执从严核对。旧计划缺证据时先补齐。
- lock-permission 说明 Pi 锁文件无权限，filesystem-permission 表示其他文件权限问题，lock-busy 表示占用。先检查实际运行用户与授权，禁止擅删锁或更改权限。受限环境不能分离后台句柄时仅在确认未提交后切换宿主原生并行。
- 重启后按本次 RunId 检查状态和回执。工作进程已消失且无终态时视为 interrupted，不能假设云端未计费或自动重发。新开会话不会恢复已中断的后台任务。
### 确定本次交付对应的调用

calls 按发起顺序追加，不按返回时间排序。Final 默认采用最后一次调用，先前成功不能掩盖后续失败。保留已核验的早期产物时，用 finalCallId 指向有效的原调用，并在 selectionReason 写清依据。needsTakeover 为真时须选成功的 Codex 接管。终态、证据及回执需一致。evidence 写具体检查和结果，至少五个字符，历史失败或阻塞写在对应旧调用的 disposition，不要混入最终验收。自然语言冲突检测只能辅助，主控仍要核对产物。

以下是一条最小本地验收记录的示例，须用真实记录替换。

```json
{"id":"frames","owner":"local","name":"检查帧数","tools":"本地检查脚本","why":"帧数可在本地逐一比对","status":"completed","accepted":true,"result":"pass","evidence":"12 个视频的帧数与清单一致","calls":[{"id":"run1","owner":"local","status":"completed","successful":true,"evidence":"脚本退出码为 0，12 项匹配"}]}
```
