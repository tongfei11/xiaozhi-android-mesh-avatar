# 小智人物对话原型 0002

打开 `prototypes/xiaozhi-avatar/prototype/interactive.html` 即可独立体验，所有样式和脚本均已包含在文件中，不依赖网络。

正式结构化交付入口为 `prototypes/xiaozhi-avatar/prototype.html`；附产品批注和可恢复场景。加 `?scene=library&collapsed=1&product-only=1` 可直接打开形象库纯产品视图。

## 交互

- 顶部切换手机 9:16、方屏 1:1、平板 4:3。
- 轻触人物区域显示操作入口，四秒无操作后收起（时长为设计提案）。
- 键盘入口打开全屏半透明文字对话层；支持实际电脑键盘和示意屏幕键盘，发送后显示模拟回复。
- 设置中添加、编辑、切换智能体。配置增加官方 / 自定义服务；官方显示设备码，到官网目标智能体添加设备，自定义保留地址、MAC、Token。配置中从形象预览卡片库选择形象，保存后生效。
- 导入多个 `.mavatar` 文件演示新增卡片。实际模型解析与渲染待实现，导入卡片明确标注示意。
- 浏览器本地保存智能体配置、最近智能体、形象卡片与绑定关系；文件原文和真实密钥不保存。
- “体验首次配置”用于预览初次使用流程，不清空原有演示数据。

## 官方流程与透明背景

- `.mavatar` 支持透明背景，形象卡片用棋盘底表示透明；聊天页渐变属于 App 展示层，不是形象自带。
- 官方模式获取演示设备码；用户在官网输入设备码，原型外侧可模拟绑定完成或过期。检查绑定不会直接假定成功；保存须等待绑定成功。自定义模式不受该流程影响。
- 来源：https://docs.xiaozhi.me/zh/getting-started/wifi-and-binding.html 和 https://github.com/78/xiaozhi-esp32/blob/main/docs/ota_zh.md 。这里只确认公开协议，未验证真实安卓接入官方服务。

官方 / 自定义改成单行紧凑选择；高度不超过 600px 时配置采用短屏布局，名称与形象并排，保存按钮固定在底部。

## 边界

人物为原创 SVG 示意形象，非最终角色设计。当前没有连接真实服务、录音、VAD/AEC 或真实语音打断。VAD、AEC 和环境音误触发控制是正式实现的必需项，需后续目标设备验证。系统键盘是布局示意，正式客户端调用系统输入法。

## 验证

`npm test` 已通过：沉浸入口、文字输入层、消息发送、配置草稿保留、绑定保存及刷新恢复、多智能体切换、导入卡片、首次配置、场景恢复；360/390/728 宽度下各三种屏幕比例共九种布局均无水平溢出；浏览器无脚本异常。另检查了四秒自动收起行为，以及官方绑定等待、过期重试、成功保存和刷新恢复。截图位于原型目录的 `screenshots/`。

本机 `product-prototype-studio` 的 pack resolver 缺失 `ui-pack-maintain` 依赖，改为直接读取现有 admin-desktop foundation 和 button/input 的最小材料；未安装或修改技能。Client Runtime 的四个文件保留原版。

重新生成独立预览：`npm run build:preview`。
测试依赖：`npm install`；测试默认使用 macOS Chrome，可用 `CHROME_PATH` 指定浏览器；否则使用 Playwright Chromium。
