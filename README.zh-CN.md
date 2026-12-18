<p align="center">
  <img src="docs/images/health-sync.svg" width="100%" alt="Health Sync · 从 Apple 健康同步到 Google 云端硬盘">
</p>

<p align="center">
  <a href="README.md">English</a>　·　<strong>简体中文</strong>　 · 　<a href="docs/setup.md#zh">真机配置</a>　 · 　<a href="docs/format.md#zh">JSON 格式</a>　 · 　<a href="LICENSE">MIT</a>
</p>

**Health Sync** 把你选择的 Apple 健康记录，按天保存到自己的 Google 云端硬盘。每天有两份 JSON。看一周趋势时读摘要，想了解某一晚的睡眠分期或某次训练的心率，再打开原始记录。

数据在 iPhone 上整理，直接上传到你的 Drive。你使用自己的 Google 账号和 OAuth 客户端，无需部署服务器。

<p align="center">
  <img src="docs/images/connect.zh.png" width="31%" alt="选择健康数据并连接 Google">
  <img src="docs/images/import.zh.png" width="31%" alt="首次导入 365 天中的第 248 天">
  <img src="docs/images/synced.zh.png" width="31%" alt="同步完成，待同步天数为零">
</p>

<p align="center"><sub>SwiftUI 界面预览，数据为虚构示例 · iOS 18 及以上 · 简体中文和英文</sub></p>

## 打开 Drive 会看到什么

```text
HealthExport/
├── README.md
├── daily/2026/2026-03-14.json       # 每日摘要、活动总量、分来源测量
└── raw/2026-03/2026-03-14.json      # 逐次测量、睡眠分期、训练心率序列
```

- **分开看手表和戒指。** 同一晚的睡眠按设备来源分别统计，归到醒来的日期。
- **先同步最近一周。** 之后自动在前台补齐近一年，可以暂停，下次打开继续。也能手动选择全部可读历史。
- **有变化就更新原文件。** 设备晚些时候补写记录，应用会重算相关日期。两份文件都通过校验，才算完成一天。

[查看数据格式与示例](docs/format.md#zh)，了解单位、日期边界和缺失值的含义。

## 在 Mac 上试运行

模拟器测试使用虚构健康样本和模拟的 Drive 响应，无需登录 Google 或配置签名团队。需要 Xcode、iOS 模拟器、Python 3 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。首次构建会联网获取锁定版本的依赖。

```sh
git clone https://github.com/Crun7/health-sync.git
cd health-sync
brew install xcodegen
make test
```

默认模拟器是 **iPhone 18 Pro**。可用 `xcrun simctl list devices available` 查看已有机型，再把对应名称传给 `make test SIMULATOR="iPhone 16 Pro"`。

| 命令 | 用途 |
| --- | --- |
| `make project` | 生成 Xcode 工程并写入依赖锁定文件 |
| `make test` | 运行签名脚本测试与 Swift 模拟器测试 |
| `make lint` | 检查 Swift 格式、应用配置和权限声明 |

## 在自己的 iPhone 上使用

**[查看真机配置步骤 →](docs/setup.md#zh)**

使用自己的 HealthKit App ID、同一 Bundle ID 的 Google iOS 客户端和已有的 Apple Development 证书。安装脚本在安装前会核对描述文件、应用签名、账号配置和目标手机。

完成授权后，可以点「立即同步」。打开应用、系统后台刷新或快捷指令中的「同步健康数据」也可以触发检查。成功后 30 分钟内通常会跳过重复的自动同步。后台时间由 iOS 决定，锁屏时健康记录可能无法读取。

## 隐私与边界

- 只向 HealthKit 请求读取权限。[支持的 26 类项目](HealthSync/Health/HealthTypes.swift)包括睡眠、心率、训练和心理状态。只开启你愿意保存到云端的项目。
- Google 登录使用基础账号信息和 [`drive.file`](https://developers.google.com/workspace/drive/api/guides/api-specific-auth)。应用按本地配置的邮箱摘要核对账号，检查目录归属及共享状态，遇到重名冲突时停止。
- 导出文件是**可直接读取的敏感 JSON**，可能包含来源名称和时间戳。请保持目录私有。应用不额外加密文件，退出登录后 Drive 中的文件仍保留。
- 缺失字段表示没有读到样本。`complete` 只表示当地当天已结束。设备仍可能稍后补写记录。导出仅覆盖所选数据，无法还原整个健康数据库。

反馈问题时请提供版本、复现步骤及虚构样例，避免在 Issue 或 PR 中上传健康文件、设备标识、凭据和未脱敏日志。

## 代码入口

[健康读取](HealthSync/Health/HealthKitReader.swift) → [按天汇总](HealthSync/Build/DayBuilder.swift) → [同步引擎](HealthSync/Sync/SyncEngine.swift) → [Drive 上传](HealthSync/Drive/DriveRESTClient.swift)

使用 Swift 6 和 SwiftUI。唯一直接引入的 Swift 包是 [GoogleSignIn-iOS](https://github.com/google/GoogleSignIn-iOS)，具体依赖见[版本锁定文件](Config/Package.resolved)。

[MIT 许可证](LICENSE) · © 2026 ywang
