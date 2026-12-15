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
</p>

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
- **菜单栏常驻**：隐藏、置顶、穿透、联动、语音、摸鱼模式、缩放、静音 `M`、重载 `R`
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

macOS 不允许 app 随意监听键盘，需要两项授权（都在 **系统设置 → 隐私与安全性**）：

| 项目 | 用途 | 缺了会怎样 |
| --- | --- | --- |
| 输入监控 | 键盘敲击 | 角色、点击、拖拽、悬停语音都正常，只是不会跟着你打字变表情 |
| 辅助功能 | 全局鼠标点击 | 点鼠标时没有反应，其余正常 |

app 首次启动会自动申请，并在列表里登记自己。若列表里没有，点面板下方 `+` 手动添加 `应用程序/白小纯桌宠.app`。授权后每 2 秒自检一次，自动生效，不用重启。

## 和 Windows 版的对应关系

| 能力 | Windows 版 | macOS 版 |
| --- | --- | --- |
| 角色渲染、表情、键盘鼠标动画 | WebView2 | WKWebView（同一份 `web/` + `skins/`） |
| 透明无边框窗口 | WPF 分层窗口 | `NSPanel` + 透明 WKWebView |
| 全局键鼠钩子 | 低级钩子 `SetWindowsHookEx` | `NSEvent` 全局监听 |
| 单击说话 / 拖动搬家 / 按住脑袋摸头 | 前端 JS | 完全一致 |
| 悬停说话 | 宿主轮询光标 | 宿主 20Hz 轮询 `NSEvent.mouseLocation` |
| 托盘菜单 | 系统托盘 | 菜单栏状态项 |
| 数据目录 | `%LOCALAPPDATA%\BaiXiaoChun-Pet1.0\` | `~/Library/Application Support/BaiXiaoChun-Pet1.0/` |

macOS 版额外多了三样：智能穿透、多档缩放（默认 50%）、登录时启动。

## 操作

- **角色身上**：单击 = 说话，拖动 = 搬家，按住脑袋 220ms = 摸头，右键 = 菜单
- **快捷键**：`M` 静音、`R` 重载皮肤（需键鼠联动权限）
- **菜单**：隐藏/显示、窗口置顶、点击穿透、智能穿透、键鼠联动、悬停语音、摸鱼模式、换装/皮肤、缩放、静音、重载皮肤、打开设置文件夹、登录时启动、退出

## 项目结构

```
BaiXiaoChunPet-mac/
├─ Sources/                  Swift 宿主（约 1400 行）
│  ├─ main.swift             入口，含 --snapshot 离屏渲染模式
│  ├─ App.swift              窗口、菜单、拖拽、光标轮询、消息桥、锁屏自愈
│  ├─ WebHost.swift          pet:// 资源协议 + JS 桥注入（伪装 window.petHost）
│  ├─ GlobalInput.swift      全局键鼠监听 + keyCode 映射表
│  ├─ Snapshot.swift         离屏渲染截图 / --selftest 自检
│  └─ Support.swift          设置、皮肤清单、日志
├─ Resources/
│  ├─ web/                   前端渲染层（与原工程一致，仅补了 PingFang SC 字体回落）
│  ├─ skins/baixiaochun/     8 帧表情 + 6 条语音 + manifest.json
│  └─ icon-1024.png          图标源图（打包时转 icns）
├─ docs/                     README 展示图
├─ Info.plist
├─ build.sh                  构建 + 签名
├─ 公证分发.sh                有开发者证书时一键公证装订
└─ 安装到应用程序.command
```

`pet://` 是自定义 URL scheme，把 `Resources/` 当站点根加载 `index.html`——这样 ES module、`fetch`、`<audio>` 都能正常工作，又不需要开本地 HTTP 端口。

## 改素材 / 加语音

和原工程一样改 `Resources/skins/baixiaochun/`：

- 表情帧：`idle / blink / happy / type / shy / silly / wow / cool` 八张 PNG
- 语音：`voice/*.mp3`，在 `manifest.json` 的 `voiceLoop.items` 里登记 `file`、`text`（气泡台词）、`state`（播这条时切哪个表情）
- 改完重新打包并重启 app，WebView 不热重载

```json
{
  "file": "voice/02.mp3",
  "text": "风回应我了",
  "state": "silly"
}
```

注意别在 JSON 里留尾逗号，解析失败会导致整条语音列表不生效。

## 排查

窗口是透明的，系统截图工具抓不到内容（Windows 版同样如此），所以内置了离屏渲染：

```bash
# 直接把某套皮肤、某个表情画出来存 PNG
白小纯桌宠.app/Contents/MacOS/BaiXiaoChunPet --snapshot /tmp/pet.png --expression happy --bubble "测试气泡"

# 跑一遍点击/拖拽链路自检
白小纯桌宠.app/Contents/MacOS/BaiXiaoChunPet --selftest
```

运行日志在 `~/Library/Application Support/BaiXiaoChun-Pet1.0/log.txt`，记录启动、权限状态、点击、拖拽、锁屏自愈事件和页面 console 输出。出问题先看它。

## 构建与分发

`./build.sh` 的签名策略自动识别：

- 钥匙串里**没有** `Developer ID Application` 证书 → ad-hoc 自签名。只能本机用，而且签名与二进制绑定，**重新编译后系统会当成新 app，两项权限需要重勾一次**
- 钥匙串里**有** `Developer ID Application` 证书 → 自动改用强化运行时 + 时间戳签名，接着跑 `./公证分发.sh` 完成公证与装订，产物任何人双击即装

只编一种架构可设 `ARCHS=arm64 ./build.sh`，默认 `arm64 x86_64` 通用版。

## 已知限制

- 键鼠联动依赖系统授权，macOS 大版本升级后若失效，把开关关掉再打开
- 悬停语音靠 20Hz 轮询光标，和窗口内真实鼠标移动约有 50ms 延迟，听感上无差别
- 未公证版本在别人电脑上仍需「仍要打开」一次
- 原工程的 `白小纯.ico`、`rcedit-x64.exe`、`.bat` 在 macOS 上无意义，没有带过来

## 致谢

- 角色形象、立绘、语音与网页渲染层来自 [PEIDACHUI/baixiaochun-pet](https://github.com/PEIDACHUI/baixiaochun-pet)（Windows 版），本仓库只重写了 macOS 原生外壳并按需增删了语音
- 「白小纯」相关形象版权归原权利方所有，本项目为非官方移植，仅供个人学习与自用
