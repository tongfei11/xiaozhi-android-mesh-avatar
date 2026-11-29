# 安卓小智伴侣实现计划

沿用已确认的原型交互，目标为 Android 手机、平板、方屏。应用暂名“小智伴侣”。

## 上游复用

参考 TOM88812/xiaozhi-android-client，基线 30a0c80446a3a88772945244739c0e69b79c647c（Apache-2.0）。复用 WebSocket 管理器的事件接口、认证头、hello、listen/detect、二进制 Opus 流程及 opus_dart 编解码方式。修复上游连接完成前即报告成功、明文 Token 日志、手动断开后重连等问题。原应用的 Dify、MiniMax、发现页不引入新入口。

## 实现顺序

1. Flutter Android 工程、持久化多智能体配置和密钥、官方 OTA 激活/自定义 WebSocket、协议测试。
2. 离线打包 Mesh Avatar runtime，SAF 导入多个 .mavatar、卡片库、绑定记忆；沉浸人物页和全屏半透明系统输入法对话层；短屏滚动和固定保存按钮。
3. Android 原生 AudioRecord/AudioTrack，通过 Flutter 通道接入 Opus。VOICE_COMMUNICATION + 系统 AcousticEchoCanceler + NoiseSuppressor，WebRTC VAD，预录缓冲、持续语音确认、静音收尾；打断立即清空音频并发送 abort，形象嘴型由实际播放进度驱动。
4. 配置恢复/校验、协议交互、VAD 状态、方屏布局测试；Flutter analyze、test、Android 编译。每次代码增量版本 +1 并 Git commit。

## 约束与验收

- 首次进入配置；保存有效配置后重启直接人物页。切换智能体同步形象，删除形象不可留下失效绑定。
- 官方模式设备显示服务返回的配对码，用户去 xiaozhi.me 绑定；不假定绑定成功、不伪造配对码；返回有效 WebSocket 配置后才能保存。需要服务支持该客户端设备身份。
- 自定义模式校验 ws/wss 地址、MAC，可选 Token。连接成功以服务端 hello 为准；错误可见、支持重试；切换/后台/销毁关闭旧连接与麦克风。
- AEC 能力需要设备实测；不可用时明确提示，并关闭播放期间自动打断，保留手动打断。环境音门槛结合 WebRTC VAD 与持续时间，不用单纯音量阈值代替 VAD。
- 不内嵌服务凭据或生产地址；测试服务器使用 loopback。Token 加密存储，网络异常不得输出敏感头。
- 角色私有素材保留在本机，构建时可从已完成的 0002 形象加载；Git 只保存程序和第三方 runtime/许可证。
- 当前机器未检测到 Flutter/Android SDK，安装到 .local，已有 JDK21；设备面板工具连接失败，若仍不可用，实际硬件音频/性能不标为通过。
- Android 编译用于开发验证，未授权签名发行、商店发布、远程 Git 推送。
