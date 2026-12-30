# Spotify · iOS 音乐客户端仿写

> 基于 **Objective-C** 和 **UIKit** 纯代码仿写的 Spotify 风格 iOS 音乐客户端，按功能模块分层组织，并配套本地服务端。

![Platform](https://img.shields.io/badge/Platform-iOS%2015.0%2B-2F5D46?style=flat-square)
![Language](https://img.shields.io/badge/Language-Objective--C-8C4A6A?style=flat-square)
![Deps](https://img.shields.io/badge/Deps-CocoaPods%20%7C%20XcodeGen-575046?style=flat-square)

---

## 运行方式

1. 确保本地已安装 **Xcode**、**CocoaPods** 与 **XcodeGen**（仅在修改目录结构时需要重新生成工程）。
2. 在项目根目录执行：
   ```bash
   xcodegen generate && pod install
   ```
3. 使用 Xcode 打开 **`Spotify.xcworkspace`**（请勿打开 `.xcodeproj`），选择 iOS 15+ 模拟器（如 `iPhone 16 Pro`），按 `Cmd + R` 运行。

## 主要依赖

- **Masonry**：纯代码 Auto Layout 布局
- **SDWebImage**：封面图片异步加载与缓存
- **YYModel**：JSON 转模型

## 目录概览

```text
Spotify/
├── Spotify/
│   ├── App/        # 应用入口、Tab 容器、悬浮迷你播放条与导航控制器
│   ├── Core/       # 主题样式、分类扩展与通用 UI 组件
│   ├── Models/     # 歌曲、专辑、歌单与歌手模型
│   ├── Data/       # 数据源接口、仓库封装与本地模拟数据
│   ├── Player/     # 播放控制与状态同步服务
│   └── Modules/    # Home、Search、Library、Detail、MiniPlayer、NowPlaying
└── Server/         # 配套本地服务端
```

---

<sub>by [@dyyxs-2007](https://github.com/dyyxs-2007)</sub>
