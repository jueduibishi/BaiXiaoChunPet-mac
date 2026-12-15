# 白小纯桌宠 · macOS 版

> 本项目是从[https://github.com/PEIDACHUI/baixiaochun-pet](https://github.com/PEIDACHUI/baixiaochun-pet) 的window版本修改来的。原版只支持window，所以改了壳子支持macOS，增删了几段语音。

把 Windows 版的「白小纯桌宠 1.0」搬到了 macOS：**同一套 Web 渲染层 + 重写的原生外壳**。
角色立绘、等距键盘/鼠标、8 个表情、悬停语音、键鼠联动、托盘菜单，全部沿用原工程的实现，宿主从 WPF + WebView2 换成 Swift + WKWebView。

## 签名与分发（现状）

`./build.sh` 的签名行为是自动识别的：

- 钥匙串里**没有** `Developer ID Application` 证书 → ad-hoc 自签名。只能本机用；而且因为签名和二进制绑定，
  每次重新编译系统都会当成“另一个 app”，**「输入监控 / 辅助功能」需要重新勾一次**。
- 钥匙串里**有** `Developer ID Application` 证书 → 自动改成强化运行时 + 时间戳签名，
  接着跑 `./公证分发.sh` 就能公证、装订，产物任何人双击即装（需要付费开发者账号）。

产物是**通用二进制**（arm64 + x86_64），Apple 芯片和 Intel 都能跑。只编一种架构可以：
`ARCHS=arm64 ./build.sh`

## 锁屏 / 睡眠后画面停住的自动恢复

WebKit 在锁屏或长时间挂机后可能把页面的渲染循环（requestAnimationFrame）挂住，而且不会自动恢复，
表现就是：鼠标经过角色不再有表情和声音，得手动「重载皮肤」才好。现在的处理：

- 注入的脚本里包了一层 `requestAnimationFrame`，每帧刷新 `window.__rafBeat` 心跳；
- 原生侧每 1.5 秒探一次心跳：画面超过 4 秒没动，或探测本身 3 秒没回应（WebContent 进程卡死），
  就自动重新加载页面——效果等同托盘里的「重载皮肤」，但不用你动手；
- 监听锁屏 / 解锁 / 屏幕睡眠 / 系统唤醒：锁屏时暂停语音循环，解锁后复位窗口、重置鼠标穿透策略并立即探测一次；
- 用 `beginActivity` 关掉 App Nap，避免挂机后定时器被系统降频。

日志里相关记录：

```
[lifecycle] 锁屏，暂停语音循环
[lifecycle] 系统唤醒，复位窗口与渲染
[lifecycle] 画面已停摆 4120ms，自动重载
[lifecycle] 渲染心跳正常，最近一帧 9ms 前
```

## 键鼠联动权限（重要）

macOS 不允许 app 随便监听键盘，需要你在「系统设置 → 隐私与安全性」里授权两项：

1. **输入监控**（Input Monitoring）——键盘敲击必需。缺这一项时桌宠照常显示、能拖能点、语音也正常，只是你打字时它不会跟着动。
2. **辅助功能**（Accessibility）——全局鼠标点击。

首次启动 app 会自动申请一次，系统会弹窗并把 app 登记进列表。日志里能看到状态：

```
键鼠联动权限：辅助功能=无，输入监控=无
申请输入监控权限：返回 false，状态码 1（0已允许 1已拒绝 2未询问）
```

手动开启步骤：系统设置 → 隐私与安全性 → 输入监控 → 找到「白小纯桌宠」→ 打开开关；
若列表里没有这一项，点面板下方的 `+` 手动添加 `应用程序/白小纯桌宠.app`，同样到「辅助功能」里加一遍。
授权后 app 每 2 秒自检一次，会自动生效；若系统提示“需要退出并重新打开”，退出再双击即可。

建议把 app 放在 `/Applications`（用 `安装到应用程序.command`），路径稳定，权限不容易失效。

## 直接运行

双击 `白小纯桌宠.app`。没有 Dock 图标，菜单栏右侧会出现一个头像图标，点它打开菜单。

第一次启动系统会弹「白小纯桌宠想要控制这台电脑」的辅助功能授权（键鼠联动要用）。没授权也能用：角色、点击、拖拽、悬停语音都正常，只是不会跟着你敲键盘变表情。授权路径：系统设置 → 隐私与安全性 → 辅助功能。

## 和 Windows 版一一对应

| 功能 | Windows 版 | macOS 版 |
| --- | --- | --- |
| 角色渲染、表情、键盘鼠标动画 | WebView2 | WKWebView（同一份 `web/` + `skins/`） |
| 透明无边框窗口 | WPF 分层窗口 | `NSPanel` + 透明 WKWebView |
| 全局键鼠钩子 | 低级钩子 | `NSEvent` 全局监听（需辅助功能权限） |
| 单击说话 / 拖动搬家 / 按住脑袋摸头 | 前端 JS | 完全一致 |
| 鼠标悬停说话（跟随真实光标） | 宿主轮询光标 | 宿主 20Hz 轮询 `NSEvent.mouseLocation` |
| 托盘菜单 | 系统托盘 | 菜单栏状态项 |
| 数据目录 | `%LOCALAPPDATA%\BaiXiaoChun-Pet1.0\` | `~/Library/Application Support/BaiXiaoChun-Pet1.0/` |
| 快捷键 M 静音 / R 重载皮肤 | 页面内监听 | 全局监听 + 页面内监听 |

比 Windows 版多出来的三样：

1. **智能穿透**：鼠标在窗口透明区域时窗口自动不接收点击，桌面图标照常能点（Windows 版整块 560×440 都会挡住）。
2. **缩放**：菜单里 30% / 50% / 80% / 90% / 100% / 110% / 120% / 150%，**默认 50%**（280×220）；Retina 屏下按 2× 像素渲染，不会糊。
3. **登录时启动**：菜单里一键开关（写一个 LaunchAgent，路径跟着 app 走）。

## 菜单说明

- 隐藏 / 显示桌宠
- 窗口置顶、点击穿透（整块穿透）、智能穿透（只穿透透明处）
- 键鼠联动（关掉就不跟着敲键盘反应）、悬停语音、摸鱼模式
- 换装、皮肤、表情包（跟随 `manifest.json`，当前白小纯皮肤里没有 stickers，所以这一项不显示）
- 缩放（30% / 50% / 80% / 90% / 100% / 110% / 120% / 150%）、静音 `M`、重载皮肤 `R`
- 授权辅助功能…（未授权时出现）
- 打开设置文件夹、登录时启动、退出

角色身上：单击 = 说话，拖动 = 搬家，按住脑袋 220ms = 摸头，右键 = 同款菜单。

## 设置文件

`~/Library/Application Support/BaiXiaoChun-Pet1.0/settings.json`

字段沿用原工程命名：`Left` / `Top`（窗口左上角相对主屏，单位点）、`Scale`（默认 0.5）、`SkinId`、`OutfitId`、`TopMost`、`ClickThrough`、`EnableInputLink`、`LoopVoice`、`Muted`、`Fishing`，另外多了 `SmartPassthrough`。

同目录的 `log.txt` 记录启动、点击、拖拽和页面 console 输出，出问题先看它。

## 改素材 / 加表情

和原工程完全一样，改 `Resources/skins/baixiaochun/manifest.json` 与 `web/src/*.js`，然后重新打包（WebView 会缓存模块，必须重启 app，不能热重载）。

```
BaiXiaoChunPet-mac/
├─ Sources/                 Swift 宿主
│  ├─ main.swift            入口（含 --snapshot 验证模式）
│  ├─ App.swift             窗口、菜单、拖拽、光标轮询、消息桥
│  ├─ WebHost.swift         pet:// 资源加载 + JS 桥注入
│  ├─ GlobalInput.swift     全局键鼠监听 + 键码表
│  ├─ Snapshot.swift        离屏渲染截图（不需要录屏权限）
│  └─ Support.swift         设置、皮肤清单、日志
├─ Resources/
│  ├─ web/                  前端（与原工程一致，仅补了 PingFang SC 字体回落）
│  ├─ skins/baixiaochun/    皮肤与语音
│  └─ icon-1024.png         图标源图（打包时转 icns）
├─ Info.plist
├─ build.sh
└─ 白小纯桌宠.app
```

## 重新编译

```bash
cd BaiXiaoChunPet-mac
./build.sh          # 需要 Xcode 命令行工具，产物是同目录的 白小纯桌宠.app
```

## 验证与排查

窗口是透明的，截图工具抓不到内容（Windows 版同样如此）。内置了一个离屏渲染模式，可以直接把当前皮肤画出来存 PNG：

```bash
白小纯桌宠.app/Contents/MacOS/BaiXiaoChunPet --snapshot /tmp/pet.png --expression happy --bubble "测试气泡"
```

`--expression` 可选 `idle` / `blink` / `happy` / `type` / `shy` / `silly` / `wow` / `cool`。
自检模式（跑一遍点击/拖拽链路）：

```bash
白小纯桌宠.app/Contents/MacOS/BaiXiaoChunPet --selftest
```

## 已知差异

- 键鼠联动依赖辅助功能权限，系统升级后如果失效，去隐私设置里把开关关掉再打开。
- 鼠标悬停语音靠 20Hz 轮询光标位置，和在窗口上的真实鼠标移动有约 50ms 延迟，听感上无差别。
- 原工程的 `白小纯.ico`、`rcedit-x64.exe`、`.bat` 在 macOS 上没有意义，没有带过来。
- 语音共 6 条：`voice/01`–`06`，台词分别是「能别放屁吗 / 风回应我了 / wuo~ 传奇 / 普通话说不标准 / 新鲜空气好舒服 / 热」。要改字幕就改 `manifest.json` 的 `voiceLoop.items[].text`（注意 JSON 别留尾逗号）。
