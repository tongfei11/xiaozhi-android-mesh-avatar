# xiaozhi-android-mesh-avatar (小智伴侣 · 0024)

Android 7.0（API 24）及以上的 Flutter 客户端，参考 `TOM88812/xiaozhi-android-client` 的连接与 Opus 处理方式，提供沉浸式 Mesh 形象语音与文字对话体验。

## 功能概览

- **多智能体与连接**：支持官方设备配对（OTA 配对码激活）与自建 OTA / WebSocket 服务，保存前校验服务端 `hello` 握手。
- **形象库与离线渲染**：通过 Android 系统文件选择器导入 `.mavatar` 形象包，内置 mesh-avatar 运行时离线渲染，按设备性能分级并控制待机/说话帧率。
- **离线唤醒与语音交互**：内置 sherpa-onnx 中文 int8 离线唤醒词（“你好小智”）；Opus 16kHz / 单声道 / 60ms 上行与多采样率下行；AudioRecord `VOICE_COMMUNICATION`（平台 AEC / NS）与 WebRTC VAD。
- **嘴型与字幕同步**：嘴型由 AudioTrack 实际播放 PCM 响度驱动；底部两行字幕按实际播放进度分页展示。
- **安全存储**：Token 使用 Android Keystore 支持的安全存储，仅申请网络、录音与音频设置权限。

## 构建与测试

```bash
# 运行分析与测试
flutter pub get
flutter analyze
flutter test

# 构建 arm64-v8a 与 armeabi-v7a 分包 APK
flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64
```

构建产物位于 `build/app/outputs/flutter-apk/`：
- `app-arm64-v8a-release.apk`
- `app-armeabi-v7a-release.apk`

说明：上游 `opus_flutter_android` 插件声明较低 SDK 版本，`android/build.gradle.kts` 仅在 `finalizeDsl` 阶段对齐 minSdk 24 / compileSdk 36，不修改全局 pub 缓存。

## 形象素材与本地数据

应用默认内置 `mesh-avatar-studio` 官方示例形象 **Miko (qipao)**（© Yuki Shindo / AITuber OnAir，遵循 [Miko Character Usage Guidelines](https://miko.aituberonair.com/#terms)，本项目与 AITuber OnAir 无官方关联）。你也可以在应用内自由导入自定义 `.mavatar` 文件。角色映射与连接设置保存在应用支持目录，卸载应用时会一并清除。

## 许可证

第三方来源与许可证见 [NOTICE](NOTICE) 和 [LICENSE](LICENSE)。
