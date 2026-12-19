翻译自英文 README（提交 `b89f911`）；如有出入，以英文 README 为准。[English README](../../README.md)

# Shramko Goggles Link

> Shramko Goggles Link 是一个独立的、非官方的开源项目。它并非由 DJI（深圳市大疆创新科技有限公司）或其任何关联方制作、背书、赞助或提供支持。DJI、DJI Goggles、DJI Goggles 3、DJI Goggles 2、DJI Goggles Integra 与 DJI Goggles N3 均为其各自所有者的商标；此处提及仅用于说明本工具适配哪些型号的飞行眼镜。

<img src="../../packaging/icon/shramko-goggles-link.png" alt="Shramko Goggles Link 图标：镜片中显示电脑屏幕并通过 USB 数据线连接的飞行眼镜" width="96" align="right">

**通过 USB 数据线将电脑屏幕投屏到 DJI Goggles 3 — 在飞行眼镜中畅飞任意 FPV 模拟器，并支持头部追踪。完全免费且开源。** 无需 HDMI 输入口，也无需采集卡：一个启动器即可把你的显示器变成眼镜的 USB 显示屏，以 1080p、约 100 fps 实时串流。

用户文档其他语言版本：[Français](README.fr.md) · [Nederlands](README.nl.md) · [Türkçe](README.tr.md) · [Italiano](README.it.md) · [Español](README.es.md)。

**现已支持 DJI Goggles 3。** 已有众多飞友在固件 01.00.1300、1400 和 1600 上实际使用。免费开源。

本程序通过眼镜自带的服务模式向其部署一个小型接收端。关闭程序后，眼镜会自动恢复到 DJI 原生界面。[工作原理与注意事项 →](../../docs/warnings.md)

