# Set up Health Sync

[English](#en) · [简体中文](#zh) · [README](../README.md)

<a id="en"></a>

## Build for your own iPhone

This guide uses an existing Apple Development identity and an iOS development profile for one iPhone. Start with [the simulator test](../README.md#try-it-on-a-mac) if you only want to explore the code. The app targets iOS 18 and later. The project was tested using Xcode 27.3, XcodeGen 2.46 and the iOS 27.3 simulator.

### 1. Match the app and device

1. Pair the iPhone with Xcode, enable Developer Mode and unlock it. Run `xcrun devicectl list devices`. For the chosen phone, use `xcrun devicectl device info details --device YOUR_DEVICE_IDENTIFIER` to find its hardware UDID and product type. Keep the output local.
2. In [Apple Developer](https://developer.apple.com/account/resources/identifiers/list), use an explicit bundle ID you control and enable **HealthKit**. Register the iPhone.
3. Create an [iOS App Development profile](https://developer.apple.com/help/account/provisioning-profiles/create-a-development-provisioning-profile/) for that ID, selecting only your existing development certificate and the one registered iPhone. Install it in Xcode. The helper looks in `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`. Keep signing set to **Manual**.

### 2. Create the Google client

Use [Google Auth Platform personal mode](https://console.cloud.google.com/auth/overview/personal) for an app that only the creating Google account will use. Select **iOS** and enter precisely the same bundle ID. Enable the [Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com) in that project. Use only `https://www.googleapis.com/auth/drive.file` for Drive data access.

Personal mode binds authorization to the creator. Google describes its limits in the [setup guide](https://support.google.com/cloud/answer/15544987?hl=en). Keep the same OAuth project for future builds so the app can find its existing files. This app uses an iOS client ID and needs no client secret.

### 3. Set local values

Run from the repository root. The commands preserve existing configuration files.

```sh
cp -n Config/local.xcconfig.example Config/local.xcconfig
cp -n Config/device.env.example Config/device.env
```

Fill in [the build settings](../Config/local.xcconfig.example) as plain values, without quotes.

| Setting | Value |
| --- | --- |
| `DEVELOPMENT_TEAM` | Your Apple development team ID |
| `HEALTH_BUNDLE_ID` | The explicit ID shared by Apple and Google |
| `HEALTH_PROFILE` | The development profile's display name |
| `GOOGLE_CLIENT_ID` | The iOS OAuth client ID |
| `GOOGLE_REVERSED_CLIENT_ID` | The client ID with the dot-separated components in reverse order |
| `DRIVE_OWNER_HASH` | Lowercase SHA-256 hex of your lowercase Google account email |

Generate the hash locally using your Google account's primary email. The prompt hides the address and keeps it out of shell history. The hash helps prevent using an unintended account. It is embedded in the built app and is not a password.

```sh
python3 -c 'import getpass,hashlib; print(hashlib.sha256(getpass.getpass("Google email ").strip().lower().encode()).hexdigest())'
```

Set `DEVICE_ID` to the phone's hardware UDID and `DEVICE_PRODUCT_TYPE` to the product type in [device.env](../Config/device.env.example). The template values deliberately fail device validation. Keep both local files out of Git.

### 4. Verify, install and sync

```sh
python3 -B scripts/device.py --check
python3 -B scripts/device.py --build
python3 -B scripts/device.py --install --reuse --launch
python3 -B scripts/device.py --status
```

The helper checks the certificate, team, device, HealthKit entitlement, OAuth callback, owner hash, background identifier and App Intent metadata. It does not request new certificates or uninstall the app. Use `--reuse` only for the build you just verified. Omit it to rebuild. Let any active sync finish or pause before updating.

Open **Connect and sync a year**, select your Health categories and sign in with the configured Google account. Check **My Drive → HealthExport** for the first seven dates. Leave the app open to finish the year. When the queue reaches zero, compare the summary and raw timestamps for one date. Run **Sync now** again to verify that the same files receive new revisions.

### Troubleshooting

| Symptom | Check |
| --- | --- |
| A metric has no data | Check Settings → Apps → Health Sync → Health. [HealthKit protects read authorization](https://developer.apple.com/documentation/healthkit/hkhealthstore/authorizationstatus%28for%3A%29). A missing sample alone cannot tell you whether a category was denied. |
| Sign-in will not complete | Compare the app bundle ID, Google iOS client, reversed ID and owner hash. Check Drive API enablement in the same Cloud project. |
| Import stopped partway | Unlock the iPhone and return to the app. A date stays queued until both files pass verification. |
| Background refresh is not scheduled | Check Background App Refresh and Low Power Mode. iOS decides when an eligible task runs. You can also run **Sync Health Data** from Shortcuts. |
| Upload stopped on a shared, moved or duplicate path | Inspect ownership, parents and sharing in My Drive before retrying. Keep your originals and resolve any name conflict yourself. |
| No matching profile | Check the exact team, explicit App ID, single device, certificate private key and expiration dates. The helper will not switch teams or create a certificate. |

<a id="zh"></a>

## 在自己的 iPhone 上运行

建议先按[中文首页](../README.zh-CN.md)运行模拟器测试。真机流程使用现有的 Apple Development 证书，配合只包含一部 iPhone 的开发描述文件。支持 iOS 18 及以上。实测工具为 Xcode 27.3、XcodeGen 2.46 和 iOS 27.3 模拟器。

### 一、核对手机和手动签名

1. 用 Xcode 配对手机，开启开发者模式并解锁。通过 `xcrun devicectl list devices` 找到目标设备，再用 `xcrun devicectl device info details --device YOUR_DEVICE_IDENTIFIER` 核对硬件 UDID 与产品型号。请勿公开这些输出。
2. 在 [Apple Developer](https://developer.apple.com/account/resources/identifiers/list) 登记你自己的精确 Bundle ID，启用 HealthKit，并注册手机。
3. 为这个标识创建 [iOS App Development 描述文件](https://developer.apple.com/help/account/provisioning-profiles/create-a-development-provisioning-profile/)，仅选一张已有开发证书和目标手机。安装到 Xcode，保持手动签名。脚本从 `~/Library/Developer/Xcode/UserData/Provisioning Profiles/` 匹配描述文件。

### 二、配置 Google

在 [Google 个人模式](https://console.cloud.google.com/auth/overview/personal)创建 iOS 客户端，填写完全一致的 Bundle ID。在同一个项目启用 [Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com)，云端硬盘数据范围只选 `https://www.googleapis.com/auth/drive.file`。个人模式仅允许最初创建者授权。详情见 [Google 说明](https://support.google.com/cloud/answer/15544987?hl=en)。应用无需客户端密钥，升级时保持原 OAuth 项目以便识别原文件。

### 三、填写私有配置

在仓库根目录运行以下命令。已有配置会保留。

```sh
cp -n Config/local.xcconfig.example Config/local.xcconfig
cp -n Config/device.env.example Config/device.env
```

在 `Config/local.xcconfig` 中填入团队 ID、Bundle ID、描述文件显示名称、Google iOS 客户端 ID 和按点分段倒序的客户端 ID。不要加引号。用下面的命令计算 Google 主邮箱的小写 SHA-256 摘要，将结果填入 `DRIVE_OWNER_HASH`。该值用于减少选错账号的风险，构建后会包含在应用里。

```sh
python3 -c 'import getpass,hashlib; print(hashlib.sha256(getpass.getpass("Google email ").strip().lower().encode()).hexdigest())'
```

在 `Config/device.env` 里把硬件 UDID 填入 `DEVICE_ID`，把产品型号填入 `DEVICE_PRODUCT_TYPE`。不要提交这两个私有配置文件。

### 四、构建并验证

```sh
python3 -B scripts/device.py --check
python3 -B scripts/device.py --build
python3 -B scripts/device.py --install --reuse --launch
python3 -B scripts/device.py --status
```

脚本会核对现有证书、团队、设备、实际签名权限、登录回调和后台配置。不会申请新证书或卸载应用。`--reuse` 仅用于刚构建过且核验通过的包。代码有变化时去掉它。更新前先等同步完成或主动暂停。

点「连接并同步近一年」，选择健康项目，用配置对应的 Google 账号登录。检查云端硬盘的 `HealthExport` 里是否有最近七天的文件。保持应用在前台，直至待同步天数为零。抽查同日两份文件的生成时间，再点「立即同步」核对是否原位更新。

### 常见问题

- **读不到记录**。在「设置 → App → Health Sync → 健康」检查读取权限。应用只能显示有样本的类型，无法据此判定某项授权被拒。
- **无法登录**。核对 Bundle ID、客户端 ID、回调、邮箱摘要和 Drive API 所属项目。
- **同步中断**。解锁手机并回到应用，未完成日期会保留。系统后台刷新受 iOS 调度影响，也可在快捷指令中运行「同步健康数据」。
- **目录冲突**。先检查目标的共享状态、所属账号和重名项。应用不会帮你删除云端文件。
- **找不到签名**。核对团队、精确 App ID、手机、证书私钥和有效期，确保描述文件只包含指定证书与手机。
