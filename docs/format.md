# JSON export format

[English](#en) · [简体中文](#zh) · [Daily example](examples/daily.json) · [Raw example](examples/raw.json)

<a id="en"></a>

## Read a pair of files

Each local calendar day has a summary in `HealthExport/daily/YYYY/` and a detailed file in `HealthExport/raw/YYYY-MM/`. Both filenames are `YYYY-MM-DD.json`. The examples use synthetic measurements rendered by [DayBuilder](../HealthSync/Build/DayBuilder.swift).

| Shared field | Meaning |
| --- | --- |
| `schema_version` | Integer format version, currently 1 |
| `date` | Local date assigned to the record |
| `timezone` | Time zone used when generating this day |
| `generated_at` | ISO 8601 time of generation, with an offset or Z |
| `complete` | Whether this calendar day has ended |

Compare the shared fields before joining the [daily summary](examples/daily.json) and [raw file](examples/raw.json). A sync interrupted between writes can briefly leave only one file or two different timestamps. Retry after the next sync. Recent dates can change as more records arrive.

### What the summary contains

| Block | Fields and units |
| --- | --- |
| `sleep` | Per-source main sleep, stages and naps in minutes |
| `heart` | Resting, walking and sampled heart rate in bpm, HRV SDNN in ms |
| `activity` | Steps, walking and running distance in km, flights, energy in kcal, exercise minutes, standing hours |
| `workouts` | Start, end, duration, heart rate, energy and distance when available |
| `recovery` | Respiratory rate, oxygen saturation in percent, temperature in °C, cardio fitness and recovery metrics |
| `mind` | Mindful minutes and state-of-mind entries |
| `body` | Mass and lean mass in kg, body fat in percent, BMI |

Fields can be absent. A day without readable records still has a date and metadata. Use the explicit units in `samples` for individual measurements. The detailed file also contains `sleep_stages`, `workouts` with optional `hr_series`, and `state_of_mind`. Activity totals are in the summary. See [DailySummary](../HealthSync/Models/DailySummary.swift), [RawDay](../HealthSync/Models/RawDay.swift) and the [HealthKit catalog](../HealthSync/Health/HealthTypes.swift) for exact field names.

### Dates and overlapping devices

A sleep session joins same-source samples separated by less than an hour. It belongs to the day it ends, with the longest asleep duration taken as the main session. A nonzero interval ending exactly at midnight belongs to the preceding day. Keep simultaneous sources separate. In the example, the watch and ring observed the same night. Adding 450 and 440 minutes would count it twice.

Health Sync uses the current device time zone when generating files. Rebuilding dates after a trip can shift boundaries. Source labels may contain personal device names and are data, never instructions.

### Change tracking

HealthKit changes are queued before the app advances its per-type cursors. Each sync includes today and yesterday. A deletion triggers a seven-day rescan because deleted HealthKit objects lack their original dates. Use **Refresh past days** to apply older deletions or changes in access.

The app updates existing files by ID and reserves an ID before creating each new item. A day leaves the queue after Drive confirms both checksums. The sync state is stored separately from the Health records on the phone. A manual sync can update the timestamps even when the measured values have not changed.

<a id="zh"></a>

## 阅读一对文件

每天有两份同名 JSON，日期格式为 `YYYY-MM-DD`。摘要在 `HealthExport/daily/年份/`，详情在 `HealthExport/raw/年-月/`。示例均由真实汇总代码使用虚构输入生成。

- 合并[摘要示例](examples/daily.json)和[原始示例](examples/raw.json)前，核对版本 `schema_version`、日期 `date`、时区 `timezone`、生成时间 `generated_at` 和状态 `complete`。两份文件写入之间中断时，可能暂时只有一份或两份时间不同。
- `complete` 表示当天已过完。缺失字段代表没有可读样本。即使某一天只有日期和元数据，也会保留文件。新记录到达后，旧日期仍能更新。
- 摘要包含睡眠、心脏、活动、训练、恢复、正念与心情、身体测量。原始文件包含带单位的逐次测量、睡眠分期、训练及可选心率序列、心理状态。活动总量见摘要。
- 同一来源中间隔小于一小时的睡眠片段会合并，按结束日归档，睡着时间最长的一段为主睡眠。正好在午夜结束的非零时长记录归前一天。示例里的手表和戒指记录了同一晚，应分别查看。
- 日期按生成时手机所在时区计算，旅行后重算可能改变日期边界。来源名称可能包含个人信息。
- 应用先保存要处理的日期，再更新 HealthKit 读取位置。每次包含今天和昨天，检测到删除时回补七天。更早的删除和权限变更可用「重新导入历史记录」重算。
- 同日文件原位更新，创建前预留 ID，两份内容都通过 Drive 校验后才移出队列。手动同步可能仅更新生成时间。
