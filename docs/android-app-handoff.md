# 安卓实现交付记录 · 0003

代码：apps/xiaozhi_companion。交互基线：prototypes/xiaozhi-avatar/prototype/interactive.html。

## 协议复用

TOM88812/xiaozhi-android-client / 30a0c804 是参考基线。保留 WebSocket 事件类型与请求格式，设备/客户端身份认证头，hello、listen/detect、listen/start/stop、abort 和原始二进制 Opus。实际 Opus 库沿用 opus_flutter 3.0.3 / opus_dart 3.0.1。原播放器改用受控的 Android AudioTrack，录音改用 VOICE_COMMUNICATION，以便接入回声消除和实际播放进度。

没有引入 Dify / MiniMax 页面。官方绑定独立参考 78/xiaozhi-esp32 的 OTA 设备接口；202 是等待，200 才激活，再查询配置获取有效 WebSocket 地址。未主动操作任何真实服务端设备绑定。

## 文件职责

- lib/services/xiaozhi_websocket_manager.dart：沿用上游接口的连接、握手和消息。
- lib/services/official_service.dart：官方 OTA 与激活。
- lib/services/app_store.dart：资料、形象包校验和安全密钥读写。
- lib/services/conversation_session.dart：对话、VAD 回合、打断、播放代次和生命周期。
- lib/services/audio_codec.dart：上游同款 Opus 编解码。
- android/.../CompanionAudio.kt：AEC/NS、WebRTC VAD、PCM 采集、播放队列、AudioTrack 进度。
- lib/services/avatar_server.dart / lib/widgets/avatar_view.dart：仅监听本机 loopback 的离线渲染桥。
- lib/screens/：人物、配置、形象库、智能体管理和文字输入层。

## 本轮验证

- Flutter analyze 无问题。
- 16 项测试：配置、持久身份与映射恢复、密钥不进入普通配置、导入路径检查、协议握手和二进制数据、官方激活等待/成功、VAD 起止/噪声门槛、四种比例布局、人物显隐和输入层、打断后旧音频/响度丢弃、延迟权限结果不重新开麦、音频失败仍能文字对话。
- 离线 viewer 使用实际粉发 0002 包验证加载、三种屏幕比例、声音参数驱动与释放，没有外部网络请求。
- Android 开发构建：见最终构建日志和应用 README；当前没有安装到设备或签名发布。

## 仍需设备验收

1. 导入 / 选择不同形象，创建两个不同智能体，重启后选中项与绑定一致。
2. 输入真实服务端地址、MAC、Token，完成一次文字和连续语音对话。
3. 手机、平板和实际方屏的系统输入法与导航栏；切后台、电话抢占、权限拒绝后恢复。
4. 开扬声器时验证 AEC 能力和听感；风扇、电视、敲击等背景音下测试误打断；确认无音头丢失或尾音提前切断。
5. 查看帧率/温度/延迟，再按目标设备调整 VAD 阈值和形象动作。

设备工具当前报 HTTP request failed；没有用 adb/外部工具绕过设备面板规则。未声称真实服务对话、官方账号配对或硬件回声测试已完成。