<sub>使用本软件即表示同意使用条款：自由开源软件（AGPL-3.0），按“现状”提供，使用风险由您自行承担。[使用条款 →](../../docs/warnings.md#terms-of-use)</sub>

**▶ 下载开箱即用的安装包并查看完整功能说明 → https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/**

**▶ 观看实机演示（35 秒，DJI Goggles 3 直连电脑）→ https://youtu.be/kaMC9F0RkKg**

[![Shramko Goggles Link 演示：通过 USB 在 DJI Goggles 3 中显示 Windows 桌面](https://img.youtube.com/vi/kaMC9F0RkKg/maxresdefault.jpg)](https://youtu.be/kaMC9F0RkKg)

> **当前状态（v1.7.1；更新说明见 [docs/releases/1.7.1.md](../../docs/releases/1.7.1.md)；1.7.0：[docs/releases/1.7.0.md](../../docs/releases/1.7.0.md)；1.6.9：[docs/releases/1.6.9.md](../../docs/releases/1.6.9.md)；1.6.8：[docs/releases/1.6.8.md](../../docs/releases/1.6.8.md)；1.6.7：[docs/releases/1.6.7.md](../../docs/releases/1.6.7.md)；1.6.6：[docs/releases/1.6.6.md](../../docs/releases/1.6.6.md)；1.6.5：[docs/releases/1.6.5.md](../../docs/releases/1.6.5.md)；1.6.4：[docs/releases/1.6.4.md](../../docs/releases/1.6.4.md)；1.6.3：[docs/releases/1.6.3.md](../../docs/releases/1.6.3.md)；1.6.2：[docs/releases/1.6.2.md](../../docs/releases/1.6.2.md)）：** 已在 **DJI Goggles 3** 和 **DJI Goggles Integra** 上实机验证可用。最近一次在 Goggles 3 上对打包安装包的完整实机测试为 1.6.0（单台设备，固件 01.00.1400，2026-12-05：眼镜断电重启后从零启动，3.8 秒窗口就绪，点击“开始”到出图耗时 29 秒，“停止”耗时 4.3 秒；单次通电周期内连续测试及两次 5 分钟会话结束后眼镜均恢复至原始状态，详见 [docs/releases/1.6.0.md](../../docs/releases/1.6.0.md) 与 [docs/STATUS.md](../../docs/STATUS.md)）；1.6.1 候选版也在同一台 Goggles 3 上通过了窗口检查。Integra：打包安装包在作者自有的 Integra 上以 54–77 fps 正常出图，因此现已列为“已支持”而非实验性。**Goggles 2** 仍为 **实验性**：只能在“眼镜”页面勾选风险确认框后启动，作者尚未在真机上亲自验证（见[下文](#goggles-integra-and-goggles-2)）。电脑屏幕通过 USB 投屏至眼镜，分辨率 1080p，帧率 50 或 100 fps（1.4.0 在 60 秒测试中每秒发送 99 帧；前台运行模拟器时接收 40–50 fps）；Goggles 3 支持头部追踪，Integra 不支持。仅需 **64 位 Windows 10/11**；Goggles 3 **无需任何 DJI 软件**，Integra 和 Goggles 2 需要 DJI 的 USB 驱动（随 DJI Assistant 2 安装）；作者尚未在 AMD 和 Intel 显卡上实机测试。安装包为单文件，按版本号命名为 `ShramkoGogglesLink-Setup-<版本号>.exe`。

> **🍎 macOS（非官方移植版）：** 现已提供 macOS 版本 — 使用 Apple 硬件编码器将 Mac 屏幕投屏至 DJI Goggles 3，约 100 fps / 1080p 并支持头部追踪。安装与使用方法见 **[mac/README.md](../../mac-app/README.md)**。已在 Apple Silicon（M1 Pro）、macOS 15+、Goggles 3 固件 01.00.1600 上测试通过。

---

> **社区协作团队：** macOS、Linux、Goggles 2 与 N3 版本正由社区贡献者共同推进（Integra 自 1.6.1 起已正式支持；Mac、Linux、N3 与 Goggles 2 将在实机验证后转正）— [认识团队](../../README.md#build-it-with-us-the-team)并欢迎加入。
>
> **🤝 用你的 AI 助手一起参与开发 — 无需编程基础。** 每个开放中的 Issue 都标注了难度等级：[$20 对话方案](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+20%24-chat%22)（资料调研、在你的眼镜上实测、文档与界面翻译）、[约 $100 编程助手](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+agent-100%22)、[顶级编程助手](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+agent-200%22)、[专业级](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+pro%22)。每位贡献者都会获得署名致谢。从这里开始：**[入门指南](https://github.com/AndriiShramko/shramko-goggles-link/discussions/55)** 与 [CONTRIBUTING.md](../../CONTRIBUTING.md#start-here-contribute-with-your-ai-agent)。

> **🆕 姊妹新项目 — 在 DJI Goggles 3 上接收模拟 FPV。** 很多飞友询问眼镜能否显示普通的 **5.8 GHz 模拟 FPV** 画面。现已启动一个并行推进、**软件优先**的研究项目：**[Shramko Analog FPV Link](https://github.com/AndriiShramko/shramko-analog-fpv-link)**。它复用了本项目在眼镜侧的成果，并沿用同样对贡献者友好、安全第一的流程（每个 PR 合并到 `main` 前都须经过自动隔离扫描与两阶段审查）。目前仍处于早期研究阶段，对可行与不可行之处如实说明 — 建议先阅读[可行性分析](https://github.com/AndriiShramko/shramko-analog-fpv-link/blob/main/docs/FEASIBILITY.md)，再一起推动项目前进。

## 常见问题解答

- **如何把 DJI Goggles 3 当作电脑显示器使用？** 用 USB 数据线将眼镜连到电脑，运行 Shramko Goggles Link。它会将眼镜变为 USB 显示屏，把 Windows 画面直接串流到眼镜中 — 无需 HDMI，无需采集卡。
- **能在 DJI Goggles 3 里飞 FPV 模拟器吗？** 可以。运行任意模拟器（Liftoff、VelociDrone、我们免费的 [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV)，或电脑屏幕上的任何内容），画面都会显示在眼镜里，且眼镜的头部追踪数据会实时送入模拟器。
- **DJI Goggles 3 通过 USB 显示电脑画面并带头部追踪，这真的能实现吗？** 可以，这正是本工具目前实现的核心功能：1080p、约 100 fps、100 Hz 头部追踪转发至 opentrack。
- **需要采集卡或眼镜上的 HDMI 接口吗？** 不需要。DJI Goggles 3 本身没有 HDMI 输入口；本工具直接将硬件编码后的 H.264 视频流通过 USB 数据线发往眼镜。
- **能把 DJI Goggles 3 的头部追踪传给电脑游戏或模拟器吗？** 可以 — 眼镜姿态数据（偏航/俯仰/横滚，100 Hz）会转发到 opentrack（UDP 4242 端口），实现转头环视。
- **运行需要什么环境？** 64 位 Windows 10/11 和一根连接 DJI Goggles 3 的 USB-C 数据线即可。不需要其他软件：无需 DJI Assistant 2，也不限定特定显卡。首次运行时程序会自动配置 Windows USB 驱动（仅需确认一次 Windows 弹窗）。
- **支持 DJI Goggles Integra 或 Goggles 2 吗？** Integra：支持，自 1.6.1 起正式支持；作者已在自有的 Integra 上实机验证（需先在眼镜上打开 *更多 > DJI Virtual Flight*；Integra 不支持头部追踪）。如果第一次点击“开始”没有画面，请点击“停止”后再次“开始”；1.6.1 旨在降低该现象的概率，但尚未完全证实。Goggles 2：仅作为实验性功能提供（需在“眼镜”页面勾选风险确认框后启动），作者尚未在真机上亲自验证；详见[下文](#goggles-integra-and-goggles-2)。不支持 N3。
- **为什么电脑在 USB 上完全识别不到 DJI Goggles 3？** 常见原因是眼镜处于休眠/关机状态，或在插上数据线之前就已经开机 — 请参考下文的[窗口提示“Waiting for the goggles（等待连接眼镜）”](#waiting-for-the-goggles)。

## 功能说明

DJI 飞行眼镜没有 HDMI 输入接口，因此通常无法直接显示电脑显示器画面。Shramko Goggles Link 让眼镜成为**电脑的 USB 外接屏**：它在电脑端捕获屏幕，通过你的 NVIDIA 显卡（NVENC，或其他硬件/CPU 编码器）编码为 H.264，经 USB 数据线发送至眼镜，由眼镜内置硬件解码器渲染到镜片上。效果足以流畅飞行模拟器：1080p、50 或 100 fps，并把眼镜的头部追踪数据回传到电脑。实测延迟及各项指标定义详见 [docs/STATUS.md](../../docs/STATUS.md)。

- **一个启动器，无需手动折腾。** 自动通过 USB 识别眼镜型号并走对应的连接通道。
- **DJI Goggles 3（已实机验证）：** 通过 USB 调试（ADB）临时 root 在眼镜端运行接收程序；Windows 发送端（`eyepiece-pc`）通过 NVENC H.264 与 Eyepiece 协议推流。root 权限和注入进程仅持续到眼镜断电关机；程序停止时会自动将 SELinux 恢复为 enforcing（或打印恢复步骤）；`/vendor/natartos/` 与 `/data/local/tmp/` 中的文件会保留到运行 `--uninstall` 时清除。程序**绝不会写入 `/system`**。
- **DJI Goggles Integra（自 1.6.1 起正式支持）与 Goggles 2（实验性）：** 通过眼镜自带的 *DJI Virtual Flight* 界面传输画面，无头部追踪。Integra 已使用打包安装包实机验证；Goggles 2 仅由一位贡献者在早期版本代码上测试过。
- **头部追踪：** 眼镜姿态（100 Hz）转发至 opentrack（UDP 4242），可在模拟器中自由转头观察。
- **配套 FPV 模拟器：** 在眼镜中畅飞开源浏览器模拟器 [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV)。

## 程序窗口（1.6.0 新增）

双击安装包启动后会直接打开带应用图标的图形窗口。“主页”仅展示当前可用的操作。包含页面：主页、眼镜（按 USB 名称列出设备并显示“下次启动将使用”）、360° 视频（提供“观看 DeoVR 360”按钮）、反馈问题（发送前完整预览内容）、模拟器、社区、关于。

- **Integra（已支持）与 Goggles 2（实验性）：** 窗口会识别设备名称，并提示你在眼镜上打开 *更多 > DJI Virtual Flight*。1.6.0 要求两者都在“眼镜”页面勾选风险确认框启动；自 1.6.1 起，Integra 可直接通过任意“开始”按钮启动，仅 Goggles 2 需要先在“眼镜”页面勾选风险确认框。此通道不使用服务模式，也不使用 adb。
- **新版本提醒：** 仅在存在更新版本时于“主页”显示一行提示。检查机制与此前相同，每天向 GitHub 请求一次，不会发送任何关于你或眼镜的信息。
- **指向项目自有网站的链接：** 会附带统计标记（`utm_source=shramko_goggles_link`、页面名、按钮名和版本号），以便网站统计哪些入口被点击；不附带其他信息，且未经点击绝不会发送。
- **尚未验证项：** 除 01.00.1400 以外的其他固件、Goggles 2、作者所用 NVIDIA 之外的其他品牌显卡、本次检查中的 DeoVR 转头效果，以及未安装 WebView2 的电脑上的浏览器回退页面。“眼镜”页面的 Integra 卡片暂不显示帧率数字（“主页”会正常显示）。

## 1.6.5 版本主要更新

完整列表见[发行说明](../../docs/releases/1.6.5.md)。

- **Goggles 3 俯视角度修正：** 头部朝向改为由眼镜角度构造单一旋转，大幅低头并转头时画面不再发生约 180° 跳变（1.6.3 与 1.6.4 存在此问题）。已在录制的头部运动数据上验证，尚未佩戴实测；如画面仍有跳变请反馈。接近垂直向上/向下时预测会平滑淡出。
- **YouTube 360 横滚方向修复：** 此前横滚方向镜像反转（头部向右歪时地平线反向倾斜），现已修复。
- **Goggles 3 类 VR 头显归中逻辑**（DeoVR、YouTube、模拟器、本地 360 播放器）：俯仰与横滚始终跟随重力且不会被重置；开启头部追踪时，影片正前方自动对齐当前面朝方向（若当时正大幅低头/抬头，会等到抬头后自动对齐）。按 `R` 键可选手动重置水平朝向（在模拟器中 `R` 仍为复位起点，`Shift+R` 仅重置朝向）。
- **修复程序内置浏览器中 YouTube 360 只能播放前 1 分钟的问题：** 1.6.5 启动浏览器时不再向网页暴露自动化调试标记；拒绝 YouTube Cookie 弹窗后，首部影片无需刷新即可启动头部追踪。
- **Goggles 3 色彩修正（TN000，#202 / #201 / #199）：** Goggles 3 默认按 BT.709 解码所有视频流，Windows 拷贝管线（带拷贝的 `ddagrab` 与 `gdigrab`）现已转换为 BT.709 并打上色域标签，绿色草地等画面更明亮、更接近原屏幕；Integra、Goggles 2、Intel 零拷贝管线与 NVENC 1920x1080 零拷贝保持不变。
- **自动画质稳定化（Windows 与 Mac）：** 升档后若无法稳定维持帧率，会在 5 分钟后再尝试一次；若仍失败，本次连接期间锁定在较低档位并记录一行日志，不再在 100 与 50 fps 之间反复震荡。
- **DeoVR 使用时长统计（#184）：** 使用“观看 DeoVR 360”结束后，程序仅发送 360 会话时长、带头部追踪的 DeoVR 播放时长与程序版本号（不含任何其他信息），详见 [FAQ](../../docs/FAQ.md)。

**已知未解决问题：** 快速低头经过垂直向下的瞬间画面仍可能短暂快于头部；Integra、Goggles 2 与 Intel 零拷贝管线的色彩未作改动；#199 中的色偏修复尚未包含在 1.6.5 中；双显卡笔记本播放 3840p DeoVR 可能因显卡视频解码器过热而掉帧；从窗口打开 DeoVR 后需手动点击播放；“模拟器”页的“立即在浏览器中起飞”会打开系统默认浏览器而不带头部追踪（如需头部追踪请通过程序窗口启动模拟器）；原生 Windows 发送端（#160）尚未包含在 1.6.5 中。

> 1.6.4、1.6.3、1.6.2 与 1.6.1 的详细更新历史请参阅[英文 README](../../README.md) 或 `docs/releases/` 目录下的各版本说明。

## 窗口中的模拟器与社区（1.6.0 新增）

“模拟器”页面提供作者开发的免费浏览器 FPV 模拟器 [ShramkoGSFPV](https://gsfpv.flyreelstudio.eu)：可飞你自己用手机或 360° 相机扫描的 3D 场景（粘贴扫描链接即可）、搭建障碍物赛道、闭眼听音飞行（Fly by Sound）。无需安装。点击按钮会在浏览器中打开，投屏运行时即可直接在眼镜里飞。

“社区”页面展示作者、“本周荣誉榜”（名单日期前 7 天内有贡献的成员，不设排名）以及按字母排序的全体贡献者与贡献徽章，并介绍无需编程如何参与贡献。名单每周从项目更新分支同步；离线时显示版本内置名单。

## 网页 360° 视频（1.5.0 新增）

`--web360` 会在正在投屏的显示器上启动程序自带的独立浏览器并打开 360° 视频网站，转动头部即可同步转动网页播放器的视角。

- **启动方式：** `--web360`（DeoVR）、`--web360=youtube` 或 `--web360=<网址>`。需要电脑已安装 Chrome 或 Edge；程序使用独立浏览器配置目录，不影响你的日常浏览器。若未安装浏览器则拒绝启动。
- **由你手动点击播放。** 广告与 Cookie 弹窗归网站自身控制：程序会在广告期间自动等待，广告结束后提示头部追踪已恢复。DeoVR 仅在全屏模式下随头部转动（在浏览器窗口按 `B` 键进入全屏）。
- **常用参数：** `--web360-fov <角度>`（视场角 20–120，默认 70）、`--web360-hook=off`（DeoVR 改用网站自带陀螺仪选项）、`--web360-display=keep`（保持显示器当前分辨率/刷新率不变）、`--web360-predict-ms=0`（发送原始头部姿态，关闭预测）。这些参数仅在与 `--web360` 联用时有效。
- **显示器模式切换：** 默认情况下，如果被投屏的显示器分辨率大于 1920x1080、非 16:9 或刷新率低于 60 Hz，程序会临时将其切换至 1920x1080 最佳刷新率，结束后自动恢复。
- **浏览器窗口快捷键：** `Z` 缩小视场角、`X` 扩大视场角、`G` 1:1 比例、`R` 归中、`B` 全屏、`P` 切换原始姿态/头部预测。关闭浏览器窗口即结束 360° 模式，眼镜继续显示电脑桌面。
- **延迟说明：** 从转头到画面响应的延迟为估算值，尚未通过相机实测且可明显感知（我们在电脑上实测的部分及无法测量的部分见 [docs/STATUS.md](../../docs/STATUS.md) 与[发行说明](../../docs/releases/1.5.0.md)）。默认开启头部预测（在浏览器窗口按 `P` 键可切换）。如果容易晕动，建议暂时不要尝试此模式。
- **如果网页播放器加载失败**（在我们的一次测试中 YouTube 曾提示“Something went wrong”），程序会用一行文字提示；请在浏览器窗口中按 `F5` 刷新，视频恢复播放后头部追踪会自动重新启用。本程序绝不会自动点击或刷新网页上的任何内容。此刷新恢复流程尚未在眼镜设备上实测。
- **DeoVR 网址标记：** 程序打开的 `deovr.com` 网址会附带 `utm_source=shramko_goggles_link&utm_medium=app&utm_campaign=web360`（若原网址不含 `utm_`），仅用于让 DeoVR 知道访问来自本程序，不包含个人或设备信息。YouTube 网址不做任何修改。
- **已验证项目：** 在作者自有的 Goggles 3 上，**DeoVR** 已确认可用（三次测试均成功将显示器切换为 1920x1080 @ 60 Hz 并在结束后恢复、正常开启头部追踪且以每秒 100 次接收头部姿态；另一次测试中关闭程序窗口也干净结束了会话）。**YouTube 仍处于实验阶段。** 以上测试过程均无人佩戴眼镜：镜片内的实际观感与随头部转动的视角效果尚未佩戴确认，发布前的实机系列测试中也未用相机拍摄校验。2026-12-04 曾在一台 Goggles 3 上实机运行 1.5.0 打包安装包（桌面串流、串流期间运行真实的 Liftoff: Micro Drones 模拟器，并从断电冷启动从零安装接收端；每次运行结束后眼镜均恢复原厂状态）。凡未列在 [docs/STATUS.md](../../docs/STATUS.md) 中的内容均尚未在眼镜上确认。

## 从程序内反馈问题（1.5.0 新增）

出现错误、运行异常、按下 `R` 或上次非正常退出后的下次启动时，程序都支持生成问题报告。在你在预览中确认并按下 `S`（或在图形界面点击“发送”）之前，**不会发送任何数据**。预览文本即为实际发送的全部内容：序列号会转为短哈希，用户名、电脑名、主目录路径、网址、邮箱和 Wi-Fi 名称在生成预览前均会被脱敏移除。此发送流程尚未通过已安装的程序向线上站点实测发送过。

<a id="goggles-integra-and-goggles-2"></a>

## Goggles Integra 与 Goggles 2（自 1.5.0 新增，Integra 自 1.6.1 起正式支持）

`--experimental-bridge`（或在图形窗口中直接点击“开始”用于 Integra、在“眼镜”页面勾选风险确认框后启动用于 Goggles 2）可将电脑屏幕投屏至处于 *更多 > DJI Virtual Flight* 界面的 **DJI Goggles Integra 或 Goggles 2**。代码源自 itamarbeer 的 PR #73，底层使用未修改的 `goggles-bridge`（GPL-3.0；锁定至单一提交并在加载前逐文件校验 SHA-256 哈希）。

- **前置要求：** Windows 系统、DJI 官方 USB 驱动（随 DJI Assistant 2 Consumer Drones Series 安装；本程序不会更改该驱动）、运行期间需关闭 DJI Assistant 2（本程序不会主动关闭该软件；如果其他程序占用了眼镜的 USB 链路，程序会提示并停止运行），且 USB 上仅连接一台 DJI 设备。
- **不支持的功能：** 无头部追踪；不可与 360° 模式（`--play360`、`--web360`）同时使用。可用参数：`--fps=60|100`、`--bridge-bitrate-mbps=<n>`、`--bridge-seconds=<s>`；`--bridge-probe` 仅发送一次身份探测请求并打印响应。
- **实测记录：** itamarbeer 在 Goggles 2（固件 01.13.00.00）、Canaill51 在 Integra（固件 01.09.00.00）上使用早期代码测试过。作者已使用 1.6.0 打包安装包在自有 Integra 上实机运行（画面 54–77 fps），因此 Integra 已列为正式支持。Goggles 2 仍保持实验性：发布版代码与安装包尚未在 Goggles 2 上运行过。不对其他固件版本作任何保证。

`--experimental-n3-report` 面向 **暂不支持的 DJI Goggles N3**：默认情况下，程序不会在 N3 上开启任何服务。仅当你已自行在 N3 上开启 adb 且明确同意后，该模式才会执行只读检测，评估 Goggles 3 安装流程中哪些步骤可行，**不会向眼镜写入任何内容**。已有贡献者在真机 N3（固件 01.00.09.00）上运行过。

## 运行期间的新增检测（1.5.0）

- 如果电脑持续发送画面但眼镜端停止显示，程序会自动停止串流、提示原因，并尝试恢复画面一次。尚未在眼镜设备上确认。
- 如果眼镜拒绝接收程序复制的第一个文件（对应 Issue #71、#79、#85、#87、#122 的 `Permission denied`），程序会立即停止，不执行安装，收集固定范围的只读诊断信息写入日志并提示需要发送的报告文件名。这不会解决被拒绝的问题；该功能尚未在眼镜设备上确认。

## 运行要求

| 要求 | 是否必需 | 说明 |
|---|---|---|
| 64 位 Windows 10/11 | 是 | |
| 显卡 | 任意 | 按优先级依次尝试：NVIDIA（`h264_nvenc`）、AMD（`h264_amf`）、Intel（`h264_qsv`），最后回退 CPU 软编（`libx264`，60 fps）。已实机验证：NVIDIA 与纯 CPU；AMD 与 Intel 尚未在真机上实测 |
| DJI Assistant 2 | 否 | 兼容其旧驱动（`libusb0_dji`）、新驱动（`libusb0_device`，2023 年 8 月及以后版本）以及完全不安装的情况（首次运行会自动绑定 Windows 自带 WinUSB 驱动）。启动前请先关闭它：它会独占眼镜的 USB。在 1.7.0 之后的版本中，只要它处于打开状态，本程序就不会操作眼镜：关闭前会先询问，并且绝不强行关闭仍打开着的 Assistant 窗口。**1.7.0 及更早版本会强行关闭它：在 Assistant 更新眼镜固件时切勿启动这些版本** |
| **DJI Goggles 3** | **已实机验证** | 目前唯一完整实机验证的主力支持型号 |
| DJI Goggles Integra | **已支持**（1.6.1） | 已使用打包安装包在作者自有 Integra 上实机验证；无头部追踪；需先在眼镜上打开 *更多 > DJI Virtual Flight* |
| DJI Goggles 2 | 实验性 | 仅在“眼镜”页面勾选风险确认框后（或使用 `--experimental-bridge`）启动；作者尚未在发布版代码上亲自测试；曾有贡献者在固件 01.13.00.00 上运行过，不对其他固件作保证 |
| Android NDK r26+ | 仅源码编译需要 | 仅当你要从源码自行编译眼镜端接收程序时需要（见下方“快速开始”） |

## 快速开始

最简单的方式是直接从[下载页面](https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/)获取**一键安装包** — 无需任何编译工具。安装包发布在项目官网，而非 GitHub Releases。

**使用步骤：** 下载并安装后双击运行。程序会打开无控制台的图形窗口并引导你操作：插上眼镜，点击“开始”。连接期间窗口会实时显示当前步骤与耗时；点击“停止”后提示“已停止。眼镜已恢复到原始状态。”如需命令行模式，可附加 `--cli` 或任意命令行参数启动。

如需从源码编译运行：

```bash
# 1. 克隆仓库
git clone https://github.com/AndriiShramko/shramko-goggles-link
cd shramko-goggles-link

# 2. 从源码编译眼镜端接收程序（需要 Android NDK r26+）
#    （请先拉取锁定版本的上游依赖源码：scripts/fetch_upstreams.ps1）
bash goggles-mods/build.sh

# 3. 通过 USB 连接 DJI Goggles 3 并运行启动器
python shramko_goggles_link.py
```

启动器会自动识别眼镜、开启 USB 调试通道、安装接收端并开始串流。开发者与 AI 助手完整配置手册见 [AGENT_SETUP.md](../../AGENT_SETUP.md)。无需连接眼镜即可单独自检 Windows 发送端：`python eyepiece-pc/selftest.py`。

**眼镜按键接管**（1.3.1，实验性，默认关闭）：默认情况下接收端不接管眼镜按键，因此串流期间请勿操作眼镜按键（DJI 隐藏菜单仍会响应按键），请通过电脑窗口停止。若以 `--goggles-buttons` 启动，串流期间接收端会接管按键（5D 摇杆无效），按眼镜“返回”键可结束投屏，约 15 秒后恢复眼镜原生界面。该功能目前仅通过电脑模拟按键测试过，尚未进行手指实按测试。每台电脑请仅运行一个窗口。若曾使用 1.2.0 或 1.3.0 且串流时按过眼镜按键，请参阅 [docs/FAQ.md](../../docs/FAQ.md)。

**重置与卸载：** 将眼镜关机再开机即可结束临时 root 会话；关闭本程序后，运行 `python shramko_goggles_link.py --uninstall` 可清除程序写入眼镜的文件。详情与恢复顺序见 [docs/warnings.md](../../docs/warnings.md#what-stays-and-how-to-remove-it) 与 [SECURITY.md](../../SECURITY.md)。

<a id="waiting-for-the-goggles"></a>

## 窗口提示“Waiting for the goggles（等待连接眼镜）”

此时 Windows 在 USB 总线上完全看不到眼镜，任何电脑端软件都无法单方面改变这一点。等待 12 秒后，窗口会列出它当前看到的情况（例如连着非眼镜类 DJI 设备、Windows 无法识别的 USB 设备、以及该眼镜此前是否曾在这台电脑上正常工作过）并给出排查建议。我们在真实 DJI Goggles 3 上遇到的最常见原因（按频率从高到低）：

| 发生的情况 | 电脑看到的状态 | 解决办法 |
|---|---|---|
| 眼镜休眠或已关机（静置会进入休眠，休眠 10 分钟后自动关机） | 无任何设备 | 戴上眼镜；如果屏幕仍黑，请开机：短按一次电源键，再长按 2 秒 |
| 眼镜在插上数据线**之前**就已经开机，此时 USB-C 口停留在面向手机的通信模式 | 眼镜已开机且线材正常，但电脑什么都看不到 | 保持数据线连接状态，将眼镜关机后重新开机 |
| 眼镜处于关机但通过电脑充电的状态 | 列表中可见眼镜，但无任何响应 | 开启眼镜电源；窗口会自动继续下一步 |
| 使用了仅充电线、USB 集线器（Hub）或接口松动 | 无任何设备，或显示“未知 USB 设备” | 改用眼镜原装 USB-C 数据线，直接插在电脑主板自带的 USB 接口上 |

无需严格按顺序操作：窗口会自动等待，并在识别到眼镜后自行继续。拔线重插或重启眼镜后，程序也会自动恢复画面。无需连接硬件即可运行 `python scripts/simulate_waiting.py` 预览这些提示信息。

## 在眼镜中畅飞免费 FPV 模拟器

Shramko Goggles Link 是免费开源 FPV 无人机模拟器 **ShramkoGSFPV** 的配套工具，后者支持在真实场景的 3D 高斯泼溅扫描模型中飞行。配合 DJI Goggles 3 的头部追踪，即可获得真实的 FPV 飞行体验。

- 模拟器 GitHub 仓库：<https://github.com/AndriiShramko/ShramkoGSFPV>
- 在线体验模拟器：<https://gsfpv.flyreelstudio.eu>

**同系列开源项目（Shramko FPV 家族）：**

- **[Shramko Analog FPV Link](https://github.com/AndriiShramko/shramko-analog-fpv-link)** — 探索如何在 DJI Goggles 3 上以软件优先方式接收 **5.8 GHz 模拟 FPV** 视频的姊妹研究项目，欢迎贡献，无需编程基础。
- **[ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV)** — 可直接在飞行眼镜中畅飞的免费开源浏览器 FPV 模拟器。

## 开发者与 AI 助手文档

- [docs/ARCHITECTURE.md](../../docs/ARCHITECTURE.md) — 两条传输路径、眼镜协议与架构图。
- [docs/STATUS.md](../../docs/STATUS.md) — 已验证功能、未验证项与下一步计划。
- [docs/warnings.md](../../docs/warnings.md) — 工作原理与安全说明：程序在眼镜上的改动、残留文件与清理方法、已验证固件、免责与使用条款。
- [THIRD_PARTY.md](../../THIRD_PARTY.md) — 所依赖的开源项目及其许可证。
- [AGENTS.md](../../AGENTS.md)、[AGENT_SETUP.md](../../AGENT_SETUP.md)、[llms.txt](../../llms.txt) — 面向 AI 编程助手的项目地图与配置说明。
- [SECURITY.md](../../SECURITY.md) — 安全披露说明、改动范围与恢复顺序。
- [`scripts/fetch_upstreams.ps1`](../../scripts/fetch_upstreams.ps1) — 按锁定提交拉取上游依赖源码。

## 许可证与免责声明

**AGPL-3.0-or-later。** 本工具使用并修改了采用 GPL-3.0 与 AGPL-3.0 协议的开源项目（详见 [THIRD_PARTY.md](../../THIRD_PARTY.md) 与 [NOTICE](../../NOTICE)），因此继续以兼容的 copyleft 许可证发布。用于捕获与编码屏幕的 `ffmpeg` 作为**独立进程**调用（GPL 下的单纯聚合，未静态/动态链接到本程序代码）。这是一个独立的代码仓库；它未链接到模拟器的代码中，也不会改变模拟器的许可证。如需引用本项目，请参阅 [CITATION.cff](../../CITATION.cff)。

Shramko Goggles Link 是一个独立的、非官方的开源项目，与 DJI（深圳市大疆创新科技有限公司）或其任何关联方无任何隶属、赞助或支持关系。

本程序依据 GNU AGPL-3.0-or-later 自由软件协议提供，在适用法律允许范围内**不提供任何明示或暗示的担保**（见 [LICENSE](../../LICENSE) 第 15、16 条）。按“现状”提供，使用风险由您自行承担；完整条款及程序行为说明见 [docs/warnings.md](../../docs/warnings.md)。本声明中的任何内容均不排除法律规定不得豁免的责任。
