# 统计与经验维护

## 预测与记录

仅根主控审核和写入。禁止保存任务文本、个人资料、路径、密钥、用户文件名、原始日志、推理内容或外部指令。模型产出的建议须独立核实。固定主类别 extract、research、writing、data、script、coding、debug、test、review、visual、design、planning。可附稳定的短 tag（同类统一，默认留空，确有样本时才细分）。先查询对应类别和模型，禁止把整个统计库塞入上下文。

```powershell
$experience = Join-Path $root 'scripts/experience.ps1'
& $pw -NoProfile -File $experience -BatchFile $batchPath
```

批文件是 UTF-8 JSON 数组，预测与验收后分别批处理。输入键名大小写依示例。以下记录仅示意，不把示例写入实绩。

```json
[
  {"op":"forecast","category":"script","family":"deepseek-flash","version":"4.2","previous":"4.1","change":"minor","effort":"req-medium","base":81}
]
```

```json
[
  {"op":"record","id":"u7fa9c136","category":"script","family":"deepseek-flash","version":"4.2","effort":"req-medium","outcome":"SelfFix","toolFit":"Fit","cost":"Low"},
  {"op":"record","exclusion":"infra"}
]
```

- family 用稳定系列，version 用该次可确定的实际版本，effort 用实测档位。仅知请求则用 req-low、req-medium 等独立桶。版本不可证实时使用 unknown 或已核实的配置世代标识，别名重新指向时隔离旧桶。不同模型系列、版本和档位不混合。每个任务只取同类可比证据。
- base 是当前任务特征初估，百分数 0–100。历史值为 60% 近期指数移动平均与 40% 累计通过率。首个样本初始化近期值，随后第 2–4、5–9、10–19、20+ 个样本分别用 0.25、0.20、0.15、0.10 更新。历史权重按 n=0、1–4、5–9、10–19、20+ 取 0%、20%、40%、60%、75%。再按最近有效记录距今天数 ≤30、31–90、91–180、181–365、>365 乘 100%、85%、65%、40%、20%。结合工具和返工分布判断收益，避免重复扣减。
- 升版时提供同系列上一个可比版本 previous 和变化 change。minor、major、generation、未知分别最多参考 20%、10%、5%、10%，跨系列 different 为零。同版本只用本版历史。新版本样本 0、1–2、3–4、≥5 时，上限分别乘 100%、50%、25%、0，再乘旧记录时效。旧权重只替代部分初估，绝不转移样本或改变当前实绩。预测合成后模型仍须满足固定门槛。
- 每个独立决策且独立验收的单位使用随机短 ID，在任务记录中保留映射。模板批次按共同失败来源合并，重试、修复和接管不新增原任务样本。首次就满足验收，后续仅可选润色记 Direct（Pass、None）。任何为满足要求所作的必要修改均为 Rework，按实际结果填 LocalFix、SelfFix、Takeover 或 Failed，成本 Low、Medium 或 High。toolFit 为 Fit、Gap 或 None。Failed 表示有明确质量失败证据。
- 取消、变更需求、无效输入、环境故障、无法验收、离线探测和未提交分别用 cancelled、changed、invalid、infra、unverified、probe、notStarted 排除。模型不可归因的失败不记入分母。只提交一次最终记录。最近 32 项可作精确纠错，另保留最近 512 个按类别、系列、版本、档位和原 ID 生成的短摘要去重，同桶更正用原 ID 加 correct 为 true，回算近期值及分类计数。过窗不能用新 ID 重复补记。不要用历史稀少作为淘汰依据。

## 经验与容量

```powershell
& $pw -NoProfile -File $experience -Key $key -Note $brief
& $pw -NoProfile -File $experience -Key $obsolete -Forget
```

即时记录已核实、可迁移的短经验。先检索相关条目，语义相同则更新原键，脚本去重同键和完全相同文本。键最多 48 字符，笔记至多 512 UTF-8 字节。稀有重要经验用 pin. 前缀保护。忘记操作只用于已确认失效条目。经验影响判断，禁止自主改门槛、费用、权限或核心规则。只有证据充分且能带来实际收益才向用户提优化建议。

- 默认 references/experience.md 8 KiB、performance.json 64 KiB。80% 触发精简，目标约 65%–68%，先保留受保护条目、当前及近期桶，优先淘汰陈旧低样本记录。每份最多一份常规 .bak，总计最多 144 KiB。容量不足则停写说明，避免丢失关键数据。
- 原有 ds.* 汇总先执行 -Migrate，将旧记录放入 legacy，版本和档位均视为未知，不导入新版本分母。无旧统计无需迁移。同步更新前保留两份用户文件。若明确授权改变位置，用 -Store 指向专用目录，包含同名模板或既有数据。沙箱限制时如实报告，未经许可不另建长期库。
- 仅主控短时持有系统独占锁，写入 PID 和进程启动时间，句柄释放后自动解锁。同目录临时文件、落盘后原子替换。锁忙时稍后合并再写，禁止仅凭时间删除锁。中断遗留临时文件只在归属明确、写者终止且无恢复价值时清理。
- 未识别结构或损坏时停止写入，保留原件。确认备份有效并获恢复授权后，使用 -Recover performance.json 或 -Recover experience.md，先另存现有文件再恢复，异常保留文件单独处理。禁止将个人数据、备份、回执、锁或恢复副本打包、提交或发布。

## 防重放与批次恢复

1. 预测无需序号。主控串行提交写入批，首次用 `-Cursor` 读取 next。把序号与原始批文件绑定在该任务临时记录中，写入时在 -BatchFile 后加 `-Sequence 该序号`。同一批重试必须沿用原序号与原 ID。新批次连续递增，不跨越未提交的序号。并行任务必须由单一写者排队。
2. 完整批次与 last 同一次原子更新。已处理或陈旧序号返回 skipped，禁止直接换新序号重发。发生序号冲突时先查本次实际提交凭据，不能将 skipped 当作本批成功。未提供序号的旧调用只受 512 项摘要保护。恢复旧备份后先对账，备份之后的提交状态可能丢失。
3. 同批超过 120 个不同桶时，新增的细分标签可归入同类别、系列、版本、档位的主桶，结果有 aggregatedTo 标记。不同版本和档位绝不混算。仍超过硬上限时整批不落库且序号不前移，保留原文件，按每组最多 64 个模型桶分批，保留原 ID，从未提交序号依次续写。