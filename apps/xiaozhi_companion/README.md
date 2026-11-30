# 小智伴侣 · 0006

Android 7.0（API 24）及以上的 Flutter 客户端。以已确认的 HTML 原型为交互基线，参考 TOM88812/xiaozhi-android-client 的连接与 Opus 处理方式；移除 Dify 等无关服务入口。

## 已实现

- 多智能体：官方 / 自定义服务，分别绑定形象；记住最近使用的智能体，已保存配置直接进入人物页。
- 官方设备配对：请求真实 OTA 服务返回的配对码，在 xiaozhi.me 控制台添加设备，检查激活后获取 WebSocket 配置；没有伪造绑定成功状态。
- 自定义连接：ws/wss 地址、设备 MAC 和可选 Token，服务端 hello 完成后才进入已连接状态。
- 形象库：通过 Android 系统文件选择器导入一个或多个 `.mavatar`，本地预览卡片，删除保护和持久绑定。
- 离线人物渲染：内置 mesh-avatar runtime，透明角色叠在应用背景上；无需 CDN 或本地 Studio 运行。
- 沉浸对话：轻触显示设置、麦克风和键盘图标，四秒收起；系统键盘对应全屏半透明输入层。
- Opus 16kHz / 单声道 / 60ms 上行，按服务端 hello 支持 8/12/16/24/48kHz 单声道下行。
- AudioRecord VOICE_COMMUNICATION，平台 AEC / NS；WebRTC VAD、300ms 预录、P90 1600 连续三帧/180ms 起句确认、1200 续句、900ms 静音收尾。
- 语音打断发送 abort 并清空播放；旧音频和旧播放响度事件不会继续驱动嘴型。嘴型依据 AudioTrack 播放进度的 PCM 响度，不用随机音量。
- 后台、音频焦点被抢、切换配置时停止录音/播放。麦克风权限拒绝或音频初始化失败，仍可文字对话。
- Token 由 Android Keystore 支持的安全存储保管；只申请网络、录音和修改音频设置权限，没有全盘文件访问权限。

## 构建与验证

本机已在项目 `.local/flutter`、`.local/android-sdk` 安装工具链，未安装 Android Studio 或额外浏览器。

```bash
# 从仓库根目录执行；FLUTTER_BIN / ANDROID_HOME 可指向已有工具链
./scripts/check-android.sh

# 使用已有 Chrome 检查离线形象页（需要本机 seed 或传入形象包）
node scripts/check-android-avatar.cjs /absolute/path/to/character.mavatar
```

默认构建输出：`build/app/outputs/flutter-apk/app-release.apk`，仅包含 ARM64。当前使用 Flutter 3.50.1 / Dart 3.14.0、JDK 21、compile/target SDK 36、NDK 28.2；依赖由 pubspec.lock 锁定。

上游 Opus Android 插件声明 API 19 / compile SDK 33，与当前 NDK 和 AndroidX 不兼容。项目的 `android/build.gradle.kts` 仅对该插件在 finalizeDsl 阶段对齐 min SDK 24 和 compile SDK 36，不修改全局 pub 缓存。file_picker 10.3 仍有 Flutter 的旧 Kotlin 插件提示；当前编译已兼容，后续升级 Flutter 时需复核。

## 形象素材

粉发角色耳环修正版作为本机私有 seed 放在 `assets/seed/default.mavatar`，首次运行自动导入形象库。此文件 Git 忽略；干净克隆不包含角色素材，可以在应用内自行导入。seed 不存在时也应能启动并进入配置。

角色映射和连接设置保存在应用支持目录；导入后不依赖原始文件选择器授权。卸载应用会移除这些本地资料；当前没有聊天记录云同步。

## 验证边界

Flutter analyze、协议/持久化/VAD/打断/生命周期/布局自动测试，以及离线 WebGL viewer 检查用于开发验证。配置页覆盖 320×320、480×480、390×844、1024×768；viewer 覆盖方屏、手机和平板。

本轮未接入用户真实服务端，没有 Android 设备实测。设备面板接口报 `HTTP request failed`，不能据此断言麦克风、回声消除、系统输入法遮挡、实际画面性能和扬声器打断在目标设备已经通过。

官方服务对 Android 自定义设备身份的实时接受策略尚未实测；若配置服务拒绝，会明确显示失败。AEC 如果硬件/系统未提供，客户端会提示并暂停播放期间的自动语音打断，保留点击打断；不会假装回声消除可用。电视人声等持续背景语音仍可能触发 VAD，需按目标设备实测调节。

第三方来源与许可证见 NOTICE 和 LICENSE。没有发布 Release、签名发行或推送远程 Git。

## 0004 修正：唤醒门控和形象加载

默认唤醒词“你好小智”，使用随包附带的 sherpa-onnx 中文 int8 离线模型，在独立 isolate 中检测。进入人物页后仅在本地等待唤醒；未唤醒的音频不发送给小智服务端。唤醒后 VAD 才划分对话起止，保留 AEC 与持续语音打断；30 秒无对话活动后回到待唤醒。也可点屏幕底部提示手动唤醒。系统麦克风指示灯在本地等待唤醒时仍会亮。

0003 的形象测试遗漏 App 的 CSP 安全策略，未发现 Blob JSON 被 connect-src 拦截；现已允许本地 Blob，并让回归测试直接读取 App 的实际 CSP。形象失败会显示具体错误，便于定位设备 WebGL 问题。说话时仍由 AudioTrack 实际播放响度驱动嘴型，打断立即清零。

离线模型已在本机对合成“你好小智”语音、静音以及官方模型的参考语音执行实际推理，不能代替真实设备上的远场识别率验收。模型约 4.8MB；新增多 ABI 原生推理库使通用 debug APK 较大。新版本覆盖安装保留配置。


## 0005 当前音频行为

人物页点击“声音设置”可调整系统媒体音量和收音 P90 门槛。实体音量键控制同一媒体音量。默认开句1600，连续3个60ms帧才开始；继续门槛1200，静音900ms提交；底噪更高时门槛自适应上调。从0006起声音设置暂停检测，显示最近 P90 及实际生效的门槛。历史段落中的120ms/700ms、260ms、2000/1400等旧参数由本段取代。

空闲断线后安静待唤醒，下一次唤醒或文字发送恢复连接，不循环重试。真正的对话中断线仍可见。具体实现与设备验证边界见 docs/android-0005-fix.md。

0005交付按架构拆分的Release优化构建（flutter build apk --release --split-per-abi）。ARM64约58.9MB、ARM32约48.2MB、x86_64约64.2MB；仍用本机原调试签名保持覆盖安装兼容，不是商店签名发行。Gradle固定使用pubspec的versionCode，避免切换拆分包后产生ABI版本号偏移。


## 0006 当前行为

主动断开和正常关闭不再显示“连接中断”，异常对话断线仍提示。内置粉发角色自动迁移到耳环修正版，不需重新绑定或导入；自定义素材不覆盖。人物待机动作保留，待机20fps/说话30fps；非人物页暂停检测，安静时暂停唤醒推理。声音设置中的P90为最近采样值。

从本版起只构建ARM64：脚本默认Release+android-arm64，Gradle也只打包arm64-v8a。本版未做真实电量消耗对比测试。详细原因、迁移与验证见 docs/android-0006-fix.md。
