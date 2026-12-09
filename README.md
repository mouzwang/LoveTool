# 爱情工具箱（LoveTool）

使用 SwiftUI 与 SwiftData 构建的 iOS 生活工具，首页提供记账、回忆和改进自己。

## 功能

- 记账：多账本、资产账户、收支统计、交易录入与编辑、周期记账、退款与交易元数据。
- AI 记账：复用用户配置的模型，支持对话记账和截图快捷入口。
- 回忆：地图、地球、照片与编辑，回忆素材保存在本机。
- 改进自己：经验文本导入、本地检索、基于来源的对话与确认后保存复盘。
- 语音快捷指令和中号桌面组件：确认文字后提问，展示最近成功回答的精简建议。
- 导入与同步：随手记表格导入、幂等校验、导入撤回保护，以及局域网同步。

## 数据边界

原文、账务数据与完整对话保存在设备。在线 AI 功能在用户启用后向当前模型服务商发送必要内容；桌面组件只读取本地结果快照。

仓库只保存代码、通用说明与合成测试材料，不应记录个人账户清单、账本归属规则、余额、流水数量、生产数据库、备份或真实账单。个人的一次性数据操作不作为默认启动修复或通用迁移规则发布。

## 构建与测试

要求 Xcode、XcodeGen 与可用的 iOS 模拟器，最低支持 iOS 17。

```bash
xcodegen generate
xcodebuild -project LoveTool.xcodeproj -scheme LoveTool \
  -destination 'platform=iOS Simulator,name=iPhone 16' test
```

模拟器名称请使用本机实际已安装设备。测试使用合成数据；不读取开发者 Downloads 中的真实账单。实际真机 UI 验证限制记录在 [变更记录](docs/CHANGELOG.md)。

## 真机安装与自动续签

Personal Team 安装需在 Xcode 选择自己的团队，并配置主应用和小组件的共享容器权限。

`scripts/auto_resign.sh` 在描述文件临近到期且手机可达时构建、校验并覆盖安装，保留现有数据容器。手机不可达时等待后续检查；构建或安装失败会通知。

首次使用需先配置机器相关信息（团队 ID 与设备 UDID），该文件不会提交到仓库：

```bash
cp scripts/auto_resign.conf.example scripts/auto_resign.conf
# 编辑填入 TEAM_ID 与 DEVICE_ID
```

```bash
./scripts/install_auto_resign.sh --install
./scripts/install_auto_resign.sh --status
./scripts/auto_resign.sh --force
```

续签依赖已登录的 Xcode Apple Account、已配对的设备及可用的 Mac。项目结构见 [架构说明](docs/ARCHITECTURE.md)。
