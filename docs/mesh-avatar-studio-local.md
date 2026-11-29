# Mesh Avatar Studio 本地环境

- 地址：http://127.0.0.1:5173/
- 源码目录：`.local/mesh-avatar-studio`，上游 `shinshin86/mesh-avatar-studio`，当前检出 `fb823c0`。
- 默认载入 Miko 旗袍示例，浏览器界面已切中文。样例保持只读和原样；如需修改，在 Studio 提示时复制成自己的项目。
- 重启服务：在本项目目录执行 `sh scripts/start-mesh-avatar-studio.sh`。服务端口为 5173，仅本机访问。
- 自己的形象：准备正面透明 PNG，然后按该仓库 `docs/agent-guide.md` 生成项目，或者从示例复制后调整。工程文件保存在 Studio 的 `projects/` 中，导出 `.mavatar` 后供客户端使用。
- 已通过实际 runtime 从本地打包的 `work/miko-test.mavatar` 加载示例；验证了 `setSpeaking`、`setVoiceLevel` 和 `setExpression` 调用，编辑器嘴型测试可见开合。Canvas 像素读回同时存在透明与非透明像素，确认背景可独立合成。
- 上述是桌面 WebGL 验证，不等同于安卓 WebView 兼容性或真实小智音频同步已验证。
- Studio、原始示例、node_modules、测试 `.mavatar` 均保留在被忽略的 `.local/`，未加入原型仓库。示例 Miko 使用独立素材授权，说明见其 `samples/miko-qipao/MIKO_ASSET_TERMS.md`。

## 使用本机 Chrome

按用户要求停止额外 Chromium 下载。编辑器无需单独下载浏览器。CLI 渲染检查复用已安装 Chrome，适配器仅影响当前 Node 进程，不修改 Studio 或用户浏览器配置。

环境检查：`node --import ./scripts/mesh-avatar-use-chrome.mjs .local/mesh-avatar-studio/tools/doctor.mjs`。

姿态渲染：`node --import ./scripts/mesh-avatar-use-chrome.mjs .local/mesh-avatar-studio/tools/render-poses.mjs .local/mesh-avatar-studio/projects/<项目名>`。

`CHROME_PATH` 可指定其他已安装 Chrome 的执行文件。
