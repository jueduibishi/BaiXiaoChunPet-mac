# 白小纯桌宠 · macOS 版

> 本项目是从[https://github.com/PEIDACHUI/baixiaochun-pet](https://github.com/PEIDACHUI/baixiaochun-pet) 的window版本修改来的。原版只支持window，所以改了壳子支持macOS，增删了几段语音。

<p>
  <a href="https://github.com/jueduibishi/BaiXiaoChunPet-mac/releases/latest/download/BaiXiaoChunPet-1.0.0.dmg">
    <img src="https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-DMG-2ea44f?style=for-the-badge&logo=apple&logoColor=white" alt="下载 DMG" height="28">
  </a>
  <a href="https://github.com/jueduibishi/BaiXiaoChunPet-mac/releases/latest/download/BaiXiaoChunPet-1.0.0-source.zip">
    <img src="https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-%E6%BA%90%E7%A0%81-555?style=for-the-badge&logo=github&logoColor=white" alt="下载源码" height="28">
  </a>
  <a href="https://github.com/jueduibishi/BaiXiaoChunPet-mac/releases">
    <img src="https://img.shields.io/github/v/release/jueduibishi/BaiXiaoChunPet-mac?label=version&style=for-the-badge" alt="版本">
  </a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/arch-arm64%20%7C%20x86__64-informational?style=for-the-badge" alt="架构">
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/license-%E9%9D%9E%E5%95%86%E4%B8%9A%E4%BD%BF%E7%94%A8-red?style=for-the-badge" alt="许可：非商业使用">
  </a>
</p>

> **使用限制**：本项目仅供个人学习与非商业使用，**禁止任何形式的商业销售或收费分发**。完整条款见 [LICENSE](LICENSE)，其他说明见文末[免责声明](#免责声明)。

一只住在桌面上的白小纯：坐在等距视角的键盘前，你敲键盘他会跟着打字，鼠标悬停会说话，按住脑袋能摸头，用不到的透明区域鼠标可以正常点穿。

Windows 版的渲染层（角色立绘、键盘鼠标、气泡、语音）原样复用，**只重写了原生外壳**：WPF + WebView2 → Swift + WKWebView。

<p>
  <img src="docs/preview-idle.png" width="47%" alt="待机状态，气泡显示台词">
  <img src="docs/preview-happy.png" width="47%" alt="开心表情">
</p>

## 特性

- **不抢焦点**：`NSPanel` 无边框透明窗口，浮在所有空间之上，点它不会把当前 app 切走
- **智能穿透**：鼠标在角色以外的透明区域时窗口自动不接收点击，桌面图标照常能点（Windows 版整块画布都会挡住）
- **键鼠联动**：敲键盘时他跟着打字、点鼠标也有反应，全局监听只读不拦截
- **悬停语音**：光标经过角色自动念台词，6 条语音轮播，可关
- **多档缩放**：30% / 50% / 80% / 90% / 100% / 110% / 120% / 150%，默认 50%，Retina 下按 2× 像素渲染
- **锁屏自愈**：锁屏或长时间挂机后 WebKit 可能把渲染循环挂住，内置心跳监测会自动恢复，不用手动重载
- **菜单栏常驻**：隐藏、置顶、穿透、联动、语音、摸鱼模式、缩放、静音 `⌘Y`、重载皮肤 `⌘R`
- **全局快捷键**：`⌘Y` 静音、`⌘R` 重载皮肤，任何 app 在前台都能按，不用先点桌宠
- **登录时启动**：菜单里一键开关
- 通用二进制（Apple 芯片 + Intel）、无 Dock 图标、无第三方依赖

## 安装

**下载安装包**：[Releases](https://github.com/jueduibishi/BaiXiaoChunPet-mac/releases/latest) 里有 DMG，双击挂载后把「白小纯桌宠」拖进「应用程序」即可。

也可以直接拖 `白小纯桌宠.app` 进「应用程序」。启动后没有 Dock 图标，菜单栏右侧会出现头像图标，点它打开菜单。

> 目前是本地自签名（未公证）。如果 macOS 提示「无法验证开发者」，去 **系统设置 → 隐私与安全性** 拉到底点「仍要打开」即可，只需一次。

**自己编译**：

```bash
cd BaiXiaoChunPet-mac
./build.sh          # 产物是同目录的 白小纯桌宠.app
```

需要 Xcode 或 Command Line Tools（提供 `swiftc`），不依赖 CocoaPods / SwiftPM。

## 首次运行：授权键鼠联动

macOS 不允许 app 随意监听键盘，需要一项授权（**系统设置 → 隐私与安全性 →「输入监控」**）：

| 项目 | 用途 | 缺了会怎样 |
| --- | --- | --- |
| 输入监控 | 键盘敲击、鼠标点击、滚轮 | 角色渲染、点击、拖拽、悬停语音都正常，只是键鼠动作不同步给桌宠 |

app 首次启动会自动申请，并在列表里登记自己。若列表里没有，点面板下方 `+` 手动添加 `应用程序/白小纯桌宠.app`。授权后每 2 秒自检一次，自动生效，不用重启。

## 和 Windows 版的对应关系

| 能力 | Windows 版 | macOS 版 |
| --- | --- | --- |
| 角色渲染、表情、键盘鼠标动画 | WebView2 | WKWebView（同一份 `web/` + `skins/`） |
| 透明无边框窗口 | WPF 分层窗口 | `NSPanel` + 透明 WKWebView |
| 全局键鼠钩子 | 低级钩子 `SetWindowsHookEx` | `CGEventTap`（`.listenOnly`，只旁听不改事件） |
| 单击说话 / 拖动搬家 / 按住脑袋摸头 | 前端 JS | 完全一致 |
| 悬停说话 | 宿主轮询光标 | 宿主 20Hz 轮询 `NSEvent.mouseLocation` |
| 托盘菜单 | 系统托盘 | 菜单栏状态项 |
| 数据目录 | `%LOCALAPPDATA%\BaiXiaoChun-Pet1.0\` | `~/Library/Application Support/BaiXiaoChun-Pet1.0/` |

macOS 版额外多了三样：智能穿透、多档缩放（默认 50%）、登录时启动。

## 操作

- **角色身上**：单击 = 说话，拖动 = 搬家，按住脑袋 220ms = 摸头，右键 = 菜单
- **全局快捷键**：`⌘Y` 静音开关、`⌘R` 重载皮肤（需「输入监控」授权；任意 app 在前台都生效）
- **摸鱼模式**（菜单里切换，位置在「窗口置顶」下面）：开启时弹一张零食贴图和「摸鱼中……」气泡，并暂停正常悬停语音；摸鱼状态下鼠标移到角色身上会轮着说几句摸鱼话、冒零食贴图、表情变开心。关掉后恢复原样
- **菜单**：隐藏/显示、窗口置顶、点击穿透、智能穿透、键鼠联动、悬停语音、摸鱼模式、换装/皮肤、缩放、静音、重载皮肤、打开设置文件夹、登录时启动、退出

## 项目结构

```
BaiXiaoChunPet-mac/
├─ Sources/                  Swift 宿主（约 1750 行）
│  ├─ main.swift             入口，含 --snapshot 离屏渲染模式
│  ├─ App.swift              窗口、菜单、拖拽、光标轮询、消息桥、锁屏自愈、全局快捷键
│  ├─ WebHost.swift          pet:// 资源协议 + JS 桥注入（伪装 window.petHost）
│  ├─ GlobalInput.swift      CGEventTap 全局键鼠监听 + keyCode 映射表 + 权限检测
│  ├─ Snapshot.swift         离屏渲染截图 / --selftest 自检
│  └─ Support.swift          设置、皮肤清单、日志
├─ Resources/
│  ├─ web/                   前端渲染层（与原工程一致，仅补了 PingFang SC 字体回落）
│  ├─ skins/baixiaochun/     8 帧表情 + 6 条语音 + stickers/ 零食贴图 + manifest.json
│  └─ icon-1024.png          图标源图（打包时转 icns）
├─ docs/                     README 展示图
├─ Info.plist
├─ build.sh                  构建 + 签名
├─ 公证分发.sh                有开发者证书时一键公证装订
└─ 安装到应用程序.command
```

`pet://` 是自定义 URL scheme，把 `Resources/` 当站点根加载 `index.html`——这样 ES module、`fetch`、`<audio>` 都能正常工作，又不需要开本地 HTTP 端口。

## 构建与分发

`./build.sh` 的签名策略自动识别：

- 钥匙串里**没有** `Developer ID Application` 证书 → ad-hoc 自签名。只能本机用，而且签名与二进制绑定，**重新编译后系统会当成新 app，「输入监控」需要重勾一次**
- 钥匙串里**有** `Developer ID Application` 证书 → 自动改用强化运行时 + 时间戳签名，接着跑 `./公证分发.sh` 完成公证与装订，产物任何人双击即装

只编一种架构可设 `ARCHS=arm64 ./build.sh`，默认 `arm64 x86_64` 通用版。

## 已知限制

- 键鼠联动依赖「输入监控」授权，macOS 大版本升级后若失效，把开关关掉再打开
- 全局快捷键只旁听、不吞掉按键，所以 `⌘Y` / `⌘R` 前台 app 同样会收到（`⌘Y` 在不少 app 里是「重做」，介意的话可以改成别的组合）
- 悬停语音靠 20Hz 轮询光标，和窗口内真实鼠标移动约有 50ms 延迟，听感上无差别

## 致谢

- 原作者 **PEIDACHUI**，原始 Windows 版项目：[PEIDACHUI/baixiaochun-pet](https://github.com/PEIDACHUI/baixiaochun-pet)。角色形象、立绘、语音与网页渲染层均来自该项目，本仓库只重写了 macOS 原生外壳并按需增删了语音
- 「白小纯」相关形象版权归原权利方所有，本项目为非官方移植，仅供个人学习与自用

## 免责声明

本项目是个人兴趣驱动的**非官方移植**。原作者为 **PEIDACHUI**，原始 Windows 版项目地址：

```
https://github.com/PEIDACHUI/baixiaochun-pet
```

本项目与原作者 PEIDACHUI、与「白小纯」相关 IP 权利人之间均无隶属、合作或授权代理关系，也未获得其背书。**代码与文档的使用条款以仓库根目录的 [LICENSE](LICENSE) 为准**（非商业使用许可），以下为要点摘要。

- **禁止商业使用**：不得将本项目（含源码、安装包、DMG）用于任何商业或收费行为，包括但不限于出售、付费下载、捆绑销售、付费社群或知识付费内容、预装在收费硬件中、以本项目承接有偿开发或作为收费服务的一部分。
- **可免费分享**：欢迎自由下载、自行编译、修改自用，也欢迎免费转发本仓库链接；但不得以任何形式对分发本身收费。
- **素材版权归属**：角色形象、立绘、语音等素材版权归原权利方及原 Windows 版作者所有，本仓库不主张任何权利，仅为移植需要在本地引用。若权利人认为使用不当，告知后将立即移除相关素材。
- **无担保**：软件按「现状」提供，不保证无缺陷，也不保证适用于任何特定用途；因使用或无法使用本软件产生的任何直接或间接损失，作者不承担责任。
- **来源与安全**：App 未经 Apple 公证（ad-hoc 签名），首次打开需「仍要打开」；请只从本仓库的 Releases 下载，不建议使用来源不明的二次打包版本。

如需商业使用，请先联系本项目作者取得书面许可，并自行取得原作者 PEIDACHUI 及「白小纯」相关 IP 权利人的授权。
