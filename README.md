<p align="center">
  <img src="assets/icon.png" alt="小智绘声" width="96" />
</p>

<h1 align="center">小智绘声</h1>

<p align="center">
  <code>xiaozhi-android-mesh-avatar</code> · Android 7.0（API 24）及以上的小智沉浸式 Mesh 形象对话客户端（Flutter）
</p>

<p align="center">
  <img src="assets/demo.gif" alt="小智绘声 演示" width="320" />
</p>

## 主要特性

- **多智能体管理**：支持官方服务设备配对与自建 OTA / WebSocket 服务连接，各智能体独立绑定形象与配置。
- **离线 Mesh 形象渲染**：内置 mesh-avatar 运行时，默认附带官方示例形象 **Miko (qipao)**，并支持在应用内自由导入自定义 `.mavatar` 形象包，本地离线渲染并按设备性能自动分级。
- **实时语音对话与嘴型同步**：Opus 语音收发、平台 AEC/NS、WebRTC VAD 端点检测、离线唤醒词（“你好小智”），嘴型由实际音频播放响度驱动。
- **播放进度驱动字幕**：底部半透明两行字幕，按 AudioTrack 实际播放位置同步展示当前句。
- **安全与权限最小化**：Token 存于 Android Keystore 安全存储，仅申请网络与录音相关权限。

## 安装

从 GitHub [Releases](https://github.com/tongfei11/xiaozhi-android-mesh-avatar/releases) 下载对应架构的 Android 安装包：

- `arm64-v8a`：绝大多数现代 64 位 Android 设备（推荐）
- `armeabi-v7a`：旧款 32 位 ARM Android 设备

## 本地构建

客户端源码位于 `apps/xiaozhi_companion`：

```bash
cd apps/xiaozhi_companion
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64
```

详细说明见 [apps/xiaozhi_companion/README.md](apps/xiaozhi_companion/README.md)。

## 致谢与许可证

- 默认示例形象 **Miko (qipao)** 来自 [mesh-avatar-studio](https://github.com/shinshin86/mesh-avatar-studio)，© Yuki Shindo (AITuber OnAir)，遵循 [Miko Character Usage Guidelines](https://miko.aituberonair.com/#terms)。本项目与 AITuber OnAir 无官方关联。
- 第三方来源与完整许可证见 [apps/xiaozhi_companion/LICENSE](apps/xiaozhi_companion/LICENSE) 与 [apps/xiaozhi_companion/NOTICE](apps/xiaozhi_companion/NOTICE)。
