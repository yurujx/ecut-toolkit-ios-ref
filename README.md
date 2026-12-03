# ECUT Toolkit — iOS 最小参考源码（临时公开）

本仓库仅包含东华理工教务助手（ECUT Toolkit）**iOS 端纯文本源码与 `Info.plist`**（不含图片资源与 Xcode 用户状态缓存），用于供 Android 端进行功能对齐、导入导出格式核查及跨端同步协议联调。

## 关键对照文件索引

- **数据模型 & 设备标识（含 `syncId`、`updatedAtMillis`、`deletedAtMillis`、`DeviceIdentityStore`）**：`ios/EcutToolkit/Models/EcutModels.swift`
- **课程莫兰迪 10 色体系、Unicode NFC 规整 & `canonicalCourseKey`**：`ios/EcutToolkit/Theme/EcutTheme.swift`
- **课表导入导出（ICS/JSON/CSV/EventKit）、`VTIMEZONE`、`courseDedupeKey` & 清洗工具**：`ios/EcutToolkit/Services/ScheduleAndExportUtils.swift`
- **周表网格、待办横幅 1 秒淡出、铃铛精确落点、软删除与重复校验**：`ios/EcutToolkit/Views/ScheduleView.swift`
- **提醒事项编辑、软删除与相对时间展示**：`ios/EcutToolkit/Views/RemindersSheet.swift`
- **本地通知调度（基于 `syncId` 派生标识、准点 fallback 与防竞态清理）**：`ios/EcutToolkit/Services/NotificationScheduler.swift`
- **核心状态、存量 `syncId` 自动回填 & 60 天墓碑清理、外部导入去重、会话级切网**：`ios/EcutToolkit/ViewModels/EcutViewModel.swift`
- **aTrust WebVPN / 统一认证同页签代理与自动抓取引擎**：`ios/EcutToolkit/Services/JwglxtWebEngine.swift`
- **系统文件关联声明（`.ics` / `.json`）**：`ios/EcutToolkit/Info.plist` & `ios/EcutToolkit/EcutToolkitApp.swift`

## 收录文件清单（共 19 项）

- `ios/EcutToolkit/EcutToolkitApp.swift`
- `ios/EcutToolkit/Info.plist`
- `ios/EcutToolkit/Models/EcutModels.swift`
- `ios/EcutToolkit/Services/JwglxtWebEngine.swift`
- `ios/EcutToolkit/Services/NetworkAutoDetector.swift`
- `ios/EcutToolkit/Services/NotificationScheduler.swift`
- `ios/EcutToolkit/Services/ScheduleAndExportUtils.swift`
- `ios/EcutToolkit/Services/SecureCredentialStore.swift`
- `ios/EcutToolkit/Theme/EcutTheme.swift`
- `ios/EcutToolkit/ViewModels/EcutViewModel.swift`
- `ios/EcutToolkit/Views/AuthWebViewSheet.swift`
- `ios/EcutToolkit/Views/ContentView.swift`
- `ios/EcutToolkit/Views/EmptyClassroomView.swift`
- `ios/EcutToolkit/Views/GrabberView.swift`
- `ios/EcutToolkit/Views/GradeView.swift`
- `ios/EcutToolkit/Views/MoreView.swift`
- `ios/EcutToolkit/Views/PingjiaoView.swift`
- `ios/EcutToolkit/Views/RemindersSheet.swift`
- `ios/EcutToolkit/Views/ScheduleView.swift`
