# ECUT Toolkit — iOS 最小参考源码（临时公开）

本仓库仅包含东华理工教务助手（ECUT Toolkit）**iOS 端纯文本源码与 `Info.plist`**（不含图片资源与 Xcode 用户状态缓存），用于供 Android 端进行功能对齐、导入导出格式核查及跨端同步协议联调。

## 关键对照文件索引

- **课程莫兰迪 10 色体系 & 邻近防撞色**：`ios/EcutToolkit/Theme/EcutTheme.swift`
- **课表导入导出（ICS/JSON/CSV/EventKit）& 时间节次工具**：`ios/EcutToolkit/Services/ScheduleAndExportUtils.swift`
- **周表网格、待办横幅 1 秒淡出、铃铛精确落点、边界切学期、课程详情 & 选色弹窗**：`ios/EcutToolkit/Views/ScheduleView.swift`
- **提醒事项编辑与相对时间展示**：`ios/EcutToolkit/Views/RemindersSheet.swift`
- **本地通知调度（含准点 fallback 与防竞态清理）**：`ios/EcutToolkit/Services/NotificationScheduler.swift`
- **数据模型（CourseEntity / CourseReminderEntity / AcademicProgressSnapshot 等）**：`ios/EcutToolkit/Models/EcutModels.swift`
- **核心状态、会话级网络切换、外部文件导入路由与自动登录控制**：`ios/EcutToolkit/ViewModels/EcutViewModel.swift`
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
