# Plasma 移植进度（P9）

日期：2026-11-30 · 宿主侧（XinM QPA + KF6 6.9.0 + Qt 6.8.3）

## 已完成（本轮实装）

| 模块 | 版本 | 结果 |
|---|---|---|
| Kirigami / KirigamiPlatform | 6.9.0 | 构建安装成功，`libKF6KirigamiPlatform.so` 就位 |
| KSvg | 6.9.0 | 构建安装成功 |
| KCMUtils | 6.9.0 | 构建安装成功（Core/Quick） |
| PlasmaActivities | 6.2.91 | 构建安装成功 |
| PlasmaWaylandProtocols | 1.23.0 | 安装成功（协议 XML 包） |
| libplasma | 6.2.91 | configure 通过前置依赖，当前阻塞于 Qt6WaylandClient |

依赖顺序已被验证：Kirigami → KSvg → KCMUtils → PlasmaActivities → PlasmaWaylandProtocols → libplasma。
KSvg 依赖 KirigamiPlatform，必须先建 Kirigami；libplasma 依赖 PlasmaActivities，与 KF6 同栈。

## 当前阻塞点（明确）

`libplasma` 的 `src/plasma` 与 `src/plasmaquick` 无条件下 `Qt6::WaylandClient`，并 include
`plasmashellwaylandintegration.h`（内部直接使用 QWayland 类型）。Qt 6.8.3 官方在线安装包
**不包含 qtwayland 模块**（镜像内无 `qt.qt6.683.addons.qtwayland` 目录，直接 404）。

已尝试：
1. 从 `code.qt.io/qt/qtwayland` 拉 `v6.8.3` 源码，对本前缀构建。
2. 配置阶段补 `libwayland-dev`、`libxkbcommon-dev`、`wayland-protocols` 后 configure 通过。
3. 编译阶段在 `QtGui/6.8.3/QtGui/qpa/qplatformvulkaninstance.h` 处失败：
   `QVulkanInfoVector` 未声明——本前缀的 QtGui 私头按 `QT_FEATURE_vulkan=OFF` 展开，
   而 qtwayland 的 Wayland 客户端集成仍引用 Vulkan 相关 qpa 类型。
   `-DQT_FEATURE_vulkan=OFF` 无效（同一头文件仍被 Wayland 客户端私有头间接引入）。

可走的两条正路：

- **A（推荐）**：给 Qt 6.8.3 前缀补齐 `qtwayland`。要么换用带 Wayland 模块的 Qt 在线仓库包
  （`qt.qt6.683.addons.qtwayland`），要么给 qtbase 私头补 `QT_FEATURE_vulkan=1` 后重建 qtwayland。
  后者只需改 `qconfig` 私头一处，不触碰 Qt 运行库。
- **B**：把 libplasma 的 Wayland 依赖做成可选（`WITHOUT_WAYLAND` 选项 + 包 `plasmashellwaylandintegration`），
  让 Plasma 在 XinM QPA 下纯软件渲染。代价是要改 7 个文件、并放弃 Wayland 弹窗路径。

## 尚未开始

- `kwin`：需 DRM/KMS + EGL/GBM；QPA 目前没有 `createPlatformOpenGLContext`，必须先做 EGL 后端。
- `plasma-workspace` / `plasma-desktop`（`plasmashell`）：依赖 libplasma 与 KWin 的窗口管理协议。
- `plasma-workspace` 的 `startplasma` 走 Wayland 会话，XinM 下需要自写会话启动器。

## 结论

Plasma 桌面本体（面板 + 桌面容器 + 启动器）本轮**尚未出图**，不做「像 Plasma」的仿皮。
下一轮的先后手：先 A 方案补 qtwayland → libplasma 编译出 `libPlasma`/`libPlasmaQuick` → 再评估 kwin 的 EGL 后端。

## 2026-12-01 进展：qtwayland + libplasma 编译成功

- qtwayland 6.8.3 已从源码构建装进 Qt 前缀（补 wayland-dev / libxkbcommon-dev / libvulkan-dev，
  并用 `-DCMAKE_CXX_STANDARD_LIBRARIES=-lxkbcommon` 修正链接顺序）。Qt6WaylandClient 就位。
- libplasma 6.2.91 已 configure + 编译 + 安装成功：`libPlasma.so.6`、`libPlasmaQuick.so.6` 进 KF6 前缀。
  需要的补丁：KF6 下限 6.10→6.9；`WITHOUT_X11` 下 contrasteffectwatcher 补 `#if HAVE_X11`；
  关闭 GLX/EGL 分支（QPA 无 GL）→ `patches/libplasma-xinm-no-gl.patch`。
- 补齐 Plasma 依赖链并全部构建成功：KItemModels、KUnitConversion、KStatusNotifierItem、Prison、
  QCoro6、KWayland、LayerShellQt、libkscreen、libksysguard、KRunner、KWallet、Plasma5Support、
  PlasmaActivitiesStats、KScreenLocker、KIdleTime、KSyntaxHighlighting、KDeclarative、KDED、
  KTextEditor（C++20）、Phonon4Qt6、Qt TextToSpeech。

## 当前唯一阻塞：plasma-workspace

`plasma-workspace` 6.2.91 已推进到 configure 最后阶段，仅剩：
- `xembed-sni-proxy` 需要 XCB DAMAGE/COMPOSITE（apt: libxcb-damage0-dev libxcb-composite0-dev）
- `KWinDBusInterface` 已通过注释跳过（仅 KWin 会话集成用），虚拟键盘 DBus 接口同样裁剪
下一步：补这两个 XCB dev 包 → configure 通过 → 编译 plasmashell → 需要 plasma-desktop 的
`org.kde.plasma.desktop` shell 包才有面板/桌面布局。

## 2026-12-02 进展：Plasma 6.2.91 桌面在 XinM QPA 下真实出图

实拍：`docs/plasma-desktop-xinm.png`（1920×1080，wallpaper + 底部面板 + 时钟 + 系统托盘）。

已完成：
- plasma-workspace 6.2.91 的 `plasmashell` 目标编译成功（76 目标，2 核约 20 分钟），
  `plasmashell --version` = 6.2.91；安装到 KF6 前缀。
- kactivitymanagerd v6.2.91 编译并接入 `dbus-run-session`，越过 "activity manager daemon is not running"。
- plasma-workspace 裁剪补丁：删 Qt Positioning、KWinDBusInterface、keyboardlayout 虚拟键盘、
  KF6 TextEditor、localegenhelper；见 `patches/plasma-workspace-xinm-prelim.patch`。
- 本轮新增补丁 `patches/plasma-workspace-xinm-plasma-shell.patch`：
  - `components/dbus/dbustype.h` 为 DBus QML 值类型补 `operator==`（C++17 下 QML 注册需要）；
  - `components/containmentlayoutmanager/qml/BasicAppletContainer.qml` 移除 Qt5Compat.GraphicalEffects
    的 DropShadow（Qt5Compat QML 模块不可用），改为无阴影容器。
- 新建 `patches/plasma-desktop-xinm-containment-only.patch`：只保留 `containments` 子目录，
  裁掉 kcms/applets/runners 等 1600+ 目标，集中产出 `org.kde.desktopcontainment` 容器插件。
- 补齐 Plasma 运行时 QML 插件：containmentlayoutmanager、taskmanager、digitalclock、mpris、
  notificationmanager、systemtray、calendar、dbus、trianglemousefilter、kicker 依赖。
- 补齐 applet 包：kickoff、pager、icontasks(taskmanager)、systemtray(container+private)、
  notifications、calendar、analogclock、panelspacer 等 38 个 plasmoid。
- 壁纸插件：`org.kde.image` wallpaper package + `libplasma_wallpaper_imageplugin.so` +
  QML 模块 `org.kde.plasma.wallpapers.image`；桌面配置改为 `XinM_OS` 品牌壁纸。
- 时间 dataengine `plasma_engine_time.so` 补装后，digitalclock 正常显示（实时时间 + 日期）。

仍未完成（明确缺口，不是仿皮）：
- `org.kde.plasma.private.kicker` QML 插件未构建 → kickoff 启动器显示占位图标，菜单未出。
- `org.kde.plasma.private.pager` / `org.kde.plasma.activityswitcher` 未构建 → pager 缩略图空白。
- `org.kde.plasma.private.taskmanager` 未构建 → icontasks 只显示静态图标，无窗口状态。
- `Qt5Compat.GraphicalEffects` 仍未安装；libplasma 的 `ShadowedLabel` 与部分 tooltip 阴影降级。
- kglobalaccel 未运行；kwin 仍未启动（无窗口管理/无 EGL 后端）。
- 面板样式为默认 Breeze 浅色，尚未套 XinM 品牌 QSS/配色。

## 2026-12-06 进展：XinM 图标主题与真实面板

- 在 Xvfb `:107` 下启动真实 `plasmashell` 6.2.91，使用软件渲染，桌面窗口为 `Desktop @ QRect(0,0 1920x1080)`。
- 新增 XinM 自有图标主题 `share/icons/XinM`，替换启动器、状态、时钟三个默认图标；风格为紫色圆角、弱高光、轻阴影。
- 新增三个自绘 applet：`org.xinm.launcher`、`org.xinm.status`、`org.xinm.clock`；面板顺序为启动器 → 弹性空白 → 状态 → 时钟。
- 面板主题切换为 `breeze-dark`，并把默认主题面板背景的深色 stop 调为 `#2B1450`，得到深紫面板。
- 实拍：`docs/screenshots/plasma-desktop-xinm-icons.png`；图标特写：`docs/screenshots/xinm-icons-fluent.png`；可安装资源打包为 `docs/XinM-Plasma-Icons.zip`。

仍未完成：KWin 未构建，窗口管理、阴影、圆角浮动面板缺失；`kicker` 私有 QML 插件未完成，启动器点击不展开应用菜单；`systemtrayplugin` 未构建，状态图标为自绘组件而非真实托盘。

## 2026-12-07 进展：原生 kickoff 菜单弹出

- 构建并安装 `kickerplugin` 到 KF6 前缀；`org.kde.plasma.kickoff` 可被 `plasmashell` 加载。
- 面板 applet 顺序改为 `org.kde.plasma.kickoff` → panelspacer → `org.xinm.status` → `org.xinm.clock`。
- 把 `applications.menu` 安装到 `host-build/kf6-install/etc/xdg/menus/`，`kbuildsycoca6 --noincremental` 不再报 `"applications.menu" not found`，菜单侧栏出现 Favorites、All Applications、Graphics、Internet、Office 等分类。
- 通过 `xdotool mousemove 34 1054 click 1` 点击面板左侧 M 图标可展开原生 kickoff 菜单；`evaluateScript` 设置 expanded 不稳定，脚本使用 xdotool 点击。
- 实拍：`docs/screenshots/plasma-desktop-kickoff.png`（桌面 + 原生菜单入口）；`docs/screenshots/plasma-kickoff-menu.png`（原生 kickoff 展开）。
- 仍未完成：`All Applications` 内容页为空；KService `--menutest` 已能列出 chromium、libreoffice 等条目，当前问题在 `AppsModel` 行绑定/内容视图初始化，不是应用数据库缺失。面板背景采样仍为 `#2a2e32`，XinM/default 主题 SVG 改色未生效。KWin 未构建，窗口管理、阴影、浮动面板定位仍缺失。

## 2026-12-07 进展：原生 kickoff 应用列表可用

- 修复 kickoff 内容区空白：当前 Qt 6.2.91 + 软件渲染下，`ApplicationsPage` 的 `VerticalStackView` 即使 model 有 14 项、delegate 可见且 geometry 正常，也不绘制；改为把 `contentAreaComponent` 直接设为 `KickoffListView`，绑定 `kickoff.rootModel.modelForRow(1)`，应用列表可正常显示。
- 菜单现在实际列出 Chromium Browser、Fcitx 5、Htop、ImageMagick、LibreOffice 系列、Telin 等桌面条目；`kbuildsycoca6 --menutest` 与 UI 一致。
- `applications.menu` 已纳入 `assets/menus/applications.menu`；`xinm-plasma-session.sh` 在启动前安装到 `$PREFIX/etc/xdg/menus/`，并执行 `kbuildsycoca6 --noincremental`。
- 新增 `assets/color-schemes/XinMPurple.colors`，并把它安装为 `XinM` 桌面主题的 `colors`；面板背景现在为 `#2B1450`，kickoff 高亮为 `#7C3AED`，菜单和面板都进入紫色主题。`run-xinm-plasma-xvfb.sh` 会在每次启动前安装主题 colors。
- 实拍：`docs/screenshots/plasma-kickoff-menu.png`（原生 kickoff 应用列表）；`docs/screenshots/plasma-desktop-kickoff.png`（桌面 + 面板）。

仍未完成：菜单刚展开时侧栏默认高亮仍是 Favorites；脚本随后点击 `All Applications`，列表与选中态都正确。分类点击尚未联动到过滤列表；KWin 未构建，窗口管理、阴影、浮动面板定位仍缺失。

## 2026-12-11 进展：kickoff 分类联动与面板修复

- kickoff 默认分类：`KickoffListView` 新增 `currentIndexOnExpand`，侧栏实例设为 1，菜单展开后直接停在 All Applications 并显示应用列表。
- 分类点击联动：`ApplicationsPage` 按侧栏 `currentIndex` 切换同一个 `KickoffListView` 的 model（0=Favorites，1=All Applications，>1=分类子模型）；空分类显示占位提示，不再是一片空白。
- 修复真实 bug：`KickoffListView` 的 `onFrameSwapped` 每帧把 `view.currentIndex` 重置为 `pendingIndex`（默认 0），所以任何分类点击下一帧都会被打回 Favorites；现在 `pendingIndex` 跟随 `currentIndex`，分类选择可以保持。
- 修复面板重复：Plasma 默认布局会在新配置下再生成一条顶栏，其 applet（pager/icontasks/systemtray/showdesktop）在此前缀不可用；启动脚本先移除全部已有面板，再显式把 XinM 面板放到 `bottom`。
- 修复 panelspacer：`plasmashell` 6.2.91 不暴露 `Plasmoid.containmentItem`，spacer 的 `optimalSize` 抛 `TypeError` 后停在最小宽度，时钟和状态图标挤在左侧；回退到 `panelLayout` 并加空值/除零边界保护，现在弹性空白正常撑开、时钟靠右。
- 补丁：`patches/plasma-desktop-xinm-kickoff-direct-list.patch`（ApplicationsPage + KickoffListView，相对 upstream 6.2.91 重新生成）、`patches/plasma-workspace-xinm-panelspacer-optimal-size.patch`。
- 实拍：`docs/screenshots/plasma-kickoff-menu.png`（默认 All Applications）、`docs/screenshots/plasma-kickoff-category.png`（Internet 分类只剩 Chromium Browser）、`docs/screenshots/plasma-kickoff-favorites.png`（空分类提示）、`docs/screenshots/plasma-desktop-kickoff.png`（桌面 + 紫色面板）。

仍未完成：KWin 未构建，窗口管理/阴影/浮动面板定位缺失；Places 页与分类切换的联动未验证；点击应用条目真正拉起进程的链路未实测；systemtray 原生托盘、kglobalaccel、KRunner 仍缺。

## 2026-12-11 进展：Places 页修复与启动链路验证

- 验证 Places 页：点击 kickoff 底部 `Places` 标签，侧栏切到 Computer / History / Frequently Used，内容区列出 Applications（Show KRunner）与 Home、Desktop、Documents、Downloads、Music、Pictures、Videos，说明 `HorizontalStackView` 在此环境下可以正常换页。
- 修复真实 bug：`PlacesPage.qml` 用了 `Plasmoid.configuration.switchCategoryOnHover` 却没有 `import org.kde.plasma.plasmoid`，`plasmashell.log` 每帧报 `PlacesPage.qml:32: ReferenceError: Plasmoid is not defined`，悬停高亮绑定整体失效；补上导入后错误归零。
- 验证应用启动链路（此前未实测）：在 All Applications 列表点击第一项 Chromium Browser，`AppEntry::trigger()` → `KIO::ApplicationLauncherJob` 真正拉起 `/opt/browser/chrome`，出现 1919x1079 的 X11 窗口 `New Tab - Chromium`（pid 通过 `_NET_WM_PID` 校验）。证据：`/tmp/xinm-app-launch.txt`。
- 排查中的环境事实：`/usr/local/bin/browser` 是 `/opt/browser/chrome` 的 alternatives 符号链接（与云主机自带的浏览器同一二进制），如果默认 profile 有残留 `SingletonLock`，启动会报 “profile appears to be in use” 而直接退出，看起来像启动失败；本次在会话脚本里加了死 pid 才清理的守卫（只删锁、不删数据）。
- `xinm-plasma-session.sh` 新增两步验证：Places 标签截图；返回 Applications 点击首项并等待 15 秒，截图后用窗口 `_NET_WM_PID` 记录进程命令行并结束该进程。补丁 `patches/plasma-desktop-xinm-kickoff-direct-list.patch` 重新生成，现含 ApplicationsPage、KickoffListView、PlacesPage 三个文件（317 行）。
- 实拍：`docs/screenshots/plasma-kickoff-places.png`（Places 侧栏与内容）、`docs/screenshots/plasma-app-launch.png`（点击菜单条目后 Chromium 真实出窗）；`plasma-kickoff-menu/category/favorites.png` 与 `plasma-desktop-kickoff.png` 同步刷新。

仍未完成：Places 条目本身还不能打开文件（前缀里没有 Dolphin/Files）；KWin 未构建，窗口管理/阴影/浮动面板定位缺失；systemtray 原生托盘、kglobalaccel、KRunner、Konsole 原生构建仍缺。

## 2026-12-11 进展：Steam 客户端移植（安装 + 桌面集成已验证，客户端 UI 仍卡在解包）

- 安装：`dpkg --add-architecture i386` 后装 `steam:i386 1:1.0.0.74-1ubuntu2`、`steam-installer`、`openbox`、32 位 `libgl1-mesa-dri/libglx-mesa0/libegl-mesa0/libvulkan1`、`mesa-vulkan-drivers:i386`；可执行入口 `/usr/games/steam` → `/usr/lib/games/steam/steam`（6,284,952 字节 32 位 ELF）。
- 引导：真实下载 Valve 官方包并安装到 `~/.steam/debian-installation`（2.8GB，`ubuntu12_32/` 66 个文件 + `steam.sh`），默认库目录 `~/.local/share/Steam`。
- 环境硬缺陷（已定位）：本机 i386 走 `__kernel_vsyscall` 的 futex 返回 `ENOSYS`（`futex(..., FUTEX_WAKE_PRIVATE) = -1 ENOSYS`），原生 32 位带线程程序必 `SIGABRT`；`int 0x80` 路径经自写汇编验证正常，因此改用 `qemu-i386` 承载 32 位主进程，64 位 `steamwebhelper` 走原生。
- 桌面集成（已实拍验证）：`ports/steam/assets/steam.svg`（XinM 216×216 圆角 + `#A855F7`→`#4C1D95` + Fluent 徽标）安装到 `share/icons/XinM/scalable/apps`、`~/.local/share/icons/hicolor`，两个 desktop 文件（`steam.desktop`、`steam-xinm.desktop`）进入 `Games/` 与 `Internet/`；`docs/screenshots/plasma-steam-menu.png` 实拍 Games 分类下两项 Steam 条目与紫色图标渲染正常。
- 仍阻塞：客户端启动后进入第二轮 `steam_client_steamrt64`（483MB 压缩，解包 1.4GB）解包，qemu 下约 0.4MB/s 且每次重启从零开始（`package/tmp` 反复回退），至今未出现 Steam 登录窗口；`.zip.vz` 为 Valve 私有格式（`VZa]` 魔数），标准 unzip 无法离线解包；伪造 `.installed` 清单被 bootstrapper 校验后删除。
- 因此「登录账号 → 下载/启动游戏 → 商店购买」尚未跑通，需要客户端 UI 先起来；另需真实 Steam 账号与支付方式。

## 2026-12-12 进展：Fluent 圆角面板（真实圆角 + 无边框贴合屏边）

- 背景：此前面板是主题 `widgets/panel-background` 方角实心条，与会话里的 `XinM` 主题色 `#2B1450` 一致但没有圆角，也没有 Fluent 的细描边。
- 实现分两层：
  - `plasma-desktop/desktoppackage/contents/views/Panel.qml`：新增 `xinmPanelCornerRadius`（默认 16）、`xinmPanelColor`（`#2B1450`）、`xinmPanelBorderColor`（`#4DA855F7` 细描边）。面板背景改为 QML 实心圆角面（`Rectangle`，radius 夹到半高），并把四个主题 `FrameSvgItem` 的 `imagePath` 在本模式下置空，避免方角底图叠加。
  - `plasma-workspace/shell/panelview.cpp`：新增 `roundedPanelMask()`。没有合成器时 X11 窗口只能靠 shape mask 呈现圆角，所以按 `containment()->location()` 把朝向桌面的两个角取圆、贴屏边的那两个角保持直角；输入区域仍覆盖整条面板（不破坏 Fitts 定律）。`updatePadding()` 的最小尺寸也随之抬高到 `2 * radius`，避免面板被压得比圆角还矮。
- 边界情况：
  - 圆角半径 0 → 完全回退到原生 Plasma 面板背景（`imagePath` 绑定重新生效）。
  - 面板四边（上/下/左/右）分别处理贴边角与贴边描边：贴屏边的那一条 1px 描边用面板同色覆盖，dock 看起来是齐屏的，不会出现悬空细线；圆角处用同色小方块补齐，避免 mask 内出现透明缺口。
  - 半径夹到 `min(width, height) / 2`，面板被改薄时不会出现畸形圆角。
- 实拍验证（Xvfb 1920×1080，真实 plasmashell 6.2.91 + 软件渲染）：`docs/screenshots/plasma-desktop-kickoff.png`（整桌面）、`plasma-panel-fluent-left.png` / `plasma-panel-fluent-right.png`（左右角 3× 特写，可见圆角 + 单条细描边 + 屏边无缝）。`plasma-kickoff-menu/category/places.png`、`plasma-app-launch.png` 同步刷新，日志无 QML 报错。
- 补丁：`ports/kde/patches/xinm-fluent-panel-corners.patch`（panelview.cpp + Panel.qml，262 行）。
- 环境备注：本轮宿主被重置为基础镜像，`libwayland-bin`/`libwayland-dev`/`libxcb-*` 等构建依赖已按需重装（apt 源换成 `mirrors.aliyun.com` 直连），并手工用 `wayland-scanner` 重新生成了 `libkworkspace` 的 `kde-output-order-v1` 协议文件（原生成物为 0 字节）。

仍未完成：KWin 未构建；Places 条目不能打开文件；原生 systemtray、kglobalaccel、KRunner、Konsole 原生构建仍缺；Steam 客户端 UI 仍卡在 `steam_client_steamrt64` 解包（且本轮宿主重置后 32 位运行依赖需重装）。

## 2026-12-12 进展：KRunner 接入（原生搜索启动器可用）

- 组件来源：`krunner` 来自本仓已带的 `plasma-workspace` 6.2.91（此前只构建了 `plasmashell` 目标，`bin/krunner` 从未编译过）。`RunCommand.qml` 依赖的 `org.kde.milou` 是独立上游仓库，本仓源码树里没有，因此新增 `third_party/milou`（tag `v6.2.91`）。
- 构建：`scripts/build-krunner.sh` 一条命令完成——milou（QML 模块 `org.kde.milou`，含 `ResultsModel`/`ResultsView`/`ResultDelegate`）→ `build-persist/milou`，再编 `bin/krunner` 与 5 个 runner 插件（`services`/`shell`/`places`/`bookmarks`/`sessions`），安装到 `kf6-install`：
  - `bin/krunner`
  - `lib/x86_64-linux-gnu/plugins/kf6/krunner/*.so`
  - `share/dbus-1/services/org.kde.krunner.service`（DBus 激活）
  - `share/kglobalaccel/org.kde.krunner.desktop`（供以后 kglobalaccel 注册 Alt+Space）
- 版本适配：milou 6.2.91 声明要求 KF6 ≥ 6.10.0，本前缀是 6.9.0；二者使用的 Runner/QML API 相同，构建脚本把下限改成 6.9.0，未升级任何系统库。
- 修掉一个真实 QML 缺陷：`RunCommand.qml` 的 `visible: runnerWindow.helpEnabled` / `checked: runnerWindow.pinned` 在 `runnerWindow` 尚未就绪时会抛 `TypeError: Cannot read property ... of null`；改为空值保护后 `plasmashell.log` 里 TypeError 归零（补丁 `patches/plasma-workspace-xinm-krunner-qml-guards.patch`）。
- 边界情况：没有窗口管理器时 KRunner 会被放在 (694,0)，搜索框被屏幕顶边裁切；会话脚本在截图前用 `xdotool windowmove` 把浮层放到 (694,300)，仅影响截图摆位，不改产品行为。KRunner 的窗口尺寸由 QML 内容决定（当前 532×80，一条结果时的高度）。
- 实拍验证（Xvfb 1920×1080，真实 plasmashell + 软件渲染，`plasmashell.log` 无 QML 报错）：`docs/screenshots/plasma-krunner.png` —— 输入 `chrom` 后显示 `Applications ▸ Chromium Browser ▸ Web Browser`，紫色 Fluent 圆角底、底部 XinM 面板与图标正常；`/tmp/xinm-krunner.txt` 记录窗口几何与 `krunner --list`（Bookmarks / Places / Applications / Desktop Sessions / Command Line / Activities 六个插件均加载）。
- 尚未做：KRunner 的 Alt+Space 全局快捷键要等 kglobalaccel；`activities` runner 走 DBus 需要 kactivitymanagerd 常驻（本会话里只报 ServiceUnknown，不影响本地 runner）。

仍未完成：KWin 未构建；Places 条目不能打开文件；原生 systemtray、kglobalaccel、Konsole 原生构建仍缺；Steam 客户端 UI 仍卡在 `steam_client_steamrt64` 解包（宿主每轮重置后 32 位依赖需重装）。

## 2026-12-12 进展：kglobalaccel 接入（Alt+Space 真正唤起 KRunner）

- 缺口定位：上一轮把 KRunner 编出来了，但它只能从命令行手工启动。全局快捷键服务 `org.kde.kglobalaccel` 完全缺失——`kf6-install/bin` 里没有任何 accel 进程，`libKF6GlobalAccel` 库在（6.9.0），守护进程不在。Plasma 6 里这个守护进程已从 plasma-workspace 拆到独立仓库 `plasma/kglobalacceld`，本仓源码树里没有。
- 构建：新增 `third_party/kglobalacceld`（tag `v6.2.91`）与 `scripts/build-kglobalaccel.sh`（clone → 把 KF6/ECM 下限 6.10.0 放宽到 6.9.0 → cmake/ninja/install → 补 DBus 服务文件 → `chmod +x` desktop → 打印版本）。产出 `lib/x86_64-linux-gnu/libexec/kglobalacceld` 与 X11 平台插件 `plugins/org.kde.kglobalacceld.platforms/KGlobalAccelDXcb.so`（23 个 ninja 步骤，XCB 后端已启用）。
- 两处真实缺陷（都已修，且都是“看起来能用其实不能用”的类型）：
  1. **KRunner 快捷键文件被 KDesktopFile 拒读**。`KGlobalAccelD` 用 `KDesktopFile` 读 `share/kglobalaccel/*.desktop`，该实现拒绝“非 root 所有且未置可执行位”的文件：日志 `Access to ".../org.kde.krunner.desktop" denied, not owned by root and executable flag not set.`。上游 `install(PROGRAMS ...)` 本来会带上执行位，是本仓 `build-krunner.sh` 手工 `install -m644` 丢掉了。现在按 755 安装（并在 `build-kglobalaccel.sh` 里对全部 desktop 兜底 `chmod +x`），该警告归零。
  2. **快捷键只“启动进程”不“显示窗口”**。`org.kde.krunner.desktop` 里 `DBusActivatable=True`，KIO 6.9 的 `DBusActivationRunner` 只发 `org.freedesktop.Application.Activate(QVariantMap)`，而 KF6 6.9 的 `KDBusServiceAdaptor` 期望 `(platformData, options)` 两个参数，DBus 回 `no slot matched`；KRunner 被拉起却收不到“显示”指令（日志 `Couldn't handle call to Activate`）。端口补丁把该 desktop 改成 `DBusActivatable=False`（`patches/plasma-workspace-xinm-krunner-desktop-launch.patch`），改由 `Exec=` 直接拉起：冷启动会 `toggleDisplay()` 出窗，已有实例时 `KDBusService::Unique` 把请求转发给运行中的进程显示，两条路径都实测通过。
- 会话接线：`share/dbus-1/services/org.kde.kglobalaccel.service`（上游只装 systemd unit 与 autostart，本环境没有 systemd），`run-xinm-plasma-xvfb.sh` 增加 `XDG_SESSION_TYPE=x11`（守护进程在 wayland 会话下直接 `return 0`），会话脚本在应用启动验证之后启动 `kglobalacceld`、等待注册、按 `xdotool key alt+space`，不再手工 `krunner "chrom"`。
- 边界情况：KRunner `setQuitOnLastWindowClosed(false)`，Esc 只是隐藏、进程还在，所以退出会话时按 `kf6-install/bin/krunner` 精确 pattern 清理；`KGlobalAccelD` 自身在 wayland 会话下 no-op；快捷键组件按 `storageId` 命名（`org.kde.krunner.desktop`），不按应用名。没有窗口管理器时 KRunner 首次贴顶 (694,0)，会话脚本摆到 (694,300)，且结果列表撑高后 PlasmaQuick 会重置位置，所以展开结果后要再摆一次（截图与记录的几何都取自摆放之后）。
- 实测证据（Xvfb 1920×1080，真实 plasmashell + 软件渲染，`EXIT=0`）：
  - `docs/screenshots/plasma-krunner.png`：仅按 Alt+Space，搜索框浮层在 (694,300) 出现（532×42，紫色 Fluent 圆角）；
  - `docs/screenshots/plasma-krunner-query.png`：键入 `chrom` 后 532×80，结果 `Applications ▸ Chromium Browser Web Browser`，底部 XinM 面板与壁纸正常；
  - `/tmp/xinm-kglobalaccel.txt`：组件列表含 `org.kde.krunner.desktop / KRunner`；`_launch` 快捷键三个序列 `[134217760, 150994993, 16777362]`，首项 134217760 = `Qt::AltModifier | Qt::Key_Space`，即 Alt+Space（另两个是 desktop 文件里的 Alt+F2、Search）；
  - `plasmashell.log` 的 `TypeError/ReferenceError` 计数 0，`kglobalacceld.log` 的 `denied` 计数 0。

仍未完成：KWin 未构建（无窗口管理，浮层只能手工摆位）；原生 systemtray、Konsole 原生构建仍缺；Places 条目不能打开文件；Steam 客户端 UI 仍卡在 `steam_client_steamrt64` 解包（宿主每轮重置后 32 位依赖需重装）。

## 2026-12-13 进展：Steam 客户端真实启动（官方 64 位 SteamRT3 + 登录窗）

- 关键转折：Steam 自带的 `steam.sh` 已经支持官方 64 位客户端 opt-in —— `STEAM_FORCE_CLIENT=steamrt64` 时它会 unset `STEAM_RUNTIME` 并直接 exec `steamrt64/steam`。这条路径不需要 32 位 supervisor，也不需要 qemu-i386。此前“32 位 futex 必挂”的判断仍然成立（`__kernel_vsyscall` 路径 ENOSYS），但只影响个别 32 位 helper（日志里还会出现一条 `Aborted`），客户端 UI 本身是 64 位、原生运行。
- 首次运行真实数据（24 分钟，全部原生）：manifest `steam_client_steamrt64` version 1794536281 → 下载 2.6GB `.zip.vz` 包 → 解包 1.1GB 到 `package/tmp`（13k+ 文件）→ `Installing update...` → `Verifying file sizes only` 通过 → 客户端重启进入 SteamRT3，出现登录窗。
- 三个真实缺陷（都已修，都是“跑起来却没窗口”的类型）：
  1. **LD_LIBRARY_PATH 污染压力容器**。Plasma 会话前缀的 `LD_LIBRARY_PATH` 被 pressure-vessel 原样带进容器（`--env-if-host=LD_LIBRARY_PATH=<KDE prefix>`），容器内解析到宿主 Qt/KDE 库，客户端 re-exec 后静默退出。修法：`ports/steam/scripts/xinm-steam-run.sh` 启动前 `unset LD_LIBRARY_PATH QT_PLUGIN_PATH QML2_IMPORT_PATH ...`。
  2. **FUSE 上的 `.ref` 锁死**。本机 `$HOME` 是 `hpvs_fs` FUSE 挂载；pressure-vessel 对 `steamrt64/pv-runtime/steam-runtime-steamrt/var/.ref` 做 `F_SETLKW`，内核里卡在 `fuse_setlk` 的 D 状态永不返回，容器起不来、客户端看起来“死了”。修法：把 `var/.ref` 换成指向 overlay（`/tmp/xinm-steam-pv-ref`）的符号链接，运行时本体不动。
  3. **单实例残留**。被杀掉的客户端/容器仍持有 `~/.steam/steam.pipe`，下一次启动在 re-exec 处静默退出。会话脚本在启动前清理 `steamrt64/steam`、`steamwebhelper`、`srt-*` 并删除 pipe。
- 桌面联调（真实 plasmashell + Xvfb + 软件渲染，`EXIT=0`）：`docs/screenshots/plasma-steam-login.png` —— XinM 紫色壁纸 + 底部 Fluent 圆角面板之上，Steam 700×440 “Sign in to Steam” 居中显示，账号/密码/Sign in 与 Steam Mobile 二维码都在；同一会话里开 kickoff、KRunner、kglobalaccel 的验证也照常通过。另有两张单会话证据：`steam-login-window.png`（纯 Xvfb 登录窗）、`steam-update-window.png`（首次 “Extracting package...”）。
- 仍未达成（硬边界）：登录、商店购买、下载游戏都需要用户本人的 Steam 账号、Steam Guard 与支付方式，环境里没有这些凭据，无人值守会话内无法完成。进入登录后的 store/library 也依赖账号。游戏运行还需要 i386 的 Vulkan/GL（`mesa-vulkan-drivers:i386` 等），且本机 32 位 futex 限制仍在，需要单独验证。
- 自查与复验（重要）：紧接着又跑了一轮端到端（run5），登录页出现了（窗口 `0x2200029`）但在 04:07:22 被 32 位 helper 的 `The futex facility returned an unexpected error code. Aborted` 连带关闭，12 秒延后截图落空。结论：客户端 UI 能起，但**稳定性仍受 32 位 helper 影响**（这正是本机 i386 futex 限制的残余影响）。已把会话脚本的截图等待从 12s 缩到 4s 尽早留证；后续要彻底稳定，需要给 pressure-vessel 的 i386 override 补 32 位 mesa，或屏蔽不需要的 32 位 helper。

## 2026-12-13 进展：（本轮）32 位 Vulkan 探测崩溃定位，登录页稳定性复测

- 复现：独立 Xvfb（`:108`）+ `dbus-run-session` 启动 RT3 客户端；登录页出现后，`console-linux.txt` 在 10:43:52 打印 `The futex facility returned an unexpected error code.` / `Aborted (core dumped)`，并伴随 `Vulkan missing requested extension`、`BInit - Unable to initialize Vulkan!`。
- 定位（不再靠猜）：把 core 文件设为可用后复现，`file ~/.steam/debian-installation/core` 的 ELF note 明确写着 `from '/home/user/.steam/debian-installation/steamrt64/../ubuntu12_32/vulkandriverquery'`，再配合 `strings` 中的 `/usr/lib/i386-linux-gnu/libc-2.31.so`，可以确定崩溃进程是 **32 位 Vulkan 探测程序**，不是客户端本体，也不是 `steamwebhelper`。
- 稳定性复测：崩溃后 10:44、10:47、10:52、10:55 四次检查，窗口 id 始终是同一个 `0x1c00015`（700×440 “Sign in to Steam” @ 610,320），页面既没有关闭也没有重建；`/tmp/steam-login-crop.png` 仍能正常截出账号/密码/二维码。也就是说，上一节里“登录页被 32 位 helper 连带关闭”的结论是误判：那次是截图时机与客户端 UI 重建叠加，探测程序 abort 本身不影响登录页。
- 修法：`ports/steam/scripts/xinm-steam-run.sh` 启动前 `ulimit -c 0`（探测程序仍会 abort，这是本机 i386 futex 限制决定的，无法在不改内核的前提下消除），避免每次启动在 1.2GB 客户端树里写几百 KB 的 core 文件。本轮用独立会话做了四个时间点的复核（10:44 / 10:47 / 10:52 / 10:55，窗口 id 均为 `0x1c00015`），把“页面还在”变成可核对的事实；会话脚本的自动复检留待下一轮接入。

## 2026-12-13 进展：（本轮）Konsole 24.08.3 原生构建完成并在 Plasma 会话出图

- 构建（原生，非替身）：`ports/kde/third_party/konsole`（v24.08.3）在 `/tmp/konsole-build`（overlay，避开 `hpvs_fs` 上 moc 的慢读）用 host Qt 6.8.3 + KF6 6.9 前缀配置（`BUILD_TESTING=OFF`、`WITH_X11=OFF`、`USE_DBUS=OFF`），`ninja konsole` 走完 178/178 个目标，产出 `bin/xmterm`（本树把 Konsole 的 `OUTPUT_NAME` 改成 `xmterm`，桌面项 `Exec=xmterm`）。
- 安装：`$PREFIX/bin/xmterm`、`libkonsoleapp/private.so.24.08.3` 装入 `$PREFIX/lib/x86_64-linux-gnu`、`org.kde.konsole.desktop` 与 hicolor 图标。库必须随二进制一起装：只拷可执行文件时它会经 RUNPATH 指向 `/tmp/konsole-build`，宿主重启后 `/tmp` 清空就起不来；`scripts/build-konsole.sh` 已把这一步固化。
- 真机出图：完整 plasmashell 会话（Xvfb :107、软件渲染、`EXIT=0`）里启动 `xmterm`，窗口 `14680077` 900×550 @ (120,120)，标题 `kde : sh — XMTerm`，终端内打印 `XinM Konsole` / `Linux 6.6.95.bck.4-rc5…` / `PATH: …/kf6-install/bin/xmterm`；截图 `docs/screenshots/plasma-konsole.png`。`/tmp/xinm-konsole.txt` 同时记录桌面项 `TryExec/Exec=xmterm`、`command -v xmterm` 命中前缀路径。
- 顺带修的两个真实缺陷：
  1. **前缀不在 PATH**：`run-xinm-plasma-xvfb.sh` 现在 `export PATH="$PREFIX/bin:$PATH"`。此前 desktop 项的裸 `Exec=xmterm|krunner` 会落到 `/usr/bin` 找不到而静默失败。
  2. **图标回退风暴**：首次映射窗口量到 **144 秒**才 `IsViewable`，strace 显示 20 秒内 20,159 次 `access()` 只在找 5 个图标（`edit-clear`、`edit-clear-locationbar`、`edit-clear-locationbar-rtl`、`edit`、`utilities-terminal`），原因是这些名字不在当前主题链里，KIconLoader 退化为遍历整棵 hicolor；`$HOME` 是 hpvs_fs（FUSE），每次 access 都是往返。给 `hicolor`/`XinM`/`breeze` 生成 `icon-theme.cache` 后同一窗口 **2 秒**映射。新增 `scripts/refresh-icon-cache.sh`（缺 `gtk-update-icon-cache` 时安全跳过），`build-konsole.sh` 安装完自动调用。
- 会话脚本：`xinm-plasma-session.sh` 增加 Konsole 段（`--separate -e sh -c …`，最多等 120 秒首映射，窗口摆到 120,120 后截图）；`run-xinm-plasma-xvfb.sh` 补 `SHELL=${SHELL:-/bin/bash}`，否则 Konsole 每个标签页打印 `Could not find '', starting /bin/bash`。
- 仍未完成：只构建了 `konsole` 目标，`konsolepart`、SSH/QuickCommands 插件与 KCM 未编；KRunner 段日志仍报 `Ctrl+Alt+T` 在 kglobalshortcutsrc 中重复（不影响 Alt+Space）；无窗口管理器，窗口位置仍靠 `xdotool windowmove` 摆放。

## 2026-12-14 进展：（本轮）原生 systemtray 接入，SNI 条目真实上屏

- 缺口定位：面板此前放的是 `org.xinm.status`，它只是一个画着铃铛的占位 plasmoid（compactRepresentation 里一张图标 + 空 MouseArea），既没有宿主注册也没有 SNI 模型。Plasma 6 的系统托盘由两部分组成：`org.kde.plasma.systemtray` 容器 applet（`applets/systemtray/container`）与 `org.kde.plasma.private.systemtray`（`applets/systemtray`，含 `SystemTray`/`StatusNotifierItemHost`/模型）；二者在本前缀里都没编过，`plugins/plasma/applets/` 目录甚至不存在。SNI 的 DBus 服务 `org.kde.StatusNotifierWatcher` 属于 plasma-workspace 的 `statusnotifierwatcher` kded 模块，同样未装。
- 构建：新增 `scripts/build-systemtray.sh`，在既有的 `build-persist/plasma-workspace` 里编四个目标并逐个执行子目录的 install 脚本（不走全局 `ninja install`：它会连带构建需要 `wayland-scanner` 的 Wayland helper，本机没有该工具）。产物：
  - `plugins/plasma/applets/org.kde.plasma.systemtray.so`（1,349,296 B，容器 applet）
  - `plugins/plasma/applets/org.kde.plasma.private.systemtray.so`（12,535,968 B）
  - `lib/x86_64-linux-gnu/qml/org/kde/plasma/private/systemtray/libsystemtrayplugin.so`（12,022,504 B）
  - `plugins/kf6/kded/statusnotifierwatcher.so`（2,100,144 B）
  - `share/plasma/plasmoids/org.kde.plasma.systemtray` 与 `.../org.kde.plasma.private.systemtray` 包
- 面板接入：`xinm-plasma-session.sh` 的 Panel 构造由 `kickoff + panelspacer + org.xinm.status + org.xinm.clock` 改为 `kickoff + panelspacer + org.kde.plasma.systemtray + org.xinm.clock`。占位铃铛不再出现在产品面板里，plasmoid 目录保留未删。
- 会话接线（本轮修掉的一个真实缺陷）：
  - 首轮（run8）watcher 确实起来了，但 `xinm-sni-test` 的 `KStatusNotifierItem` 打印 `env says KDE is running but SNI unavailable -- check KDE_FULL_SESSION and XDG_CURRENT_DESKTOP`，退回 XEmbed；而本前缀没有 `xembedsniproxy`，等于条目不可见。根因是顺序：原代码先等 `org.kde.StatusNotifierWatcher`、后调 `kded6.loadModule`，等待必然空转 15 秒，面板和客户端在 watcher 真正注册前就启动了。
  - 现在固定为：启动/唤醒 `kded6` → 等 `org.kde.kded6` → `loadModule statusnotifierwatcher` → 等 `org.kde.StatusNotifierWatcher` → 建面板 → 再起 SNI 客户端。run9/run10 里客户端的 SNI 回退警告归零。
  - 新增 `scripts/build-sni-test.sh`：用上游 `third_party/kstatusnotifieritem/tests/kstatusnotifieritemtest.cpp` 编出 `$PREFIX/bin/xinm-sni-test`，并安装专用图标 `xinm-sni-probe`（64×64 紫色圆角 `>_`，`tools/sni-probe/xinm-sni-probe.png`）。用通用 `utilities-terminal` 时托盘里同时有 klipper/通知/设备等多个条目，无法从截图上区分验证对象；专用图标让“哪个图标是测试条目”变成可核对的事实。
- 实拍验证（Xvfb 1920×1080、软件渲染、`EXIT=0`）：
  - `docs/screenshots/plasma-systemtray.png`：整桌面，底部 XinM 面板右侧出现托盘区；
  - `docs/screenshots/plasma-systemtray-panel.png`：面板局部 4×，从左到右为托盘展开按钮、紫色 `>_` 测试条目、剪贴板、通知、设备等条目，最右为 `03:04` 时钟；
  - `/tmp/xinm-systemtray.txt`：`IsStatusNotifierHostRegistered=(<true>,)`，`RegisteredStatusNotifierItems=(<[':1.15/StatusNotifierItem']>,)`，条目属性 `Id=xinm-sni-test`、`Title=DBus System tray test`、`IconName=xinm-sni-probe`、`Status=Active`，`GetConnectionUnixProcessID` 返回 3651（与 `xinm-sni-test` 的 pid 一致）；面板窗口 `1920x64+0+1016`。
- 边界情况：`xinm-sni-test` 自己会建一个 “System Tray Main Window”，截图前用 `xdotool windowunmap` 隐藏，只保留托盘图标；kded6 由 DBus 服务文件按需激活，重复启动会被单例挡住，脚本用 `Peer.Ping` 判断而不是无脑再起一个；会话结束时清掉 `SNI_PID`/`KDED_PID`。
- 仍未完成：`xembedsniproxy` 未构建，走 XEmbed 协议的老应用托盘图标仍不会显示；托盘里 klipper/通知/设备条目的图标在 XinM 主题下呈深色剪影（主题缺对应图标名，功能不受影响）；系统托盘的配置界面（KCM）未构建；Steam 自身的托盘图标尚未验证。

## 2026-12-14 进展：（本轮）xembedsniproxy 接入，旧式 XEmbed 托盘图标真实上屏

- 缺口定位：原生 systemtray 只实现 StatusNotifierItem；旧式应用（Qt5 XEmbed 托盘、GTK2、xchat/pidgin/tuxguitar 等）仍通过 `_NET_SYSTEM_TRAY_S0` + `SYSTEM_TRAY_REQUEST_DOCK` 注册。上一轮明确记录 `xembedsniproxy` 未构建，这类图标完全不可见。本轮把它作为独立桥接层接入，不改动 tray 容器和 SNI watcher。
- 构建：新增 `scripts/build-xembedsniproxy.sh`，在既有 `build-persist/plasma-workspace` 里编译 `xembedsniproxy` 目标并只执行 `xembed-sni-proxy/cmake_install.cmake`。产物 `$PREFIX/bin/xembedsniproxy`（3,897,904 B）与 `etc/xdg/autostart/xembedsniproxy.desktop`、`lib/systemd/user/plasma-xembedsniproxy.service`。依赖：`libxcb-xfixes0-dev`、`damage`、`composite`、`randr`、`shm`、`util`、`image`、`libxtst-dev`、`libx11-xcb-dev`，运行时还要 `libxcb-res0`；脚本在 `ldd` 发现缺失库时直接列出包名并非零退出。
- 测试客户端：新增 `tools/xembed-probe/xembed-probe.c` 与 `scripts/build-xembed-probe.sh`，编译 `$PREFIX/bin/xinm-xembed-probe`（17,296 B）。它是一个最小 Xlib 托盘客户端：`XGetSelectionOwner(_NET_SYSTEM_TRAY_S0)` → 创建 32×32 窗口 → 发送 `SYSTEM_TRAY_REQUEST_DOCK` → 等待 `XEMBED_EMBEDDED_NOTIFY`；带 `--check` 模式时只查询选择拥有人并立即退出，供会话脚本做真实就绪判断。
- 会话接线：`scripts/xinm-plasma-session.sh` 在 watcher 就绪后、创建面板之前启动 `xembedsniproxy`。就绪判断不能用 `xprop -root _NET_SYSTEM_TRAY_S0`：`KSelectionOwner` 只调用 `XSetSelectionOwner`，不会在根窗口写属性，首轮因此空等 60 秒并记录 `owner=none`（实际代理已可用）。改为循环调用 `xinm-xembed-probe --check`，用与真实客户端相同的 `XGetSelectionOwner` 判断；本轮最终会话记录 `owner=0xc0000c waited=2s`。
- 两个真实缺陷（均本轮修复）：
  1. **错误的就绪探针**：见上。`xprop` 永远返回空，导致每轮会话固定浪费 60 秒；探测客户端找到的 owner 却是 `0xa0000c`。现在会话用 `XGetSelectionOwner`，代理启动约 2 秒后即建面板。
  2. **纯色 XEmbed 图标被启发式蒙版吃掉**：代理的 `convertFromNative()` 对 24 位窗口做 `createHeuristicMask()`，首版探针整块 `#7C3AED` 背景被当成透明，托盘里只剩一个白色 `X`。改为 `#4C1D95` 外框 + `#7C3AED` 内场 + 白色 `X`，让外框被蒙版剔除、内场保留；截图里变成可辨认的紫色方块 `X`。
- QML 自查：systemtray 的 `main.qml` 在 `filterRowCallback` 里读取代理自身的 `sourceModel`，Qt 6.8 / Plasma 6.2 报 4 次 `KSortFilterProxyModel: Binding loop detected for property "sourceModel"`。改为根对象上的独立 `readonly property var trayModel: Plasmoid.systemTrayModel`，两个代理和回调都通过 `root.trayModel` 访问；补丁 `patches/plasma-workspace-xinm-systemtray-model.patch`，`build-systemtray.sh` 在源码未打补丁时自动应用。本轮最终会话该条警告计数从 4 降为 0。
- 实拍验证（Xvfb 1920×1080、软件渲染、`EXIT=0`，本轮最终会话）：
  - `docs/screenshots/plasma-xembed-tray.png`：整桌面，面板右侧同时有 SNI 测试条目和 XEmbed 桥接条目；
  - `docs/screenshots/plasma-xembed-tray-panel.png`：面板局部 4×，从左到右为展开按钮、`>_` SNI 测试条目、紫色 `X` XEmbed 条目、剪贴板、通知、设备、`11:25` 时钟；
  - `/tmp/xinm-xembed.txt`：`RegisteredStatusNotifierItems=(<[':1.16/StatusNotifierItem', ':1.26/StatusNotifierItem']>,)`，其中 `:1.26` 为 `Id/Title=XinM XEmbed Probe`、`Category=ApplicationStatus`、`Status=Active`、`WindowId=14680065`、`pid=uint32 5040`（与探针进程一致）；代理只提供 `IconPixmap`，没有 `IconName`，查询 `IconName` 返回 `UnknownProperty` 属预期；
  - `/tmp/xinm-xembedsniproxy.log`：`starting` → `Manager selection claimed` → `trying to dock window 14680065` → `adding damage watch`，无 warning/error；
  - `/tmp/xinm-plasmashell.log`：`TypeError/ReferenceError` 计数 0；systemtray `sourceModel` 绑定循环 0；仅剩 desktopcontainment 的 `minimumWidth` 循环 1 条，与托盘无关。
- 仍未完成：系统托盘 KCM 未构建；XEmbed 图标的点击/右键激活链只完成了代理侧 `Activate`/`ContextMenu` 实现验证，未做面板点击回灌测试；托盘里 klipper/通知/设备图标在 XinM 主题下仍是深色剪影；KWin 未构建；Konsole 其余目标与 Steam 账号/支付硬边界不变。

## 2026-12-14 进展：（本轮）XEmbed 图标点击回灌验证，补齐 ProvideXdgActivationToken

- 缺口定位：上一轮只证明了「代理 → 托盘」这一向：XEmbed 图标能被重新发布成 SNI 条目并上屏。反向的「面板点击 → 客户端」没有任何实测，而 xembedsniproxy 的 `Activate` 并不发 XEMBED 消息，它走 `sendClick()`，把按压/释放直接注入被嵌入窗口（Direct 模式）。这一环不验，等于托盘图标能看不能点。
- 本轮首个会话直接暴露一个真实故障：`xembedsniproxy` 启动即退出，`/tmp/xinm-xembedsniproxy.log` 只有 `error while loading shared libraries: libxcb-damage.so.0: cannot open shared object file`，`_NET_SYSTEM_TRAY_S0` 无拥有人（`owner=0x0`），整个 XEmbed 段被跳过。原因是本机每轮重置 `/usr`，上一轮装的 XCB 运行时库全部消失。会话此前只会记下 `owner=0x0`，看不出根因。
- 新增 `scripts/check-session-deps.sh`：预检 Xvfb、xdpyinfo、dbus-run-session、xdotool、import、gtk-update-icon-cache、python3+Pillow，并用带前缀 `LD_LIBRARY_PATH` 的 `ldd` 检查 `xembedsniproxy`、`xinm-xembed-probe`、`xinm-sni-test`、`xmterm`、`krunner` 的运行时库，逐条打印 `missing: <lib> -> apt-get install <pkg>` 与 `session-deps=ok|missing`。`run-xinm-plasma-xvfb.sh` 在 `dbus-run-session` 之前调用它，`--strict` 可改成非零退出。
- `scripts/xinm-plasma-session.sh`：启动代理前先 `ldd` 自查，缺库时写 `status=skipped reason=missing-libs libs=...` 到 `/tmp/xinm-xembed-owner.txt` 并跳过，不再留下含义不明的 `owner=0x0`；托盘截图之后调用点击回灌测试，结果写进 `/tmp/xinm-xembed.txt` 的 `== click test ==` 段。
- 测试客户端升级（`tools/xembed-probe/xembed-probe.c`，17,488 B）：`XSelectInput` 增加 `ButtonPressMask|ButtonReleaseMask`；第一次左键按下时把图标内场从 `#7C3AED` 改画成 `#A855F7`，并打印 `activated=1 press_count=1 button=1 at=x,y`，其余按键打印 `button_press=`/`button_release=`。这样「点击到达客户端」在日志里和截图里同时可核对。
- 新增 `scripts/xembed-tray-click-test.sh`：在面板底部条带里扫 `#7C3AED` 像素簇，按右到左的顺序点候选图标（托盘里 SNI 条目排在 XEmbed 桥接条目前面），直到探针记录到新的 `activated=1`；每次失败先按 Escape 关掉可能弹出的窗口，最多试 3 个候选。成功后截 `xinm-plasma-xembed-activated.png`、裁 8× `xinm-plasma-xembed-activated-icon.png`，并对图标中心 11×11 取均值判定是否变成亮紫（`b>=235 && r>=150 && g<=165`）。
- 第二个真实缺陷：每次激活日志都出现 `QDBusConnection: couldn't handle call to ProvideXdgActivationToken, no slot matched` / `Could not find slot StatusNotifierItemAdaptor::ProvideXdgActivationToken`。Plasma 6.2 的托盘在 `Activate` 之前会调用 SNI 的 `ProvideXdgActivationToken`（`applets/systemtray/statusnotifieritemsource.cpp`），而本树的 `xembed-sni-proxy`（6.2.91）adaptor XML 没有声明该方法。补上 `sniproxy.h/.cpp` 的 `SNIProxy::ProvideXdgActivationToken(const QString &token)`（保存 token 并 debug 输出）与 XML 方法定义，补丁 `patches/plasma-workspace-xinm-xembedsniproxy-activation-token.patch`（54 行），`build-xembedsniproxy.sh` 在 XML 未含该方法时自动 `patch -p1 -d third_party`。
- 依赖修复：重装 `libxcb-xfixes0-dev libxcb-damage0-dev libxcb-composite0-dev libxcb-randr0-dev libxcb-shm0-dev libxcb-util0-dev libxcb-image0-dev libxtst-dev libx11-xcb-dev` 与运行时 `libxcb-damage0 libxcb-composite0 libxcb-res0`；重编产物 `$PREFIX/bin/xembedsniproxy` 3,898,944 B，`ldd` 无缺失。
- 实拍验证（Xvfb 1920×1080、软件渲染、本轮最终会话 `EXIT=0`）：
  - `session-deps=ok`；`owner=0xc0000c waited=2s`；探针 `docked_window=0xe00001`；
  - 点击测试：`candidate_clusters=3`、`attempt=1 at=1693,1047`、`icon_at=1693,1047 attempts=1`、`probe_activated=yes`、`pixel_at_icon=173,96,247`、`status=activated`（面板局部实际有 3 个紫色簇：展开按钮、`>_` SNI 条目、`X` XEmbed 条目，脚本从右往左取到的是 `X`）；
  - 探针日志：`activated=1 press_count=1 button=1 at=1693,1047` 与 `button_release=1`，全局坐标与点击位置一致；
  - 代理日志：`Received xdg activation token ""` → `Received click 1 with passed x*y 1693 1047`，`ProvideXdgActivationToken` 的 3 条 D-Bus 报错归零；
  - `/tmp/xinm-plasmashell.log`：`TypeError`/`ReferenceError` 0，systemtray `sourceModel` 绑定循环 0，仅剩 desktopcontainment `minimumWidth` 循环 1 条；
  - 截图：`docs/screenshots/plasma-xembed-tray.png`（点击前）、`plasma-xembed-activated.png`（点击后）、`plasma-xembed-activated-icon.png`（8× 图标）、`plasma-xembed-activate-compare.png`（点击前后上下拼接）。
- 仍未完成：右键 `ContextMenu` 与中键 `SecondaryActivate` 回灌只走到代理侧实现，未做面板实测（右键会拉起 Plasma 的 SNI 上下文菜单包装，需要单独设计验证方式）；系统托盘 KCM 未构建；KWin 未构建；Konsole 仍只构建 `konsole` 目标；Steam 登录/购买/下载仍受账号与支付凭据硬边界限制。

## 2026-12-15 进展：（本轮）XEmbed 托盘右键/中键/滚轮回灌实测，修掉滚轮方向与 SNI 右键菜单两个真实缺陷

- 缺口定位：上一轮只验到左键 `Activate` 这一条反向路径。托盘把右键翻成 `ContextMenu`、中键翻成 `SecondaryActivate`、滚轮翻成 `Scroll`，这三条同样要经代理注入到被嵌入客户端；不验就等于「图标能点、其余按键不知道去哪」。
- 探针升级（`tools/xembed-probe/xembed-probe.c`，17,568 B）：按 1..7 分别计数，每次按压后打印 `summary left=.. middle=.. right=.. wheel_up=.. wheel_down=..`，并在图标底部一行画三枚白色标记（中键 / 右键 / 滚轮各一枚）。标记在 `y=23..25`，白色 `X` 字形止于 `y=21`，所以截图能独立于日志判断哪类事件到达。
- 点击测试脚本改名并扩展为 `scripts/xembed-tray-actions-test.sh`：先按像素簇找到 XEmbed 图标并用左键确认激活（保留原有候选重试与 Escape 兜底），再依次发中键、右键、滚轮上/下，每条都要求探针日志出现对应新行；右键后按 Escape 收起可能弹出的菜单，再测滚轮。结束后截 `xinm-plasma-xembed-actions.png` 与 8× `xinm-plasma-xembed-markers.png`，并对图标下方条带取亮像素数，确认代理重新发布的图标里确实带标记。
- 第一个真实缺陷：滚轮上/下到达客户端时是 **button 6/7（横向）**，不是 4/5。根因在 `SNIProxy::Scroll`：Plasma 托盘发的是 `"Vertical"`/`"Horizontal"`（首字母大写，见 `StatusNotifierItem.qml`），代理却和全小写 `"vertical"` 比较，判断失败后永远走横向分支。修法是改成大小写不敏感比较；顺带修掉同一函数里的第二个问题——滚轮注入事件的 `root_x/root_y` 一直是调用方传进来的 `0,0`，现在改为 `xcb_query_pointer` 取到的真实指针位置。补丁 `patches/plasma-workspace-xinm-xembedsniproxy-scroll.patch`（两处 hunk），`build-xembedsniproxy.sh` 检测到旧写法时自动应用；用原始文件做过 `patch --dry-run` 与逐字节比对，补丁能完整复现当前树。
- 第二个真实缺陷：右键 SNI 条目（`>_` 探针）日志报 `TypeError: Property 'showStatusNotifierContextMenu' of object org.kde.plasma.plasmoid/Plasmoid is not a function`，菜单不弹。根因：`SystemTray::showStatusNotifierContextMenu` 的 `Q_INVOKABLE` 首参是 `KJob*`，本移植没有安装注册 `KJob` 的 QML 模块，QML 无法封送该参数，方法对它不可见；同一对象上的 `popupPosition`、`systemTrayModel` 正常，所以左键与托盘内容不受影响。修法：签名改成 `QObject *job`，函数体内 `qobject_cast<Plasma5Support::ServiceJob *>`，补丁 `patches/plasma-workspace-xinm-systemtray-context-menu.patch`，`build-systemtray.sh` 自动应用。
- 新增 `scripts/tray-context-menu-test.sh`：在面板条带里取右起第二个紫色簇（最右是 XEmbed 图标，左边是 SNI 探针），右键后对 `xwininfo -root -tree` 做前后差分，统计新出现的顶层窗口，并算图标上方 380×280 区域的平均亮度，同时检查 plasmashell 日志里的同名 TypeError；截图 `xinm-plasma-tray-menu.png` 与 2× 局部 `xinm-plasma-tray-menu-crop.png`。会话脚本在托盘动作测试之后调用它，结果写入 `/tmp/xinm-xembed.txt` 的 `== tray context menu test ==` 段。
- 实拍验证（Xvfb 1920×1080、软件渲染、`EXIT=0`）：
  - 托盘动作：`candidate_clusters=3`、`attempt=1 at=1693,1047`、`pixel_at_icon=173,96,247`，`secondary=yes`、`context=yes`、`scroll_up=yes`、`scroll_down=yes`、`marker_pixels=24`、`status=actions-ok`；
  - 探针日志：`secondary_activate=1`、`context_menu=1`、`scroll=up`、`scroll=down` 各一条，滚轮两条的 `at=1693,1047`（坐标修复生效，修前是 `0,0`）；
  - 代理日志：`Received click 1/2/3` 带 `1693 1047`，`Received click 4/5` 带 `0 0`（代理侧参数本就如此，注入事件已用指针坐标）；
  - 右键菜单：`target=1663,1047`、`new_windows=1`、`region_brightness=77`、`qml_typeerror=0`、`status=menu-open`；截图里是 SNI 探针的完整菜单（Set needs attention / Set active / Set passive / Quit），说明 DBusMenu → QMenu 这条链通了；
  - 截图：`docs/screenshots/plasma-xembed-actions.png`、`plasma-xembed-markers.png`（三枚白色标记清晰可见）、`plasma-tray-sni-menu.png`、`plasma-tray-sni-menu-crop.png`，`plasma-xembed-tray.png` / `plasma-xembed-activated.png` / `plasma-xembed-activated-icon.png` 同轮刷新。
- 新发现、留到下一轮：Chromium 启动后 plasmashell 日志仍出现 1 条同款 `showStatusNotifierContextMenu ... is not a function`，时间戳（03:05:34）在应用启动阶段，晚于两次托盘右键（03:04，测试当时 `qml_typeerror=0`），更像是某个 delegate 被模型重建后迟到的 `job.finished` 回调；两次托盘右键本身均已验证通过，该残留正在定位。
- 仍未完成：系统托盘 KCM 未构建；KWin 未构建；Konsole 仍只构建 `konsole` 主目标；Steam 登录/购买/下载仍受账号与支付凭据硬边界限制。

## 2026-12-15 进展：（本轮）托盘右键迟到回调 TypeError 定位修复；顺带修掉让 Alt+Space 失效的平台插件

- 缺口定位：上一轮结尾记录「Chromium 启动后 plasmashell 仍出现 1 条 `showStatusNotifierContextMenu ... is not a function`，疑似 delegate 被模型重建后迟到的 `job.finished`」。本轮把它当作必须定位的可复现 bug，而不是留作观察项。
- 取证：在**已安装**的 `StatusNotifierItem.qml` 里临时插 4 处日志（`openContextMenu` 入口、`ContextMenu` 的 finished 回调、`Activate` 的 finished、`Component.onDestruction`），只改安装副本、不提交，跑一整场 Xvfb 会话。日志给出完整证据链：
  - `qml: XINMDBG destroy itemId=XinM XEmbed Probe` / `destroy itemId=xinm-sni-test`：托盘模型重建，两个 delegate 被销毁；
  - `qml: XINMDBG ctxmenu-finished itemId=undefined handler=undefined applet=org.kde.plasma.plasmoid/Plasmoid plugin=undefined icon=null`：销毁之后回调仍然执行，此时 attached property `Plasmoid` 已解析不到 SystemTray containment，求值成裸类型对象（`module/type` 正是错误信息里那个对象），`taskIcon` 为 null；
  - `StatusNotifierItem.qml:100: TypeError: Property 'showStatusNotifierContextMenu' of object org.kde.plasma.plasmoid/Plasmoid is not a function`；
  - 对照：同一场里 delegate 活着时打印的是 `applet=SystemTray(0x...) plugin=org.kde.plasma.private.systemtray`，说明对象本来是对的。
- 真因：`openContextMenu()` 里 `job.finished.connect(() => Plasmoid.showStatusNotifierContextMenu(job, taskIcon))` 的闭包生命周期长于它所属的 delegate。SNI 条目增删（启动应用、探针退出）都会让托盘重建 delegate，迟到的 `finished` 在已销毁的 QML 上下文里重新求值 attached property，于是拿到类型对象而不是 containment。
- 修法（不是把报错静音）：delegate 活着时先把 containment 解析成 `readonly property var trayPlasmoid: Plasmoid`；迟到回调先判 `!taskIcon || !trayPlasmoid` 直接返回——图标已经不存在，本来就没有可锚定的位置（C++ `showStatusNotifierContextMenu` 开头有同样的 `!statusNotifierIcon` 保护，这里只是让 QML 侧先走到同一个判断）。`onActivated` 的 libappindicator 回退同样加了 `taskIcon` 判空，避免在已销毁的 delegate 上再取 `model.Service`。补丁 `patches/plasma-workspace-xinm-systemtray-stale-job.patch`（3 hunk），`build-systemtray.sh` 以 `grep -q trayPlasmoid` 判据自动应用；用原始文件做过 `patch -p1 --dry-run` 与逐字节比对，补丁能完整复现当前树。
- 会话脚本新增整场 QML 审计：此前只在各测试自己的时间窗里 grep，迟到报错落不进窗口。现在 `xinm-plasma-session.sh` 结尾统计整份 `/tmp/xinm-plasmashell.log` 的 `TypeError` / `ReferenceError` / `Binding loop` 并写 `/tmp/xinm-qml-audit.txt`，把「这一场到底有没有 QML 报错」变成可核对的数字。
- 自查发现的第二个真实缺陷（与托盘无关，但会让上一轮的 KRunner 静默失效）：整桌复测里 `== krunner window == visible=none`，`kglobalacceld` 启动即报 `Could not find any platform plugin`。隔离复现（只起 Xvfb + kglobalacceld）后定位到：已安装的 `org.kde.kglobalacceld.platforms/KGlobalAccelDXcb.so` 与构建树产物 md5 不同，且内部没有 `{"platforms":["xcb"]}` 元数据——`KPluginMetaData::findPlugins()` 找到候选后 `checkPlatform()` 必然失败，daemon 拿不到任何抓键后端，所有全局快捷键变成空操作。把构建树里带元数据的 `KGlobalAccelDXcb.so` 装回去后，同一隔离脚本里 Alt+Space 立刻拉起 KRunner（窗口 `KRunner`）。修法：`scripts/build-kglobalaccel.sh` 安装后强制用构建树产物覆盖该插件，并 `grep -qa platforms` 校验元数据，缺失就以非零退出，不再让「装了但没后端」的状态静默通过。
- 实拍验证（Xvfb 1920×1080、软件渲染、`EXIT=0`，Chromium 真实启动 `window=20971523 pid=6561` 后继续跑完整场）：
  - 整场 QML 审计 `/tmp/xinm-qml-audit.txt`：`typeerror=0`、`referenceerror=0`、`bindingloop=1`（仅剩 desktopcontainment 的 `minimumWidth`，与托盘无关）；修前同一流程是 1 条 TypeError；
  - 托盘四种输入仍全过：`candidate_clusters=3`、`attempt=1 at=1693,1047`、`secondary=yes context=yes scroll_up=yes scroll_down=yes`、`marker_pixels=24`、`status=actions-ok`；
  - 右键菜单仍正常：`target=1663,1047`、`new_windows=1`、`region_brightness=77`、`qml_typeerror=0`、`status=menu-open`；
  - KRunner：`visible=20971544 name=KRunner geometry=WINDOW=20971544 X=694 Y=300 WIDTH=532 HEIGHT=80`，键入 `chrom` 后结果里出现 `Applications ▸ Chromium Browser`；`/tmp/run-final2.log` 里 `Could not find any platform plugin` 为 0 条；
  - 截图：`docs/screenshots/plasma-xembed-tray.png`、`plasma-xembed-activated.png`、`plasma-xembed-activated-icon.png`、`plasma-xembed-actions.png`、`plasma-xembed-markers.png`、`plasma-tray-sni-menu.png`、`plasma-tray-sni-menu-crop.png`、`plasma-krunner.png`、`plasma-krunner-query.png`。
- 仍未完成：系统托盘 KCM 未构建；KWin 未构建；Konsole 仍只构建 `konsole` 主目标；klipper/通知/设备条目图标在 XinM 主题下仍是深色剪影；Steam 登录/购买/下载仍受账号与支付凭据硬边界限制。

## 2026-12-15 进展（第二轮）：补上通知 applet，顺带验证托盘展开弹窗

- 起点：上一轮清理完托盘右键 TypeError 后，托盘里那枚「深色铃铛」其实不是图标，而是加载失败留下的错误通知。整桌截图里能看到 `Sorry! There was an error loading Notifications … module "org.kde.plasma.private.notifications" is not installed`。
- 真因：`org.kde.plasma.private.notifications` 不是独立的 QML 模块目录，而是 C++ applet 插件 `org.kde.plasma.notifications` 在构造时用 `qmlRegisterType` 注册的（`notificationapplet.cpp:51-66`）。这个前缀从来没编过该插件，`lib/x86_64-linux-gnu/plasma/applets/` 整个目录都不存在，所以 QML 包在、模块却永远找不到；plasmashell 也因此没能成为 `org.freedesktop.Notifications` 服务端，`notify-send` 直接没有接收方。
- 构建：该 applet 用 `qt_generate_wayland_protocol_client_sources`，构建树里 `Wayland_DATADIR` 当时为空，ninja 的依赖写成绝对路径 `/wayland.xml`。装 `libwayland-dev` `wayland-protocols`（补回 `wayland-scanner` 与 `/usr/share/wayland/wayland.xml`）后重跑 cmake 配置，`org.kde.plasma.notifications.so` 68 步链接完成。新增 `scripts/build-notifications.sh`：打补丁 → `ninja` → 用 `applets/notifications/cmake_install.cmake` 安装（不用全局 install，避免再拉进需要 wayland-scanner 的无关目标）→ 同步 `libnotificationmanager.so.6.2.91` → 校验 `ldd` 无 `not found` 且安装副本带两处 QML 修补。
- 顺带修的两个真实缺陷（都在 `patches/plasma-workspace-xinm-notifications-globals-guards.patch`、`…-toast-width.patch`）：
  - `Globals.qml:130` 只判了 `!plasmoid`，`:260` 直接把 `newPlasmoidItems[0].plasmoid` 解引用。单例在第一个 plasmoid 注册前就存在、托盘重建时又会短暂清空，于是每场都会抛 `Cannot read property 'screenGeometry' of null` 与 `Cannot read property 'plasmoid' of undefined`。补 `!plasmoid.containment` 判空、`plasmoid.containment &&` 短路，以及空列表返回 null。另外 `ratePlasmoids()` 里 `if (!plasmoidItem || plasmoidItem.plasmoid) return 0;` 是反的条件（下面立刻要用 `plasmoidItem.plasmoid`），改成 `!plasmoidItem.plasmoid`。
  - 吐司正文 `DelegatePopup.qml` 把宽度绑到 `scroll.contentItem.width`，而 ScrollView 的视口宽度又随滚动条可见性变化，滚动条可见性取决于正文高度，正文高度取决于宽度——每条通知都刷一条 `QML Body: Binding loop detected for property "width"`。改绑 `scroll.width`（由布局决定，不依赖内容），绑定循环消失且正文换行正常。
- 新增两个自检脚本，避免「看着正常」蒙混：
  - `scripts/notifications-test.sh`：先查 `org.freedesktop.Notifications.GetServerInformation` 是否由 Plasma 应答，再 `notify-send` 一条，按亮像素包围盒判断吐司真的画出来了（Plasma 默认把吐司放右下角，不再假设右上角），并统计 plasmashell 日志里模块缺失报错的条数。
  - `scripts/tray-expander-test.sh`：展开按钮从来没有被点过。它画在托盘最右、时钟左侧，是个前景色 chevron（紫色扫描扫不到），所以先按右半屏亮像素簇定位时钟，再左移 13px 得到箭头中心；点击后用「面板以上区域的像素差」判断弹窗是否打开（Plasma 的 AppletPopup 窗口在启动时就已存在，按窗口 id 差值会漏判），打开后再次点击同一位置确认能收起。
- 实拍验证（Xvfb 1920×1080、软件渲染、`EXIT=0`）：
  - 通知：`server_information=('Plasma', 'KDE', '6.2.91', '1.2')`、`module_missing_errors=0`、`toast_light_pixels=542`、`toast_bbox=1555,936..1868,967`、`status=notification-shown`；
  - 展开弹窗：`chevron_candidate=1851,1048`、`changed_pixels=2127 bbox=(1468,564,1912,1016)`、`popup_light_pixels=106`、再次点击后 `changed_pixels_after_toggle=780`、`status=popup-open-and-closes`；
  - 整场 QML 审计：`typeerror=0`、`referenceerror=0`、`bindingloop=1`（只剩 desktopcontainment 的 `minimumWidth`，与本轮无关）；修前同一流程是 2 条 TypeError + 2 条绑定循环；
  - 截图：`docs/screenshots/plasma-notifications.png`、`plasma-notifications-crop.png`、`plasma-tray-expander.png`、`plasma-tray-expander-crop.png`，并刷新 `plasma-systemtray.png`。
- 仍未完成：展开弹窗沿用上游 `Layout.minimumHeight: gridUnit * 24`，只有一个隐藏条目时也是一块 444×452 的空板，需要按行列数收窄；面板里的 symbolic 图标（铃铛、展开箭头、设备）仍是深色剪影，在深紫面板上几乎看不清；系统托盘 KCM、KWin、Konsole 其余目标、Steam 登录/购买仍未动。

## 2026-12-16 进展（第三轮）：深紫底上的黑字/黑图标与白菜单——kdeglobals 只写了方案名

- 起点（上一轮留下的三个视觉缺口）：展开弹窗标题 `Status and Notifications` 是纯黑 `(0,0,0)`，铃铛 / configure / pin 图标是 `(35,38,41)`（Breeze 浅色 symbolic 原色），面板上一排 symbolic 图标是深色剪影，SNI 右键菜单整块浅灰 `(244,245,245)`。这些在 `#2B1450` 深紫表面上全部不该出现。
- 根因一（Qt Quick / Kirigami 面）：会话的 `kdeglobals` 是 heredoc 写的，只有 `[General] ColorScheme=XinMPurple`。`assets/color-schemes/XinMPurple.colors` 的 `[Colors:Window] ForegroundNormal=252,252,252` 本身没问题，但前缀里没装 plasma-integration 的 KDE 平台主题插件，Qt 走内置 `QKdeTheme`：`readKdeSystemPalette()` 只读 kdeglobals 里的 `[Colors:Window] BackgroundNormal/ForegroundNormal`、`[Colors:View] …` 等显式键，不认识方案名；`KColorScheme` 的 `KColorSchemePrivate` 也只会从 kdeglobals 的 `[Colors:*]` 组读色，缺失就回退内置 Breeze Light 常量。于是所有 Qt Quick / Kirigami 面拿到的都是浅色板。
  - 修法：新增 `scripts/xinm-write-kdeglobals.sh <scheme.colors> <out-kdeglobals> [icon-theme]`——从 `.colors` 读 `ColorScheme=` / `Name=`，写出 `[General] ColorScheme=…`、`[Icons] Theme=XinM`、`[KDE] SingleClick=true`，用 awk 原样拷出 `[Colors:*]` / `[ColorEffects:*]` 段，最后自检 `[Colors:Window]` / `[Colors:View]` 的 `BackgroundNormal=` / `ForegroundNormal=` 存在，缺一项非零退出。`scripts/run-xinm-plasma-xvfb.sh` 的 kdeglobals heredoc 改为调用它。
- 根因二（KColorScheme 的消费者：Breeze QStyle 的 QMenu、KIconThemes 的图标着色）：这一层不看 `[Colors:*]`。`kcolorscheme/src/kcolorschememanager.cpp` 的 `KColorSchemeManager::init()` 读的是 kdeglobals 的 **`[UiSettings] ColorScheme=<.colors 的 [General] Name=>`**（`XinM Purple`），再到 `share/color-schemes/*.colors` 里按 `NameRole` 找文件，找到后 `activateSchemeInternal()` 设 `qApp` 属性 `KDE_COLOR_SCHEME_PATH` 并用该文件 `setPalette`。没有这个键就走 `automaticColorSchemePath()` → 系统偏好 → `BreezeLight`。`kcolorscheme/src/kcolorschemehelpers_p.h` 的 `defaultConfig()` 优先取 `KDE_COLOR_SCHEME_PATH`，所以 Breeze 风格（`KStatefulBrush(KColorScheme::View, …)`，`breezehelper.cpp` 的 `frameBackgroundColor = mix(Window, Base, 0.3)`）和 `KIconThemes` 的 `initThemeHelper()` 一直在用 Breeze Light 的 (239,240,241)/(255,255,255) → 菜单 (244,245,245)。
  - 取证：`strace -f -e trace=openat -k` 抓出打开 `…/share/color-schemes/BreezeLight.colors` 的调用栈 `KIconThemes initThemeHelper() → KColorSchemeManager::instance() → KColorSchemeModel → KSharedConfig::openConfig(绝对路径)`；隔离 QMenu 程序（`QApplication` + `QMenu`，`app.style()->objectName()=="breeze"`）里 `app.palette()` / `m.palette()` 已是深色，绘制仍是 `(244,245,245)`；在 kdeglobals 补上 `[UiSettings] ColorScheme=XinM Purple` 后同一程序菜单背景变成 `(38,23,66)`。`QT_STYLE_OVERRIDE=fusion` 本来就深，是 Fusion 不查 KColorScheme。
  - 修法：`xinm-write-kdeglobals.sh` 增写 `[UiSettings] ColorScheme=<Name>`（取 `[General] Name=`，缺省回退 `ColorScheme=` 名）并自检。`KColorSchemeModel` 用 KConfig 本地化读取 `Name`，所以顺手删掉 `assets/color-schemes/XinMPurple.colors` 里 52 行从 BreezeDark 拷来的 `Name[xx]`（它们还把紫色方案叫 "Breeze 深色"）；脚本遇到带 `Name[xx]` 的 .colors 直接拒绝，避免某语言环境下 KColorSchemeManager 对不上名而静默回退浅色。`.colors` 仍由会话脚本装到 `$PREFIX/share/color-schemes/`，`KColorSchemeModel` 才找得到。
- 根因三（symbolic 图标重着色没开）：`kiconthemes/src/kiconloader.cpp` 的 `createIconImage()` 只在 `theme()->followsColorScheme()` 为真时才 `processSvg()` 把 `<style id="current-color-scheme">` 的 `.ColorScheme-Text` 换成 `KIconColors` 传入的颜色，而 `followsColorScheme` 来自 `index.theme` 的 `FollowsColorScheme=true`——breeze / breeze-dark 都有，自建的 `assets/icons/XinM/index.theme`（`Inherits=breeze`）没有。修：加上 `FollowsColorScheme=true` 并装到前缀。独立 C++ 测试 `KDE::icon("notifications-symbolic", KIconColors{text=#fcfcfc})` 由 `#232629` 变 `(252,252,252)`；真实会话里展开弹窗的铃铛、configure、pin 与面板上一排 symbolic 图标全部变浅色。
- 防回归（两个测试脚本原来只判“有弹窗 / 有菜单”，浅色板照样能过）：
  - `scripts/tray-expander-test.sh` 新增 `popup_dark_ink_pixels`：在弹窗包围盒内缩 8px、且不越过 `panel_top` 的区域内数暗色墨迹（`r+g+b<96`；修前 1× 约 560 px，修后 2 px），>150 判 `status=failed reason=popup-uses-dark-ink`。内缩是为了避开圆角与弹窗阴影（它们本身接近黑），止于 `panel_top` 是为了避开面板带更暗的顶行——第一版没做这两条，把阴影与面板顶行算成 4124 个“暗墨迹”而误报。
  - `scripts/tray-context-menu-test.sh` 新增 `menu_light_pixels`（同一块区域里 `r+g+b>=645` 的像素数）：浅灰菜单整面 7000+，深紫菜单只剩文字/图标 160；≥2500 判 `status=menu-open-but-light-surface`。
  - `scripts/xinm-plasma-session.sh`：kickoff 菜单首次打开要建 QML 树并扫 .desktop，固定 `sleep 8` 偶发赶不上（本轮有一场 `xinm-plasma-kickoff.png` 拍到的桌面没有菜单）。改为最多 30 秒轮询：每 1 秒截一张，直到 (8,504)-(633,1008) 区域里 `#2B1450` 像素超过 50000（菜单面约 284k，壁纸为 0），结果写 `/tmp/xinm-kickoff.txt` 的 `kickoff_menu_surface=`（原先追加到 `/tmp/xinm-windows.txt`，会被文件末尾的 `xwininfo` 覆盖）。
- 实拍验证（Xvfb 1920×1080、软件渲染、`EXIT=0`，整场步骤全跑）：
  - 整场 QML 审计：`typeerror=0`、`referenceerror=0`、`bindingloop=1`（仍是 desktopcontainment 的 `minimumWidth`）；
  - 托盘动作：`candidate_clusters=2`、`attempt=1 at=1671,1047`、`secondary=yes context=yes scroll_up=yes scroll_down=yes`、`marker_pixels=24`、`status=actions-ok`；
  - SNI 右键菜单：`target=1641,1047`、`new_windows=1`、`region_brightness=42`（修前 77）、`menu_light_pixels=160`、`qml_typeerror=0`、`status=menu-open`；截图里菜单是 `(38,23,66)` 深紫底 + 浅色文字；
  - 展开弹窗：`changed_pixels=3383 bbox=(1468,564,1912,1016)`、`popup_light_pixels=711 popup_purple_pixels=0 popup_dark_ink_pixels=2`、`changed_pixels_after_toggle=712`、`status=popup-open-and-closes`；标题 `(252,252,252)`、行文字 `(154,143,171)`、铃铛 / configure / pin 均浅色；
  - 通知：`server_information=('Plasma','KDE','6.2.91','1.2')`、`module_missing_errors=0`、`toast_light_pixels=733 toast_purple_pixels=906`、`toast_bbox=1555,894..1868,967`、`status=notification-shown`；
  - kickoff：`xinm-plasma-kickoff.png` 拍到 All Applications 列表（深色搜索框、紫色选中行）；Places 页与 Favorites 页同轮刷新；Chromium 真实拉起 `window=20971523 name=New Tab - Chromium pid=9214`；KRunner `visible=20971544 name=KRunner`；Konsole `name=kde : sh — XMTerm`；
  - 截图（同轮刷新）：`docs/screenshots/plasma-tray-expander.png`、`plasma-tray-expander-crop.png`、`plasma-tray-sni-menu.png`、`plasma-tray-sni-menu-crop.png`、`plasma-systemtray.png`、`plasma-notifications.png`、`plasma-notifications-crop.png`、`plasma-kickoff-menu.png`、`plasma-kickoff-places.png`、`plasma-kickoff-favorites.png`、`plasma-krunner.png`、`plasma-krunner-query.png`、`plasma-konsole.png`、`plasma-xembed-*.png`。
- 仍未完成：展开弹窗最小尺寸仍沿用上游 `gridUnit * 24`（单条目时是一块 444×452 的空板）；系统托盘 KCM、KWin、Konsole 其余目标未构建；Places 打不开文件（无 Dolphin）；Steam 登录/购买仍受账号与支付凭据硬边界限制；git 里历史遗留的未跟踪项（`ports/kde/docs/icons-*` 等）未处理。

## 2026-12-16 进展（第四轮）：托盘展开弹窗按隐藏条目数收窄——单条目不再是 444×452 空板

- 起点：上一轮结尾列的头号缺口「展开弹窗最小尺寸仍沿用上游 `gridUnit * 24`（单条目时是一块 444×452 的空板）」。`plasma-tray-expander-crop.png` 里只有一行 `Notifications`，其余 400 多像素高全是空的深紫板。
- 根因（`ExpandedRepresentation.qml` + `HiddenItemsView.qml`）：
  - 根 `Item` 写死 `Layout.minimumWidth/Height: Kirigami.Units.gridUnit * 24`。`AppletPopup` 的 `LayoutChangedProxy` 读根 Item 的 `implicitWidth/Height`（无绑定的纯 Item 是 0，退到 200×200 兜底），再夹在 `minimumSize` 与 `maximumSize` 之间 → 无论隐藏几条都是 432×432 内容（窗口 444×452）。
  - `HiddenItemsView.qml` 里 `readonly property int columns: 2` 是 QML 自定义属性（Qt 6.8 的 `QQuickGridView` 没有 `columns` 属性，列数由 `cellWidth` 决定），而 `cellWidth: Math.floor(hiddenTasksView.availableWidth / columns)`——每格恒为可用宽度的 1/2，网格自己永远无法把弹窗变窄。
- 修法（`patches/plasma-workspace-xinm-systemtray-compact-expander.patch`，65 行；`scripts/build-systemtray.sh` 以 `hiddenWantedWidth` 为标记幂等应用；用 `cmake -P build-persist/plasma-workspace/applets/systemtray/cmake_install.cmake` 重装到前缀后 `cmp` 核对两个 QML 与源码一致）：
  - `HiddenItemsView.qml`：`readonly property int columns: count > 1 ? 2 : 1`——单条目一列（`cellWidth` 占满整行，像普通列表行），≥2 条两列。
  - `ExpandedRepresentation.qml`：`showingHiddenItems: !systemTrayState.activeApplet`；`hiddenColumns: hiddenLayout.columns`；`hiddenRows: Math.max(1, Math.ceil(hiddenLayout.itemCount / Math.max(1, hiddenColumns)))`；`hiddenGridHeight: hiddenRows * hiddenLayout.delegateHeight`；`hiddenWantedWidth: Math.max(trayHeading.implicitWidth + Kirigami.Units.smallSpacing, hiddenColumns * Kirigami.Units.gridUnit * 9)`（标题行不省略；两列时每列 9 gridUnit 容得下图示 + 标签）；`hiddenWantedHeight: trayHeading.implicitHeight + expandedRepresentation.spacing + hiddenItemsView.Layout.topMargin + hiddenGridHeight`；`contentMinWidth/Height` 夹在 `[gridUnit * 8 / gridUnit * 6, gridUnit * 24]` 内，`Layout.minimumWidth/Height` 与根 `implicitWidth/Height` **都**绑定该值，`systemTrayState.activeApplet` 非空（applet 页）时仍为上游 432×432。
  - 为什么两套都绑：`LayoutChangedProxy::minimumSize()` 决定 `setMinimumSize`（`updateMinSize()` 只会把窗口增长到 `max(size, minimum)`，不缩），`implicitSize()` 是 `updateSize()` 的 wanted 值（`resize(clamp(wanted, min, max))`，可增可缩，由 `implicitWidthChanged/implicitHeightChanged` 触发）。这样条目变少时窗口能缩回去，条目变多时即使 `AppletPopup` 从 applet 配置里恢复了旧的 `popupWidth/popupHeight`（`hideEvent` 每次都写回 config，`m_sizeExplicitlySetFromConfig` 后 `updateSize()` 直接 return）也不会裁切网格——最坏只是沿用偏大的记忆尺寸。未改 libplasma 的这层上游行为。
  - 边界：隐藏 0 条（expander 箭头本身不显示）按 1 行算；多到超过 24 gridUnit 时与上游一样封顶 432 并滚动；本地化后更长的标题走 `trayHeading.implicitWidth` 自然变宽，超过 432 才省略。
- 防回归（`scripts/tray-expander-test.sh`）：
  - 新增 `popup_size=WxH`（由 diff 包围盒算）与两条判据：`popup-not-compact`（`W > 400` 或 `H > 240`，上游 444×452 必挂）与 `popup-too-small`（`< 60×60`，防塌缩到看不见行）。
  - 打开判定阈值从 `changed_pixels >= 2000` 降到 `1200`：紧凑弹窗底色 `#261742` 与壁纸 `#2B1450` 的亮度差小于 diff 阈值 24，diff 只数文字 / 图标 / 圆角边框（1× 实测 2376 px）；点空时桌面区 diff 为 0。
- 实拍验证（Xvfb 1920×1080、软件渲染、`EXIT=0`，连续两场完全一致）：
  - 展开弹窗：`changed_pixels=2376 bbox=(1611,888,1897,1016)`、`popup_size=286x128`（上一轮 444×452）、`popup_light_pixels=711 popup_purple_pixels=0 popup_dark_ink_pixels=0`、`changed_pixels_after_toggle=712`、`status=popup-open-and-closes`；裁剪图里标题 `Status and Notifications` 未省略，一行铃铛 + `Notifications`，底部直接收口，不再有空板。
  - 其余托盘链路同场复测不变：托盘动作 `status=actions-ok`（`marker_pixels=24`）、SNI 右键菜单 `region_brightness=42 menu_light_pixels=160 status=menu-open`；
  - 整场 QML 审计：`typeerror=0`、`referenceerror=0`、`bindingloop=1`（仍只有 desktopcontainment 的 `minimumWidth`），`plasmashell.log` 里 0 条 `ExpandedRepresentation` / `HiddenItemsView` 相关消息；
  - 通知吐司 `toast_bbox=1555,894..1868,967 status=notification-shown`、kickoff `kickoff_menu_surface=yes`、Chromium `window=20971523 New Tab - Chromium`、KRunner `visible=20971544`、Konsole `kde : sh — XMTerm` 全部与上一轮一致；
  - 截图同轮刷新：`docs/screenshots/plasma-tray-expander.png`、`plasma-tray-expander-crop.png`、`plasma-tray-sni-menu(.png/-crop.png)`、`plasma-systemtray.png`、`plasma-notifications(.png/-crop.png)`、`plasma-kickoff-menu/-favorites/-category/-places.png`、`plasma-krunner(.png/-query.png)`、`plasma-konsole.png`、`plasma-xembed-*.png`、`plasma-app-launch.png`。
- 仍未完成：applet 页（点击隐藏行进入 `PlasmoidPopupsContainer`）没有自动化点击测试，本轮只按代码路径保持上游 432×432；多条目（2 列 / 多行）分支只做了表达式核对，会话里始终只有 `Notifications` 一个隐藏条目；系统托盘 KCM、KWin、Konsole 其余目标未构建；Places 打不开文件（无 Dolphin）；Steam 登录/购买仍受账号与支付凭据硬边界限制；git 里历史遗留的未跟踪项（`ports/kde/docs/icons-*`、`tools/rebuild-runtime-data.sh`）未处理。

## 2026-12-17 进展（第五轮）：托盘展开弹窗多条目（2 列 / 多行）实测——`itemCount` 读错模型属性，第二行被裁掉

- 起点：上一轮结尾列的缺口「多条目（2 列 / 多行）分支只做了表达式核对，会话里始终只有 `Notifications` 一个隐藏条目」。GitHub 5 个仓本轮 open issues 仍为 0。
- 测试夹具（新增 `tools/sni-passive-probe/sni-passive-probe.cpp` + `scripts/build-sni-passive-probe.sh`，装到 `$KF6_PREFIX/bin/xinm-sni-passive-probe`）：`KStatusNotifierItem` 的 DBus `Status` 属性是只读的（`org.kde.StatusNotifierItem.xml` 里 `access="read"`），旧的 `xinm-sni-test` 只能 `setStatus(Active)`，没法远程把图标变成 Passive；所以探针在自己的进程里 `new KStatusNotifierItem(id, &app)` 后 `setStatus(Passive)`，参数 `--count`（1..32，默认 1）、`--id-prefix`（默认 `xinm-sni`）、`--title-prefix`（默认同前缀）、`--icon`（默认 `xinm-sni-probe`）、`--status`（`passive` 默认 / `active` / `needsattention`），无窗口、只注册 SNI。连同默认的 Notifications plasmoid 共 4 条隐藏条目 → 2 列 × 2 行。
- `scripts/tray-expander-test.sh` 在单条目 pass 之后追加多条目 pass：起 3 个 Passive 探针，轮询 `org.kde.StatusNotifierWatcher` 确认 3 条都是 Passive，`sleep 5` 后截 BEFORE、点 chevron、`sleep 3` 截 AFTER；输出 `multi_changed_pixels` / `multi_bbox` / `multi_popup_size`（与单条目 `popup_size` 对比）/ `multi_popup_{light,purple,dark_ink}_pixels` / `multi_popup_bands`（亮像素水平带 = 标题 + 每行）/ `multi_popup_bottom_margin`（最后一条带到包围盒底的距离）；判据：`darkink>150` → `multi-popup-uses-dark-ink`、`light<60` → `multi-popup-has-no-glyphs`、`multi_w <= popup_w || multi_h <= popup_h` → `multi-popup-did-not-grow`、`W>400 || H>240` → `multi-popup-not-compact`、`bands<3` → `multi-popup-missing-rows`、`bottom_margin<3` → `multi-popup-row-clipped`；通过后再点一次 chevron，与 BEFORE 的 diff 必须 <1200（`multi_changed_pixels_after_toggle`），最后输出 `multi_status=popup-multi-ok rows=… size=…`。探针不存在则 `multi_status=skipped reason=probe-missing` 并 exit 0。
- 首场实测抓到真实 bug：`multi_popup_size=338x128`（与单条目 `286x128` 同高）、第二行图标被底边裁掉、右侧多出一条紫色滚动条，`status=failed reason=multi-popup-did-not-grow size=338x128 single=286x128`。
- 根因（前缀 QML 临时插桩 + 截断版会话反复验证）：`HiddenItemsView.qml` 的 `readonly property int itemCount: model.count` 读的是 KItemModels `KSortFilterProxyModel` 的 `count`（`Q_PROPERTY(int count READ rowCount NOTIFY rowCountChanged)`）。探针逐个注册时 GridView 自己的 `count` 立刻 1→2→3→4（`columns: count > 1 ? 2 : 1` 与 2×2 布局都对），`model.count` 却一直停在 1（连续 12 秒不刷新，直到探针退出触发 rowsRemoved 才变成 3→2→1）→ `ExpandedRepresentation.hiddenRows` 一直按 1 行算 → `contentMinHeight` 恒为下限 108（6 gridUnit）→ 窗口恒 120（内容 108 + padding 12），2 行需要的 `wantedH=116` 被裁。
  - 顺带核实 `AppletPopup` 这层没问题：`contentMinHeight` 一旦变成 116，`Layout.minimumHeight` → `updateMinSize()` → `QXcbWindow::setGeometry` → ConfigureNotify → `PlasmaWindow::resizeEvent` 在 1 ms 内把窗口 120→128、mainItem 108→116（窗口隐藏时同样生效；Qt 6.8 的 `QWindow::resize()` 走 `QPlatformWindow::setGeometry`，尺寸回调经 X11 ConfigureNotify 异步回来）。所以不需要动 libplasma，也不用重建它的构建树。
- 修法：`HiddenItemsView.qml` 的 `itemCount` 改绑 GridView 自身 `hiddenTasks.count`（实测与 GridView 中的 delegate 数同步 1→2→3→4）。`patches/plasma-workspace-xinm-systemtray-compact-expander.patch` 重新生成（65 → 79 行，仍是 `ExpandedRepresentation.qml` + `HiddenItemsView.qml` 两个文件，`patch -p1 -d third_party` 反向 dry-run 干净）；用 `cmake -P build-persist/plasma-workspace/applets/systemtray/cmake_install.cmake` 重装前缀后 `cmp` 核对两份 QML 与源码一致。`build-systemtray.sh` 的幂等标记仍是 `hiddenWantedWidth`，无需改动。
- 边界：单条目仍是 1 列 251×108 内容（6 gridUnit 下限兜底，窗口 263×120）；2–4 条两列：2–3 条 1 行 324×108、4 条 2 行 324×116；每多一行 `wantedH` +38，到 11 行（458）超过 24 gridUnit 上限 432 后与上游一样封顶并在 ScrollView 内滚动。`ExpandedRepresentation` 的 `backButton.visible` 与 `main.qml` 的 `expander.visible` 也读 `hiddenLayout.itemCount > 0`，改绑 GridView.count 后语义一致。
- 实拍验证（Xvfb 1920×1080、软件渲染、`EXIT=0`，整场步骤全跑）：
  - 单条目段与上一轮一致：`changed_pixels=2376 bbox=(1611, 888, 1897, 1016)`、`popup_size=286x128`、`popup_light_pixels=711 popup_dark_ink_pixels=0`、`changed_pixels_after_toggle=712`、`status=popup-open-and-closes`；
  - 多条目段：`multi_passive_registered=3`、`multi_changed_pixels=6335 multi_bbox=(1575, 880, 1913, 1016)`、`multi_popup_size=338x136 single_popup_size=286x128`（比单条目高 8 px）、`multi_popup_light_pixels=1252 multi_popup_purple_pixels=2025 multi_popup_dark_ink_pixels=0`、`multi_popup_bands=3 multi_popup_band_ys=893-908,935-956,980-991 multi_popup_bottom_margin=25`、`multi_changed_pixels_after_toggle=0`、`multi_status=popup-multi-ok rows=3 size=338x136`；`plasma-tray-expander-multi-crop.png` 里 2×2 四格完整（Notifications + Hidden Probe 1/2/3），无滚动条，仍是紫色 Fluent 圆角 + 浅色墨迹；
  - 整场 QML 审计：`typeerror=0`、`referenceerror=0`、`bindingloop=1`（仍只有 desktopcontainment 的 `minimumWidth`）；
  - 其余链路同场复测不变：托盘动作 `status=actions-ok`、SNI 右键菜单 `region_brightness=42 menu_light_pixels=160 status=menu-open`、通知 `status=notification-shown`（`toast_bbox=1555,894..1868,967`）、kickoff `kickoff_menu_surface=yes`、Konsole `name=kde : sh — XMTerm`、KRunner `visible=20971544`、Chromium `window=20971523 New Tab - Chromium`；
  - 截图同轮刷新：`docs/screenshots/plasma-tray-expander.png`、`plasma-tray-expander-crop.png`，新增 `plasma-tray-expander-multi.png`、`plasma-tray-expander-multi-crop.png`；其余 `plasma-tray-sni-menu(.png/-crop.png)`、`plasma-systemtray.png`、`plasma-notifications(.png/-crop.png)`、`plasma-kickoff-*.png`、`plasma-krunner(.png/-query.png)`、`plasma-konsole.png`、`plasma-xembed-*.png`、`plasma-app-launch.png` 同轮刷新。
- 仍未完成：applet 页（点隐藏行进入 `PlasmoidPopupsContainer`）没有自动化点击测试；系统托盘 KCM、KWin 未构建；Konsole 只构建 `konsole` 主目标（konsolepart / SSH / QuickCommands / KCM 未构建）；Places 打不开文件（无 Dolphin）；kglobalaccel 仅 `Alt+Space→KRunner`；Steam 停在登录页（缺账号与支付凭据）；git 里历史遗留的未跟踪项（`ports/kde/docs/icons-*`、`tools/rebuild-runtime-data.sh`）未处理。

## 2026-12-17 进展（第六轮）：托盘展开弹窗 applet 页实测——点击隐藏条目进入 PlasmoidPopupsContainer，完整表示与返回链路闭环

- 起点：上一轮结尾列的头号缺口「applet 页（点隐藏行进入 `PlasmoidPopupsContainer`）没有自动化点击测试」。GitHub 5 个仓本轮 open issues 仍为 0。
- 为什么要测：隐藏条目网格里有两类条目。SNI 条目点下去是激活/右键菜单（前几轮已覆盖）；Plasmoid 条目（Notifications）点下去走 `PlasmoidItem.onClicked → compactRepresentationItem 的 MouseArea.clicked()` → `root.expanded = true` → `hiddenInstantiator` 的 `onExpandedChanged` → `systemTrayState.setActiveApplet(applet,row)` → `ExpandedRepresentation.showingHiddenItems` 变假 → `contentMinWidth/Height` 回到 24 gridUnit（432），`PlasmoidPopupsContainer` 把 `fullRepresentationItem` 压进 StackView。这条点击、换页、返回、缩回、关闭的链路此前从未被点过。
- `scripts/tray-expander-test.sh` 在单条目 pass 之后追加 applet 页 pass：
  - 再点 chevron 打开紧凑弹窗（`APPLET_BASE`），按亮像素水平带找到第 2 条亮带（标题之下那一行）的中心 `1754,954` 并点击；
  - 打开判据：diff ≥1200；尺寸 400..520 × 400..540（applet 页保持上游 432×432 内容 + 12 padding = 444×444）；`dark_ink ≤150`、`light ≥200`、亮带 ≥2；
  - 标题判据：标题带做亮像素列聚类（间隔 >6 px 断开）。紧凑列表标题是 `Status and Notifications` + configure/pin，聚类 5 个、最左簇是单词 `Status`（44 px 宽）；applet 页标题是 `[返回箭头] [Notifications] [configure] [pin]`，要求聚类 ≥4、最左簇宽度 ≤14（实测 7 px）、第二簇宽度 ≥60（实测 85 px，即 `Notifications` 标题文本）；
  - 返回：点标题带最左簇中心（返回箭头 `1488,584`）；返回后判据改为几何/内容判据而不是与刚打开时逐像素相等——返回时 `HiddenItemsView.onVisibleChanged → layout.forceActiveFocus()`，GridView `onActiveFocusChanged` 把 `currentIndex` 置 0，第一行带 `#A855F7` 描边 + `#502781` 填充的焦点高亮（实测 538 个 `#A855F7` 像素），这是 Plasma 的键盘焦点行为；要求 diff ≥1200 且 60..400 × 60..240（紧凑）、`dark_ink ≤150`、`light ≥300`、亮带 ≥2；
  - 最后再点 chevron 关闭，与 BEFORE 的 diff 必须 <1200。
- 实测中还澄清了上一轮的一个读数：`popup_size=286x128` 的 diff 包围盒右/下边包含了 chevron 悬停 tooltip 的残影（x 1877..1896、y 1013..1015 一带，共约 712 px），弹窗真实边框是 263×120（内容 257×108 + 6 padding，与 `hiddenWantedWidth=251+6` 一致）；返回后 `applet_back_popup_size=263x120`、边框位置同样在 (1611,888)-(1874,1008)，证明 `AppletPopup` 确实缩回了紧凑尺寸（`Layout.minimum*` 先降、`implicit*` 后变时 `updateSize()` 才能用新下限把窗口夹回；若绑定求值顺序反过来，旧下限 444 会把窗口卡在大尺寸——本 pass 的 `applet_back_popup_size` 就是这条回归的守卫）。
- 边界：隐藏 0 条时无展开箭头；>1 条两列多行由多条目 pass 覆盖（本轮 `multi_status=popup-multi-ok rows=3 size=338x136` 不变）；SNI/无 `expanded` 表示的条目在 `setActiveApplet` 里早退（`preferredRepresentation == fullRepresentation`），不会进 applet 页；返回按钮的 `visible` 依赖 `activeApplet.expanded && hiddenLayout.itemCount > 0`，若正在展开的 Notifications 收到新通知转 Active 而离开 hiddenModel，`itemCount` 会归零导致返回箭头隐藏（上游条件，本轮未触发，是否改成只看 `activeApplet.expanded` 留待后续评估）。
- 实拍验证（Xvfb 1920×1080、软件渲染、`EXIT=0`，整场步骤全跑）：
  - 单条目段不变：`changed_pixels=2376 bbox=(1611, 888, 1897, 1016)`、`popup_size=286x128`、`popup_light_pixels=711 popup_dark_ink_pixels=0`、`changed_pixels_after_toggle=712`、`status=popup-open-and-closes`；
  - applet 页段：`applet_row_point=1754 954`、`applet_changed_pixels=4617 applet_bbox=1468,564,1912,1008 applet_popup_size=444x444`、`applet_light_pixels=473 applet_dark_ink_pixels=0 applet_bands=2`、`applet_heading_clusters=4 applet_back_icon_width=7 applet_title_width=85`、`applet_back_point=1488 584`、`applet_back_changed_pixels=11265 applet_back_bbox=1611,888,1874,1008 applet_back_popup_size=263x120`、`applet_back_light_pixels=749 applet_back_dark_ink_pixels=0 applet_back_bands=2 applet_back_highlight_pixels=538`、`applet_changed_pixels_after_close=777`、`applet_status=popup-applet-page-ok size=444x444 clusters=4 back_icon=7 title=85 back_size=263x120 highlight=538`；裁剪图里标题 `Notifications` + 返回箭头 + configure/pin、`Do not disturb` 开关行、勾选空态 `No unread notifications`，全部浅色墨迹在深紫面上；
  - 多条目段同轮复测不变：`multi_passive_registered=3`、`multi_changed_pixels=6335 multi_bbox=(1575, 880, 1913, 1016)`、`multi_popup_size=338x136 single_popup_size=286x128`、`multi_popup_light_pixels=1252 multi_popup_purple_pixels=2025 multi_popup_dark_ink_pixels=0`、`multi_popup_bands=3 multi_popup_band_ys=893-908,935-956,980-991 multi_popup_bottom_margin=25`、`multi_changed_pixels_after_toggle=0`、`multi_status=popup-multi-ok rows=3 size=338x136`；
  - 整场 QML 审计：`typeerror=0`、`referenceerror=0`、`bindingloop=1`（仍只有 desktopcontainment `main.qml:178` 的 `minimumWidth`）；
  - 其余链路同场复测不变：托盘动作 `status=actions-ok marker_pixels=24`（`secondary=yes context=yes scroll_up=yes scroll_down=yes`）、SNI 右键菜单 `region_brightness=42 menu_light_pixels=160 status=menu-open`、通知 `toast_bbox=1555,894..1868,967 status=notification-shown`、kickoff `kickoff_menu_surface=yes`、Konsole `name=kde : sh — XMTerm`、KRunner `visible=20971544`、Chromium `window=20971523 New Tab - Chromium pid=4428`；
  - 截图归档：新增 `docs/screenshots/plasma-tray-expander-applet.png`、`plasma-tray-expander-applet-crop.png`、`plasma-tray-expander-applet-back.png`（返回草图：紧凑弹窗 + 第一行紫色焦点描边）；其余 `plasma-tray-expander(.png/-crop.png)`、`plasma-tray-expander-multi(.png/-crop.png)`、`plasma-tray-sni-menu(.png/-crop.png)`、`plasma-systemtray.png`、`plasma-notifications(.png/-crop.png)`、`plasma-kickoff-*.png`、`plasma-krunner(.png/-query.png)`、`plasma-konsole.png`、`plasma-xembed-*.png`、`plasma-app-launch.png` 同轮刷新 21 张。
- 仍未完成：系统托盘 KCM、KWin 未构建；Konsole 只构建 `konsole` 主目标（konsolepart / SSH / QuickCommands / KCM 未构建）；Places 打不开文件（无 Dolphin）；kglobalaccel 仅 `Alt+Space→KRunner`；Steam 停在登录页（缺账号与支付凭据）；git 里历史遗留的未跟踪项（`ports/kde/docs/icons-*`、`tools/rebuild-runtime-data.sh`）未处理。

## 2026-12-17 进展（第七轮）：applet 页期间新通知到达的实测——toast 抢焦点关闭托盘弹窗；默认 `@other` 不进历史

- 起点：上一轮结尾留的边界「`backButton.visible` 依赖 `activeApplet.expanded && hiddenLayout.itemCount > 0`，若正在展开的 Notifications 收到新通知转 Active 而离开 hiddenModel，`itemCount` 归零会隐藏返回箭头（上游条件，未触发，留待评估）」。GitHub 5 个仓本轮 open issues 仍为 0。
- 诊断方法：往已安装前缀的 notifications `main.qml` 临时插 `console.log`（`effectiveStatus` / `unreadNotificationsCount` / `activeNotificationsCount` / `historyModel.count` / `lastRead` / `expanded`，外加 1.5 s 周期 tick 打印 `historyModel` 与 `Globals.popupNotificationsModel` 的计数与过滤配置）和 systemtray `main.qml` 的 `filterRowCallback`（hiddenModel / activeModel 每次重过滤的 `effectiveStatus`），再用截断版调试会话（约 60 s 一场）反复验证；跑完已恢复安装副本，`cmp` 核对与源码一致（`XINMDBG` 计数 0）。
- 关键发现一：没有 `desktop-entry` 的通知根本进不了历史。`libnotificationmanager/plasmanotifyrc` 默认 `[Applications][@other] ShowInHistory=false`；`NotificationFilterProxyModel::filterAcceptsRow` 把不可配置通知（无 desktop-entry、无 configure action）映射为假分类 `@other` → 被 `historyModel`（`blacklistedDesktopEntries=org.kde.drkonqi,vlc,org.kde.klipper,@other`）过滤掉。实测 tick：`hist=0/0 popup=1/1`（只有弹窗模型见到它），过期后 `hist=0/0`——`unreadNotificationsCount` 恒 0、`effectiveStatus` 恒 Passive。这就是上一轮 `notify-send`/gdbus 通知后画面零变化的原因。改发 `desktop-entry=org.kde.konsole`（前缀安装的 .desktop，非 NoDisplay）后 `hist=1/0`，通知进入历史（过期后 `exp=1`）。
- 关键发现二：page 打开时新通知到达，托盘弹窗会自己关闭——不会出现「困在 applet 页」。插桩顺序：`expanded=true`（点 Notifications 行）→ 发通知 → `expanded=false`（toast 窗口夺走键盘焦点；systemtray 的 AppletPopup `hideOnWindowDeactivate: !Plasmoid.configuration.pin` 为真 → 弹窗关闭 → `systemTrayState.expanded=false` → `activeApplet.expanded=false; activeApplet=null`）→ Notifications 的 `onExpandedChanged(false)` 执行 `historyModel.lastRead = undefined`（RESET 为当前时间）→ 该条通知 `date > lastRead` 为假（或悬停期间 `Globals.qml` 的 `onHoverEntered: model.read = true` 已把它标已读）→ `unreadNotificationsCount` 仍为 0、`effectiveStatus` 仍为 Passive。因此默认未固定弹窗时 `hiddenLayout.itemCount > 0` 这个上游条件在这条路径上不可达，`itemCount` 不会归零。
- 关键发现三：toast 落在右下角会盖住上一击的指针位置（1754,954 在 toast 框 1548,882..1913,1016 内）。`NotificationPopup.qml` 的 `Timer.running` 绑定 `!focusListener.containsMouse` → 悬停期间过期计时停摆且消息被标已读（实测 7 s 后仍 `popup=1/1 exp=0`）。测试里必须在发通知前/后先把指针停到 (900,400)，toast 才会在 4 s 后过期（`popup=0/0 exp=1`）。
- 代码改动（防御性，`patches/plasma-workspace-xinm-systemtray-compact-expander.patch` 重新生成 115 行，仍是 `ExpandedRepresentation.qml` + `HiddenItemsView.qml`；`cmake -P build-persist/plasma-workspace/applets/systemtray/cmake_install.cmake` 重装前缀，`cmp` 一致；`git -C third_party/plasma-workspace diff` 与补丁逐字节一致）：`ExpandedRepresentation.qml` 的 `backButton.visible` 去掉 `hiddenLayout.itemCount > 0`（只看 `systemTrayState.activeApplet && systemTrayState.activeApplet.expanded`）；`onClicked` 在 `hiddenLayout.itemCount > 0` 时照旧 `setActiveApplet(null)`，为空时改为 `systemTrayState.expanded = false` 关掉弹窗而不是切到空网格的「Status and Notifications」板。这样当隐藏列表在 applet 页保持打开时清空（固定弹窗、某个隐藏 SNI 条目转 Active 等路径），返回箭头仍在、点它能干净退出。
- `scripts/tray-expander-test.sh` 的 notify pass 按实测行为重写（并修正两条此前没生效的步骤）：
  - 打开基线前先把指针挪开 1 s，等 chevron 悬停 tooltip 淡出再截 `NOTIFY_BEFORE`（上一版基线带 tooltip 残影，框比 444×444 高 8 px）；
  - 开紧凑弹窗 → 点第 2 条亮带中心（`1754,954`）进 applet 页（原判据不变：clusters=4、back_icon=7、title=85）→ **先把指针停到 (900,400)** → gdbus `Notify`（`expire_timeout=4000`，hints `{'desktop-entry': <'org.kde.konsole'>}`）→ 2 s 后截 `notify` 图：与页面 diff 9766 px、页面标题带 clusters=3（<4：标题行已不在，弹窗已被 toast 关掉）；`notify-not-showing` / `applet-page-still-open-on-toast` 两条判据；
  - 再等 6 s（4 s toast 过期）截 `notify-settled` 图：与 `NOTIFY_BEFORE` diff 0 px、页面框内亮像素带 0（`notify-desktop-not-restored` / `notify-page-still-visible`）；
  - 再点 chevron：`notify-reopen` 图 2376 px、286×128 bbox（60..400×60..240 紧凑判据；`expander-dead-after-toast` / `expander-not-compact-after-toast`），再点一次关闭与基线 diff 712 px（<1200，`notify-expander-wont-close-again`）；`notify_status=popup-applet-notify-ok toast_changed=9766 toast_heading_clusters=3 settled_changed=0 settled_heading_clusters=0 reopen_changed=2376 reopen_size=286x128 closed_changed=712`。
- 实拍验证（Xvfb 1920×1080、软件渲染、`EXIT=0`，整场步骤全跑，r7e 场）：
  - 新增 notify 段如上；单条目段 `changed_pixels=2376 bbox=(1611, 888, 1897, 1016)`、`popup_size=286x128`、`changed_pixels_after_toggle=712`、`status=popup-open-and-closes`；applet 页段 `applet_status=popup-applet-page-ok size=444x444 clusters=4 back_icon=7 title=85 back_size=263x120 highlight=538`、`applet_changed_pixels_after_close=777`；多条目段 `multi_status=popup-multi-ok rows=3 size=336x136`（`multi_changed_pixels=5859 multi_bbox=(1575, 880, 1911, 1016)`，比上一轮 338×136 窄 2 px，是同轮基线 tooltip 残影减少所致）；
  - 整场 QML 审计：`typeerror=0`、`referenceerror=0`、`bindingloop=1`（仍只有 desktopcontainment 的 `minimumWidth`），`plasmashell.log` 0 条新增告警；
  - 其余链路同场复测不变：托盘动作 `status=actions-ok marker_pixels=24`、SNI 右键菜单 `region_brightness=42 menu_light_pixels=160 status=menu-open`、通知 `toast_bbox=1555,894..1868,967 status=notification-shown`、kickoff `kickoff_menu_surface=yes`、Chromium `window=20971523 New Tab - Chromium pid=10395`、KRunner `visible=20971544`、Konsole `kde : sh — XMTerm`；
  - 截图归档：新增 `docs/screenshots/plasma-tray-expander-applet-notify.png`（toast 在屏、applet 页已被关闭、面板 chevron 朝上）、`plasma-tray-expander-applet-notify-settled.png`（toast 过期后桌面还原）、`plasma-tray-expander-applet-notify-reopen.png`（chevron 重新打开紧凑弹窗 263×120）；其余 `plasma-tray-expander(.png/-crop.png)`、`plasma-tray-expander-applet(.png/-crop.png/-back.png)`、`plasma-tray-expander-multi(.png/-crop.png)`、`plasma-tray-sni-menu(.png/-crop.png)`、`plasma-systemtray.png`、`plasma-notifications(.png/-crop.png)`、`plasma-kickoff-*.png`、`plasma-krunner(.png/-query.png)`、`plasma-konsole.png`、`plasma-xembed-*.png`、`plasma-app-launch.png` 同轮刷新 31 张。
- 仍未完成：系统托盘 KCM、KWin 未构建；Konsole 只构建 `konsole` 主目标（konsolepart / SSH / QuickCommands / KCM 未构建）；Places 打不开文件（无 Dolphin）；kglobalaccel 仅 `Alt+Space→KRunner`；Steam 停在登录页（缺账号与支付凭据）；git 里历史遗留的未跟踪项（`ports/kde/docs/icons-*`、`ports/kde/tools/rebuild-runtime-data.sh`）未处理。

## 2026-12-18 进展（第八轮）：desktopcontainment 绑定循环清零；会话配置隔离让 Ctrl+Alt+T 真实拉起终端

- 起点：5 个仓 open issues 仍为 0。QML 审计只剩一类告警——`org.kde.desktopcontainment/contents/ui/main.qml:201` 的 `Layout.minimumWidth` 绑定循环；kglobalaccel 此前只实测过 `Alt+Space→KRunner`，`Ctrl+Alt+T` 从未验证。
- 绑定循环定位：内联的 `Layout.minimumWidth/minimumHeight/preferredWidth/preferredHeight` 绑定在 fullRepresentation 构造期间被布局查询，`preferredWidth()` 又读回 `fullRepresentationItem.folderViewLayer`（此时是 undefined），Qt 判定回环。上游 master 已改为在 `Component.onCompleted` 里用 `Qt.callLater` + `Qt.binding` 延迟安装；照此移植时第一版误加了第二个 `Component.onCompleted`（同一对象已有 configure 动作那个），QML 直接报 `Property value set multiple times`，桌面容器显示 “Sorry! There was an error loading Folder View.”——旧审计只看 TypeError/ReferenceError/binding loop，这类错误完全漏掉。合并进已有 handler 后正常。
- 连带加固：
  - `preferredWidth()/preferredHeight()` 增加 `!folderViewLayer` 判断，构造期不再读 undefined 的 `ready`；
  - 审计新增 `propertyredefined`（`Property value set multiple times`）与 `desktoploaderror`（`error when loading applet` 且路径含 `desktopcontainment`）。后者只统计容器本身：干净配置首启时 plasmashell 会先建默认面板，其中本移植没有的 applet（cameraindicator/clipboard/devicenotifier/keyboardlayout/…）会各报一条 `error when loading applet`，随后面板即被会话删除，属预期噪声；
  - 新补丁 `patches/plasma-desktop-xinm-desktopcontainment-layout-hints.patch`（53 行 / 1 文件），`git -C third_party/plasma-desktop apply --check --reverse -p2` 通过。
- Ctrl+Alt+T 定位：按键没反应不是 kglobalaccel 本身的问题，而是会话把宿主 `~/.config` 当成了自己的配置目录（`run-xinm-plasma-xvfb.sh` 里 `CONFIG="${XDG_CONFIG_HOME:-…}"`，而本机 `XDG_CONFIG_HOME=/home/user/.config`）。宿主 `kglobalshortcutsrc` 的 `[khotkeys]` 里有一条 `{4a5a58b2-…}=Ctrl+Alt+T,none,Launch Konsole`（另有 `{d03619b6-…}=none,none,搜索`）先占住了按键；khotkeys 服务在本移植里并不存在，于是成了死键。Konsole 自己的 `_launch` 因此拿到空按键：`allShortcutInfos` 显示 `keys=[] default=[201326676]`（201326676 = Ctrl|Alt|T）。把配置目录换成干净目录后 `keys=[201326676]`，`xdotool key ctrl+alt+t` 真实起窗（`kde : bash — XMTerm`）。
- 修复：`run-xinm-plasma-xvfb.sh` 的配置目录改为 `XINM_SESSION_CONFIG_HOME`（默认落在运行目录），忽略外部 `XDG_CONFIG_HOME`，注释写明原因（宿主快捷键库会劫持按键、本地 plasma 配置会让结果不可复现）。`xinm-plasma-session.sh` 的 kglobalaccel 段新增 Konsole 快捷键 pass：记录 `config_home`、`before_windows`、组件 shortcut infos；按键后轮询最多 120 s 等首启图标扫描；截图 `xinm-plasma-konsole-shortcut.png`；用 `_NET_WM_PID` + `windowclose` 关闭，再复核窗口已消失（`close=ok`），避免后面的 Konsole pass 复用旧窗口。
- 实拍（r8b 场，`EXIT=0`，Xvfb 1920×1080 软件渲染）：
  - 审计首次全 0：`typeerror=0 referenceerror=0 bindingloop=0 propertyredefined=0 desktoploaderror=0`；
  - 快捷键：`config_home=…/build-persist/xinm-plasma-runtime/config`、`before_windows=0`、`_launch` `[201326676]`、`status=shortcut-launched window=23068685 name=kde : bash — XMTerm pid=7194 close=ok`；
  - 其余链路不变：单条目 `changed_pixels=2376 popup_size=286x128`、applet 页 `size=444x444 clusters=4 back_size=263x120 highlight=538`、notify pass `toast_changed=9765 settled_changed=0 reopen_changed=2376`、多条目 `rows=3 size=336x136`、托盘动作 `status=actions-ok`、SNI 菜单 `region_brightness=42 status=menu-open`、通知 `toast_bbox=1555,894..1868,967 status=notification-shown`、kickoff `kickoff_menu_surface=yes`、Chromium `New Tab - Chromium`、KRunner `visible=20971544`、Konsole `kde : sh — XMTerm`；
  - 截图：新增 `docs/screenshots/plasma-konsole-shortcut.png`；其余 28 张同轮刷新（`plasma-kickoff-menu/-category/-favorites/-places`、`plasma-tray-expander*`、`plasma-notifications*`、`plasma-krunner*`、`plasma-konsole`、`plasma-xembed-*`、`plasma-app-launch` 等）。两张整屏副本（`plasma-xinm.png`/`plasma-xembed.png`）与既有 `plasma-notifications.png`/`plasma-xembed-tray.png` 重复，未入库。
- 仍未完成：系统托盘 KCM、KWin 未构建；Konsole 只构建 `konsole` 主目标（konsolepart / SSH / QuickCommands / KCM 未构建）；Places 打不开文件（无 Dolphin）；kglobalaccel 目前只覆盖 `Alt+Space→KRunner` 与 `Ctrl+Alt+T→XMTerm` 两个应用级动作，系统级动作（Meta 打开 kickoff、Ctrl+F12 显示桌面）未验证；Steam 停在登录页（缺账号与支付凭据）；git 未跟踪项（`ports/kde/docs/icons-*`、`ports/kde/tools/rebuild-runtime-data.sh`、`desktop` gitlink）未处理。

## 2026-12-19 进展（第九轮）：kglobalaccel 系统级动作——Meta / Alt+F1 打开 kickoff（无 KWin 回退），Ctrl+F12 发出显示桌面请求

- 起点：5 个仓 open issues 仍为 0。上一轮把应用级快捷键（Alt+Space→KRunner、Ctrl+Alt+T→XMTerm）都实测通了，剩下的 kglobalaccel 缺口是系统级动作：ShellCorona 注册在 `plasmashell` 组件里的 `activate application launcher`（`[16777250, 150994992]` = `Qt::Key_Meta`、`Alt+F1`）和 `show dashboard`（`[83886139]` = `Ctrl+F12`）。
- 复现：`allShortcutInfos` 里两条都已注册、默认值非空，但实测按 Meta / Alt+F1 时 kickoff 菜单区 (8,504)-(633,1008) 的 `#2B1450` 像素数 `before=0`、`after=0`，菜单没开；Ctrl+F12 也没有任何可见效果。
- 定位：`shell/shellcorona.cpp` 的 `ShellCorona::activateLauncherMenu()` 先 D-Bus 调 `org.kde.KWin /KWin activeOutputName()`，只有 `reply.isValid()` 才调 `activateLauncherMenu(screenName)`。本移植没有 KWin，`org.kde.KWin` 不在总线上（`NameHasOwner=false`），asyncCall 的回调落进空分支，请求被静静丢掉。上游 master 也是同一写法，这是「无 KWin 会话」特有的缺口。同一文件对「屏幕名解析不到」已有正确回退：`activateLauncherMenu(QString())`（`screenId=-1`）遍历所有 panel containment，找 `X-Plasma-Provides` 含 `org.kde.plasma.launchermenu` 的 applet（kickoff 就是）并 `Q_EMIT applet->activated()`，`PlasmoidItem` 收到 `Applet::activated` 后 `setExpanded()` 打开弹窗。
- 修复：回调的 `else` 分支调用 `activateLauncherMenu(QString())`。新补丁 `patches/plasma-workspace-xinm-shellcorona-launcher-fallback.patch`（8 行 / 1 文件，`git -C third_party/plasma-workspace apply --check --reverse -p2` 通过），重建 `build-persist/plasma-workspace` 的 `plasmashell`。注意：宿主 `/usr` 每轮重置，本轮 ninja 先报缺 `/usr/bin/wayland-scanner`（`libwayland-bin`）与 `/usr/lib/x86_64-linux-gnu/libxcb-randr.so`（`libxcb-randr0-dev` 等 XCB dev 包），补装后重编 56 个目标（FUSE 上约 25 分钟，Bash 工具单次上限 300 s，需要 `run_in_background` + 更长 `timeout`）。
- 实测（r9c 整场，最终提交脚本，`EXIT=0`，Xvfb 1920×1080 软件渲染）：
  - `('activate application launcher', ..., 'plasmashell', 'plasmashell', 'default', 'Default Context', [16777250, 150994992], [16777250, 150994992])`；`('show dashboard', ..., [83886139], [83886139])`；`kwin_owner=(false,)`；`_NET_SUPPORTING_WM_CHECK: not found.`；
  - `meta_before_pixels=0` → 按 `Super_L`（真实键盘 Meta/Windows 键发出的 keysym；`xdotool` 的 `Meta_L` keysym 不会被映射成 `Qt::Key_Meta`，按住 400 ms 也不触发，测这个快捷键别用 `Meta_L`）→ `meta_launcher_surface=yes pixels=254919`，截图 `docs/screenshots/plasma-meta-launcher.png`；Escape 关闭后 `meta_close_pixels=0`；
  - `Ctrl+F12` → `scripts/xinm-root-message-watch.py` 在根窗口抓到 `_NET_SHOWING_DESKTOP` 的 32 位 ClientMessage：`watch-match _NET_SHOWING_DESKTOP data=[1, 0, 0, 0, 0]`、`watch-summary seen=1`、`show_desktop_status=client-message-seen`。无窗口管理器响应它（`wm_check not found`），所以验证到的是「快捷键→动作→X11 请求」这段，真正的最小化窗口要等 KWin；
  - 同场其余链路全部复测通过：QML 审计 `typeerror=0 referenceerror=0 bindingloop=0 propertyredefined=0 desktoploaderror=0`；Ctrl+Alt+T `status=shortcut-launched`（`window=23068685 name=kde : bash — XMTerm pid=9682 close=ok`）；托盘单条目 `changed_pixels=2376 popup_size=286x128 popup_dark_ink_pixels=0 changed_pixels_after_toggle=712`；applet 页 `applet_changed_pixels=4617 applet_popup_size=444x444 clusters=4 back_icon=7 title=85 back_size=263x120 highlight=538`；notify `toast_changed=9765 toast_heading_clusters=3 settled_changed=0 reopen_changed=2376 reopen_size=286x128 closed_changed=712`；多条目 `multi_changed_pixels=5859 multi_popup_size=336x136 rows=3`；托盘动作 `status=actions-ok`；SNI 菜单 `menu-open`；通知 `toast_bbox=1555,894..1868,967 status=notification-shown`；kickoff `kickoff_menu_surface=yes`；Chromium `New Tab - Chromium`；KRunner `visible=20971544`；Konsole `kde : sh — XMTerm`。
  - 截图：新增 `docs/screenshots/plasma-meta-launcher.png`（Meta 打开的 kickoff，左下角启动器按钮为选中态），其余 28 张同轮刷新（`plasma-kickoff-*`、`plasma-tray-*`、`plasma-notifications*`、`plasma-krunner*`、`plasma-konsole*`、`plasma-xembed-*`、`plasma-app-launch`、`plasma-systemtray`）。
- 其他收尾：
  - 上一轮末尾的防御性收尾（`KS_SKIP` 跳过标记、`KS_PID` 数字校验通过才 `kill`）没有进入上一轮提交，本轮一并入库；
  - `scripts/check-session-deps.sh` 增加 python-xlib 检查；会话脚本在缺 python-xlib 时写 `show_desktop_status=skipped reason=no-python-xlib` 而不是静默没有结果；
  - 新增辅助脚本 `scripts/xinm-root-message-watch.py`：选 `SubstructureNotifyMask` 监听根窗口 ClientMessage，输出 `watch-ready` / `watch-match` / `watch-summary` 三行供 grep。
- 仍未完成：系统托盘 KCM、KWin 未构建；Konsole 只构建 `konsole` 主目标（konsolepart / SSH / QuickCommands / KCM 未构建）；Places 打不开文件（无 Dolphin）；`show dashboard` 的真实窗口最小化要等窗口管理器；kglobalaccel 其余系统级动作（`manage activities` Meta+Q、`stop current activity` Meta+S 等）未验证；Steam 停在登录页（缺账号与支付凭据）；git 未跟踪项（`ports/kde/docs/icons-*`、`ports/kde/tools/rebuild-runtime-data.sh`、`desktop` gitlink）未处理。

## 2026-12-19 进展（第十轮）：Konsole 次级目标构建与实测——`konsolepart` + Quick Commands / SSH Manager 插件入库，探针在真实会话里跑通并抓到两处安装缺口

- 起点：5 个仓 open issues 仍为 0。上一轮结尾列的缺口里「Konsole 只构建 `konsole` 主目标（konsolepart / SSH / QuickCommands / KCM 未构建）」列入本轮目标。
- 排查与选题：
  - Konsole 24.08.3 源码树里**没有 KCModule / KCM**（`grep -rn 'KCModule\|kcmutils' src` 无命中），设置界面是应用内 Configure 对话框，`kcmutils` 只是可选依赖；所以「KCM 未构建」对这个版本是空项，不是缺口，文档里写明。
  - 上游 `src/CMakeLists.txt` 用 `add_library(konsolepart MODULE Part.cpp settings/PartInfo.cpp settings/ProfileSettings.cpp delegates/ProfileShortcutDelegate.cpp)` 产出 `bin/konsolepart.so`（装到 `lib/x86_64-linux-gnu/plugins/kf6/parts/`）；两个插件目标 `konsole_quickcommandsplugin`、`konsole_sshmanagerplugin`（装到 `.../plugins/konsoleplugins/`）；`src/tests/demo_konsolepart` 需要 `BUILD_TESTING=ON`，本移植缓存里是 OFF，改为自带探针（见下）。
  - 上游 `desktop/CMakeLists.txt` 还装四样本移植脚本漏掉的文件：`share/kglobalaccel/org.kde.konsole.desktop`、`konsole.notifyrc` → `share/knotifications6/`、`konsolerun.desktop` → `share/kio/servicemenus/`、`org.kde.konsole.appdata.xml` → `share/metainfo/`；本轮一并补上。
  - 旧的 `build-konsole.sh` 开头有一段自动生成 `patches/konsole-feature-summary.patch` 的死代码（树已带改动时生成空补丁）；本轮把树里已有的品牌化改动导出为受版本控制的 `patches/konsole-xinm-xmterm-branding.patch`（107 行 / 5 文件：`CMakeLists.txt` 的 `feature_summary` 去 `FATAL`、`desktop/org.kde.konsole.desktop` 的 `Exec/TryExec/Name/StartupWMClass`→`xmterm`/`XMTerm`、`src/CMakeLists.txt` 的 `OUTPUT_NAME xmterm`、`src/main.cpp` 的 `KAboutData`、`src/session/SessionController.cpp` 的 `setComponentName("xmterm", i18n("XMTerm"))`），脚本改为按 `grep -q 'OUTPUT_NAME xmterm'` 幂等 `patch -p1` 应用。
- `scripts/build-konsole.sh` 改造：
  - 四个构建目标：`konsole konsolepart konsole_quickcommandsplugin konsole_sshmanagerplugin`，新增 `-DENABLE_PLUGIN_SSHMANAGER=ON -DENABLE_PLUGIN_QUICKCOMMANDS=ON`；`BUILD_DIR` 默认改回 `/tmp/konsole-build`，新增 `SRC` 变量可指向本地盘副本——工作区是 FUSE（目录 stat ~50 ms），在 `build-persist/konsole` 上跑 ninja 10 分钟才 40/202 步（预估 100+ 分钟），把源码与两个前缀复制到 `/tmp` 后重配 8 s + ninja **86 s 跑完 202 步**；本轮为提速用 `-DCMAKE_INSTALL_PREFIX=/tmp/kf6` 在副本前缀上构建并 `cmake -P .../cmake_install.cmake` 装入 `/tmp/kf6` 再 `install` 到真实前缀，因此 6 个产物（xmterm、两库、konsolepart.so、两插件）的构建期 RUNPATH 指向 `/tmp/kf6`，额外用 `patchelf --set-rpath` 改回 `$KF6_PREFIX/lib/x86_64-linux-gnu:$QT_PREFIX/lib`（cmake 的 `file(RPATH_CHANGE)` 因新路径过长报 "replacement path is too long"），`ldd` 全部 0 missing；脚本直接以真实前缀 configure 时构建期 RPATH 已指向真实前缀，无需补刀。
  - 安装新增：`plugins/kf6/parts/konsolepart.so`、`plugins/konsoleplugins/{konsole_quickcommandsplugin,konsole_sshmanagerplugin}.so`、`share/kxmlgui5/xmterm/` 下 `konsoleui.rc`/`sessionui.rc`/`partui.rc` 与一份 `xmtermui.rc`（= `konsoleui.rc`）、`share/kglobalaccel/org.kde.konsole.desktop`（**755**）、`share/knotifications6/konsole.notifyrc`、`share/kio/servicemenus/konsolerun.desktop`、`share/metainfo/org.kde.konsole.appdata.xml`。
- 探针（新增 `tools/konsole-part-probe/konsole-part-probe.cpp` + `scripts/build-konsole-part-probe.sh`，装到 `$KF6_PREFIX/bin/xinm-konsole-part-probe`，38056 字节）：
  - `KPluginMetaData::findPlugins("konsoleplugins")` 列出插件数量与每项 `id/name/version`，并 `KPluginFactory::loadFactory(meta)` 验证工厂能实例化（`factory=yes/no`）；
  - `KPluginMetaData::findPluginById("kf6/parts","konsolepart")` → `KParts::PartLoader::instantiatePart<KParts::ReadOnlyPart>(partMeta, nullptr, &window)`，把 `part->widget()` 放进普通 `QMainWindow`（900×560，标题 `XinM KonsolePart Probe`）；
  - `qobject_cast<TerminalInterface *>` 后 3 s `sendInput(--input)`（默认 `printf 'XINM-KPARTS-OK\n'` + 换行）、7 s 打 `terminalProcessId()` 与 `currentProfileName()`；`--hold-ms` 默认 20000、<1000 回落 20000；`--input` 缺省同上；退出码 0 成功 / 3 元数据缺失 / 4 实例化失败 / 5 无 widget；`-h/--help` 由 `QCommandLineParser` 提供。
- 会话测试段（`scripts/xinm-plasma-session.sh` 在 Konsole pass 之后新增 `XINM_KONSOLE_EXTRAS_TEST`，默认 1）：
  - 后台起探针 `--hold-ms 30000` → `xdotool search --onlyvisible --name "XinM KonsolePart Probe"` 轮询最多 90 s → 找到后 `windowsize 900 560` + `windowmove 120 120` + `sleep 12`（等 3 s 输入执行、7 s 读 pid 落盘）→ `import -window root "$SHOT_DIR/xinm-plasma-konsolepart.png"`；
  - 内联 python 裁 (120,120)-(1020,680) 数 r,g,b≥150 的 `part_light_pixels`；写 `/tmp/xinm-konsole-part.txt`：`== probe stdout ==`、`== window ==`（id/name/geometry）、`part_light_pixels=`、`== installed files ==`（ls 三个 .so）、`== probe stderr tail ==`；结束后 `kill $KPP_PID; wait`；探针不存在写 `probe missing at …`。
- 踩坑与修复（均为真实复现后定位）：
  1. **探针独立试跑 100 s 超时，停在 `instantiatePart` 不再输出**：宿主机无 strace/gdb，用 `/proc/<pid>/syscall` 读系统调用号 + `/proc/<pid>/mem` 读指针解出路径名——主线程卡在反复 `access()`：`…/icons/hicolor/<size>/<context>/edit-clear-locationbar-rtl.png`、`edit-clear`、`edit`、`go-up` 等组合。原因：独立启动时没设 `XDG_CURRENT_DESKTOP=KDE`，Qt 的 `QKdeTheme` 不启用，`QIcon::themeName()` 落回 `hicolor`（index.theme 的 `Directories=` 有上百个目录），Qt 图标引擎对查不到的名字在整个 hicolor 目录表上逐候选 `access()`，FUSE 上每次约 50 ms → 分钟级。会话里 `XDG_CURRENT_DESKTOP=KDE` + `kdeglobals [Icons] Theme=XinM`（继承 breeze）下 **14 s** 走完全程。另：找探针本体要用 `pgrep -x xinm-konsole-pa`（comm 截 15 字符），`pgrep -f` 会先抓到外层 bash。
  2. `kf.xmlgui: cannot find .rc file "partui.rc" for component "xmterm"`：Konsole 的 `desktop/konsole.qrc` prefix 是 `/kxmlgui5/konsole`（无 xmterm 资源），KF6 6.9 的 `kxmlguiclient.cpp` 查 `$XDG_DATA_DIRS/kxmlgui5/<componentName>/`；先按直觉装到 `share/kxmlgui6/xmterm/` 无效，改 `share/kxmlgui5/xmterm/` 后 partui/sessionui/konsoleui 三类警告消失。
  3. `kf.xmlgui: cannot find .rc file "xmtermui.rc" for component "xmterm"`（主程序）：`MainWindow.cpp:110` 的 `xmlFile = componentName() + "ui.rc"`，品牌化成 `xmterm` 后找的是 `xmtermui.rc`；把 `konsoleui.rc` 多装一份为 `share/kxmlgui5/xmterm/xmtermui.rc` 后消失。
  4. `kf.config.core: Access to "…/share/kglobalaccel/org.kde.konsole.desktop" denied, not owned by root and executable flag not set`：kglobalaccel 的 desktop 必须 `+x`（上游 `install(FILES)` 源文件本身带执行位），`install -Dm644` 改成 `-Dm755`。
- 实拍验证（r10y 整场，最终脚本，`EXIT=0`，Xvfb 1920×1080 软件渲染）：
  - KonsolePart 段：`konsoleplugins-count=2`、`konsoleplugin id=konsole_quickcommandsplugin name=Quick Commands version=24.08.3 factory=yes`、`konsoleplugin id=konsole_sshmanagerplugin name=SSH Manager version=24.08.3 factory=yes`、`konsolepart-meta=yes file=…/lib/x86_64-linux-gnu/plugins/kf6/parts/konsolepart.so`、`konsolepart-loaded=yes class=Konsole::Part`、`konsolepart-widget=yes`、`terminal-interface=yes`、`terminal-input-sent=yes`、`terminal-process-id=11028`、`terminal-profile=Built-in`；窗口 `id=20971527 name=XinM KonsolePart Probe geometry=WINDOW=20971527 X=120 Y=120 WIDTH=900 HEIGHT=560`、`part_light_pixels=4487`；`plasma-konsolepart.png` 里内嵌终端回显 `printf 'XINM-KPARTS-OK\n'` 并输出 `XINM-KPARTS-OK`；重跑后的 `run-r10y.log` 里已无 `partui.rc`/`xmtermui.rc`/`Access to` 三条警告；
  - 同场其余链路全部复测通过：QML 审计 `typeerror=0 referenceerror=0 bindingloop=0 propertyredefined=0 desktoploaderror=0`；Ctrl+Alt+T `status=shortcut-launched window=23068685 name=kde : bash — XMTerm pid=10816 close=ok`（`_launch [201326676]`）；xmterm 主程序 `name=kde : sh — XMTerm` 900×550；单条目 `changed_pixels=2376 popup_size=286x128 changed_pixels_after_toggle=712 status=popup-open-and-closes`；applet 页 `applet_status=popup-applet-page-ok size=444x444 clusters=4 back_icon=7 title=85 back_size=263x120 highlight=538`；notify `notify_status=popup-applet-notify-ok toast_changed=9763 settled_changed=0 reopen_changed=2376 reopen_size=286x128 closed_changed=712`；多条目 `multi_status=popup-multi-ok rows=3 size=336x136 multi_changed_pixels=5859`；托盘动作 `status=actions-ok`；SNI 右键菜单 `status=menu-open`；通知 `toast_bbox=1555,894..1868,967 status=notification-shown`；kickoff `kickoff_menu_surface=yes`；KRunner `visible=20971544`；Meta `meta_launcher_surface=yes pixels=254919 meta_close_pixels=0`；`show_desktop_status=client-message-seen`；
  - 截图归档：新增 `docs/screenshots/plasma-konsolepart.png`，其余 29 张同轮刷新（`plasma-konsole*`、`plasma-kickoff-*`、`plasma-tray-*`、`plasma-notifications*`、`plasma-krunner*`、`plasma-meta-launcher`、`plasma-app-launch`、`plasma-systemtray`、`plasma-xembed-*`），总计 46 张；`README.md` 的 Konsole 段、脚本清单同步更新。
- 边界：`konsolepart` 只通过自带的 KParts 探针验证（ReadOnlyPart → Konsole::Part → widget → TerminalInterface → 内嵌 shell 收发），没有其它 KParts 宿主（Dolphin/Kate 未构建）；Quick Commands / SSH Manager 只验证了元数据与 `KPluginFactory::loadFactory` 能实例化工厂，没有在 GUI 里打开它们的配置对话框；构建参数仍是 `WITH_X11=OFF -DUSE_DBUS=OFF`（无 DBus 相关 IPC）；libkonsole 的 RUNPATH 修正依赖 `patchelf`，脚本重编于 FUSE 路径时需手动或用 `SRC=/tmp/konsole-src` 加速。
- 仍未完成：系统托盘 KCM（KF6 托盘配置对话框未接）、KWin 未构建；Konsole 两插件的 GUI 对话框未做点击实测；Places 打不开文件（无 Dolphin）；`show dashboard` 的真实窗口最小化要等窗口管理器；kglobalaccel 其余系统级动作（`manage activities` Meta+Q、`stop current activity` Meta+S 等）未验证；Steam 停在登录页（缺账号与支付凭据）；git 未跟踪项（`ports/kde/docs/icons-*`、`ports/kde/tools/rebuild-runtime-data.sh`、`desktop` gitlink）未处理。

## 2026-12-19 进展（第十一轮）：系统托盘配置对话框实测——右键菜单补 containmentactions 构建，Entries 页图标缓存冻结与 KSortFilterProxyModel 绑定循环修复

- 起点：5 个仓 open issues 仍为 0。上一轮结尾列的缺口「系统托盘 KCM（KF6 托盘配置对话框未接）」列入本轮目标：把「右键托盘展开箭头 → Configure System Tray... → System Tray Settings 对话框 → Entries 页」整条链路在真实会话里点一遍，修掉沿途缺陷并固化为脚本。
- 第一处缺陷——右键没有任何菜单：前缀 `lib/x86_64-linux-gnu/plugins/plasma/` 下只有 `applets/` 与 `kcms/`，`containmentactions/` 目录不存在（`build-systemtray.sh` 只构建 applets 与 watcher）。面板/桌面的右键菜单由 `CurrentContainmentActionsModel` 加载 `org.kde.contextmenu` 等插件产生。本轮在 `build-persist/plasma-workspace` 里 ninja 构建 6 个插件（`org.kde.contextmenu / org.kde.applauncher / org.kde.paste / org.kde.switchdesktop / switchactivity / switchwindow`，连带 libtaskmanager，首次重跑 CMake 共 70 步约 22 分钟），新增 `scripts/build-containmentactions.sh`（构建 + 逐目录 `cmake_install.cmake` 装入前缀），安装后 `plugins/plasma/containmentactions/` 6 个 .so 就位。实测：右键展开箭头弹出深紫 QMenu 三行 `Configure System Tray…  Alt+D, Alt+S` / 分隔线 / `Add or Manage Widgets…  Alt+D, A` / `Show Panel Configuration  Alt+D, Alt+S`；右键面板空白两行（Add or Manage Widgets… / Show Panel Configuration）；点首项打开独立窗口 `System Tray Settings`（720×540）。
- 第二处缺陷——点开 Entries 分类后整个 plasmashell 冻结：主线程卡在 `access()`（`/proc/<pid>/syscall`=21、`wchan=request_wait_answer`、CPU 时间不增长、`gdbus evaluateScript` 超时、截图像素 diff 恒 0）。用 `/proc/<pid>/syscall` + `/proc/<pid>/mem` 读路径名，并给安装副本的 `PageRow.qml`/`ConfigEntries.qml` 临时插 `console.log` 定位：`PageRow.replace` 正常切到 ConfigEntries，冻结发生在该页 delegate 创建时——`Kirigami.Icon { source: model.decoration }` 对 SNI 条目的 `iconName`（`xinm-sni-probe-symbolic` 等非主题图标）调用 `QIcon::fromTheme`。
  - 根因（Qt 6.8.3 `qiconloader.cpp`）：`QIconCacheGtkReader` 只在 `icon-theme.cache` 有效（cache 的 mtime 不早于主题目录，也不早于 cache 里列出的每个子目录）时用哈希查询并在查不到时 `subDirs.clear()` 跳过扫描；cache 失效就按 `index.theme` 的 `Directories=` 逐目录 × .png/.svg 两次 `QFile::exists`。本机现状：hicolor 的 `index.theme` 列 649 个目录而前缀里只有 6 个 `NxN/apps` 目录（7 个图标文件：6 个尺寸的 utilities-terminal.png + 64x64/apps/xinm-sni-probe.png）；主题 cache 全部因目录 mtime 晚于 cache 而失效（hicolor 目录 12-14 03:02:31 > cache 03:02:21；XinM 12-16 03:00 > 12-14 03:02:22；breeze 12-14 03:02:22 > 12-13 19:57）；另外 `~/.local/share/icons/hicolor`（Steam/Wine 落的图标，无 index.theme、无 cache）也在 QIcon themeSearchPaths 里，同一 keyList 对每个 contentDir 都扫。FUSE 前缀上每次冷 `access()` 是往返，合计分钟级。
  - 修法：重写 `scripts/refresh-icon-cache.sh`——先用 python3 把每个主题 `index.theme` 中磁盘上不存在的目录从 `Directories=`/`ScaledDirectories=` 和 `[dir]` 段裁掉（hicolor 649→6、breeze 85→82、breeze-dark 85→82、XinM 4 项不变），再对 hicolor/XinM/breeze/breeze-dark 跑 `gtk-update-icon-cache -f -t -q`（幂等；第二次跑输出 `up to date`）。`run-xinm-plasma-xvfb.sh` 在写 kdeglobals 之后调用它（/usr 每轮重置，图标目录一被 touch cache 又会失效）。
- 第三处缺陷——`ConfigEntries.qml:60:13: QML KSortFilterProxyModel: Binding loop detected for property "sourceModel"`：`KSortFilterProxyModel.sourceModel` 直接绑定附加属性 `Plasmoid.configSystemTrayModel`，Qt 6.8 在建页时判回环。修法同 main.qml 的 `root.trayModel`：根加 `readonly property var configSystemTrayModel: Plasmoid.configSystemTrayModel`，proxy 改 `sourceModel: iconsPage.configSystemTrayModel`。补丁 `patches/plasma-workspace-xinm-systemtray-config-entries.patch`，`build-systemtray.sh` 按 `grep -q iconsPage.configSystemTrayModel` 幂等应用并重装（重装后安装副本与源码 `cmp` 一致，`XINM-DBG` 插桩已清零）。
- 新增测试 `scripts/tray-settings-dialog-test.sh`（`xinm-plasma-session.sh` 在 tray-expander-test 之后调用，结果进 `/tmp/xinm-xembed.txt` 的 `== tray settings dialog test ==` 段）：清理悬浮→从时钟字形推 chevron(1851,1048)→右键→与基线 diff 求 bbox（要求 ≥1500 px、宽≥100 高≥50 且贴右边缘、在面板上方）→点首项（bbox 左上 +40,+17）→`xdotool search --onlyvisible --name '^System Tray Settings$'` 等窗≤15 s→`windowmove 600 270`→`getwindowgeometry --shell` 读实际几何→截 General（对话框区 diff ≥20000）→点侧栏 Entries（`X+W*63/720, Y+H*100/540`）→每 0.5 s 截图轮询页面变化（对话框区与 General 图 diff ≥12000）计时 `entries_page_change_ms`（门槛 15000 ms）→`gdbus evaluateScript` 必须应答 → 截 Entries 图并统计文本带/亮像素 → `KSortFilterProxyModel: Binding loop detected` 计数必须 0 → 点 Cancel（`X+W*652/720, Y+H*518/540`）→ 窗消失且与基线 diff ≤2000。产出 `xinm-plasma-tray-settings-{menu,general,general-crop,entries,entries-crop}.png`。
- 实拍验证（r11b 整场，Xvfb 1920×1080、软件渲染、`EXIT=0`）：
  - Settings 段：`menu_changed_pixels=4801 menu_bbox=1637,987..1920,1080 menu_size=283x93`、`dialog_window=10485930`、`dialog_geometry=720x540+600+270`、`general_page_changed_pixels=21969`、`entries_item_at=663,370`、`entries_page_change_ms=2807`、`shell_responsive_after_entries=1`、`shell_ping_latency_ms=375`、`entries_page_changed_pixels=54852`、`entries_light_pixels=30775`、`entries_text_bands=13`、`binding_loop_warnings=0`、`cancel_button_at=1252,788`、`dialog_closed=yes`、`closed_changed_pixels=50`、`status=settings-dialog-ok`。crop 图：Search… 搜索框、列头 Entry/Visibility/Keyboard Shortcut、分类 Application Status（DBus System tray test、XinM XEmbed Probe）/ Hardware Control（Camera Indicator、Disks & Devices、Keyboard Layout）/ System Services（Clipboard、Input Method），每行图标+名称+紫色下拉（Shown when relev…）+快捷键控件+configure 按钮，底部 Always show all entries 与 OK/Apply/Cancel；General 页 4 个分类与 Panel icon size / spacing 控件。
  - 整场 QML 审计：`typeerror=0 referenceerror=0 bindingloop=0 propertyredefined=0 desktoploaderror=0`。
  - 其余链路同场复测不变：托盘动作 `status=actions-ok marker_pixels=24`（secondary=yes context=yes scroll_up=yes scroll_down=yes）、SNI 右键菜单 `region_brightness=42 menu_light_pixels=160 status=menu-open`、单条目 `changed_pixels=2376 bbox=(1611, 888, 1897, 1016) popup_size=286x128 changed_pixels_after_toggle=712 status=popup-open-and-closes`、applet 页 `applet_status=popup-applet-page-ok size=444x444 clusters=4 back_icon=7 title=85 back_size=263x120 highlight=538`、notify `notify_status=popup-applet-notify-ok toast_changed=9757 settled_changed=0 reopen_changed=2376 reopen_size=286x128 closed_changed=712`、多条目 `multi_status=popup-multi-ok rows=3 size=336x136 multi_changed_pixels=5859`、通知 `toast_bbox=1555,894..1868,967 status=notification-shown`（toast_light_pixels=733 toast_purple_pixels=906）、kickoff `kickoff_menu_surface=yes`、Chromium `New Tab - Chromium`、Konsole `kde : sh — XMTerm` 900×550、Ctrl+Alt+T `status=shortcut-launched window=23068685 name=kde : bash — XMTerm pid=13988 close=ok`、KonsolePart `konsoleplugins-count=2 konsolepart-loaded=yes terminal-process-id=14148 part_light_pixels=4501`、KRunner `visible=20971544`、Meta `meta_launcher_surface=yes pixels=254919 meta_close_pixels=0`、`show_desktop_status=client-message-seen`。
  - 截图归档：新增 `docs/screenshots/plasma-tray-settings-menu.png`、`plasma-tray-settings-general.png`、`plasma-tray-settings-general-crop.png`、`plasma-tray-settings-entries.png`、`plasma-tray-settings-entries-crop.png`；其余 31 张同轮刷新（`plasma-kickoff-*`、`plasma-tray-expander*`、`plasma-tray-sni-menu*`、`plasma-notifications*`、`plasma-krunner*`、`plasma-konsole*`、`plasma-meta-launcher`、`plasma-xembed-*`、`plasma-app-launch`、`plasma-systemtray`），总计 51 张。
- 其他收尾：`check-session-deps.sh` 增加 `notify-send`（`libnotify-bin`）检查——本轮宿主 `/usr` 重置后首场（r11a）`notifications-test.sh` 静默 `status=skipped reason=notify-send-missing`，补装后重跑 r11b 恢复 `status=notification-shown`。`build-systemtray.sh` 本轮重编 54 步（FUSE 上约 30 分钟；`timeout 600` 被打断一次后以 `timeout 2400` 续跑完成）。
- 边界与已知告警（非本轮引入、不进 QML 审计口径）：`ConfigEntries/ConfigGeneral.qml: Setting initial properties failed: ... does not have a property called cfg_xxx`（`AppletConfiguration.qml` 把 `cfg_` 前缀的属性也当 initial properties 传）、`Created graphical object was not placed in the graphics scene`（Kirigami PageRow `pageComp.createObject`）、`ConfigCategoryDelegate.qml:55 Unable to assign [undefined] to bool`、`kf.kirigami.platform: Failed to find a Kirigami platform plugin for style "Fusion"`（无 org.kde.desktop QQC2 style，控件走 Qt Fusion）。Entries 页下拉文字按列头宽度省略为「Shown when relev…」（同上游 `visibilityColumnWidth` 逻辑，未改）。Entries 页正文底色是 `[Colors:View]` 的 #1B1E20 深灰（列表区），Window 区仍是 #2B1450 深紫——与 Breeze 的 Window/View 配色分工一致。
- 仍未完成：配置对话框只自动化验证了 General→Entries 两页与 Cancel（Keyboard Shortcuts / About 页在手工探针里切过、脚本未覆盖）；系统托盘 KCM 其余配置保存/Apply 路径未点测；KWin 未构建；Konsole 两插件的 GUI 对话框未做点击实测；Places 打不开文件（无 Dolphin）；`show dashboard` 的真实窗口最小化要等窗口管理器；kglobalaccel 其余系统级动作（`manage activities` Meta+Q、`stop current activity` Meta+S 等）未验证；Steam 停在登录页（缺账号与支付凭据）；git 未跟踪项（`ports/kde/docs/icons-*`、`ports/kde/tools/rebuild-runtime-data.sh`、`desktop` gitlink）未处理。

## 2026-12-20 进展（第十二轮）：系统托盘配置对话框剩余页与 Apply 保存路径实测——showAllItems 落盘/面板重排/回退验证，测试脚本 appletsrc 分组解析与写入时序两处修复

- 起点：5 仓 open issues 仍为 0。上一轮结尾「配置对话框只自动化验证了 General→Entries 两页与 Cancel；Keyboard Shortcuts / About 页与 Apply 保存路径未点测」列为本轮目标。宿主 `/usr` 每轮重置：`check-session-deps.sh` 报缺 `notify-send` 与 `libxcb-damage0/libxcb-composite0/libxcb-res0/libxcb-record0`，`archive.ubuntu.com` 无应答，将 `/etc/apt/sources.list` 的 archive/security 源换成 `https://mirrors.aliyun.com/ubuntu/` 后 `apt-get update && apt-get install -y libnotify-bin libxcb-damage0 libxcb-composite0 libxcb-res0 libxcb-record0`，复检 `session-deps=ok`。
- `scripts/tray-settings-dialog-test.sh` 扩展（原 General→Entries→Cancel 流程不变，新增三段）：
  - 保存路径：Entries 页点页脚「Always show all entries」复选框（dialog 170,480）→ 截 `TOGGLED` 要求对话框区 diff ≥300 px（实测 1813）→ 点 Apply（581,519）→ 轮询 `$XDG_CONFIG_HOME/plasma-org.kde.plasma.desktop-appletsrc` 中 private.systemtray containment 的 `[General] showAllItems` 直到非 `unset`（0.25 s 间隔、上限 12 s，记 `showall_apply_wait_ms`），要求变为 `true` 且对话框仍打开 → 截 `applied` 图，面板条带（y=panel_top-8..1080，排除右端 90 px 时钟）与基线 diff 要求 ≥40 px 且 bbox 落在托盘区（实测 68 px @ 1605,1040..1619,1056 = Notifications 铃铛由隐藏弹窗进入面板）→ 取消勾选再点 Apply，轮询直到值不再是 `true`，要求回到 `false`/`unset`（实测 `unset`，键被删）且面板条带 diff ≤20 px（实测 0）→ 截 `restored` 图。
  - Keyboard Shortcuts 页：点侧栏（63,160）→ 0.5 s 轮询对话框区与 Entries 图 diff ≥12000 计时（门槛 15000 ms）→ 截 `shortcuts` 全图+裁剪图，统计正文亮像素（要求 ≥150）与文本带（要求 ≥1）。
  - About 页：点侧栏（63,225）→ 同法轮询（阈值 1500 px 增量）→ 截 `about` 图，亮像素 ≥400、文本带 ≥3；About 页 Apply/Cancel 隐藏，点回侧栏 Entries 要求画面回到 Entries 基线（diff=0）后再走原 Cancel 关闭断言。
  - 失败条件新增：`showall-not-saved`、`dialog-closed-on-apply`、`panel-not-relaid-out`、`showall-not-reverted`、`panel-not-restored`、`shortcuts-page-timeout/blank`、`about-page-timeout/blank`。
- 定位过程与两处修复（r12a 首跑 `status=failed reason=showall-not-saved`，但同场面板确实变化 68 px）：
  1. **测试脚本 appletsrc 分组解析错**：KConfig 组头 `[Containments][6][General]` 去掉外括号后是 `Containments][6][General`（最后一组没有右括号），原解析按 `Containments][6][General]`（带尾 `]`）取键永远取不到，命中 containment id=6 也一律报 `unset`。改为把组头内文按 `][` 切成路径元组（`("Containments","6","General")`）。用合成 appletsrc 做了单测（有键→`6 true`，无键→`6 unset`）。
  2. **写入时序竞态**：临时给已安装的 `AppletConfiguration.qml` 加 `console.warn("XINM-DBG ...")` 插桩（备份 `/tmp/AppletConfiguration.qml.r12.bak`，调试后恢复，`cmp` 与 `third_party/plasma-desktop/desktoppackage/contents/configuration/AppletConfiguration.qml` 一致、`XINM-DBG` 计数 0）证明 applyAction → saveConfig → `plasmoid.configuration.writeConfig()` 真的执行：`applyAction triggered isContainment=false`、`saveConfig ... hasCfgShow=true cfgVal=true showVal=false applet=SystemTray`、`save key showAllItems = true old=false`、`applyAction done shown=true`（第二次 Apply 后 false）；`showAllItems=true` 也确实落盘。后台 `stat` 轮询 watcher 记录：03:53:14 时 appletsrc 2488 字节、含 `showAllItems=true`，03:53:21 回退后 2470 字节、该键消失；面板 68 px 重排即来自 `SystemTraySettings` 收到 `configChanged`。r12a 固定 `sleep 2` 读盘时写入尚未落盘（另一次调试会话的 watcher 显示该次写入约在点击后 2.5 s 才完成），是边界竞态；改为 `wait_showall_change` 轮询后，debug 会话 r12f 与整场 r12b 首轮轮询即命中（`showall_apply_wait_ms=0`），断言不再依赖固定等待。
- 实拍验证（r12b 整场，`run-xinm-plasma-xvfb.sh`，Xvfb 1920×1080x24、软件渲染、`EXIT=0`、`session-deps=ok`）：
  - Settings 段：`menu_changed_pixels=4831 menu_bbox=1637,987..1920,1080 menu_size=283x93`、`dialog_window=10485933`、`dialog_geometry=720x540+600+270`、`general_page_changed_pixels=21969`、`entries_item_at=663,370`、`entries_page_change_ms=2751`、`shell_responsive_after_entries=1`、`shell_ping_latency_ms=499`、`entries_page_changed_pixels=54852`、`entries_light_pixels=30775`、`entries_text_bands=13`、`binding_loop_warnings=0`、`showall_checkbox_at=770,750 apply_button_at=1181,789`、`showall_toggle_changed_pixels=1813`、`showall_apply_wait_ms=0`、`config_containment=6 showall_after_apply=true`、`dialog_open_after_apply=yes`、`apply_panel_changed_pixels=68 apply_panel_bbox=1605,1040..1619,1056`、`showall_revert_wait_ms=0`、`showall_after_revert=unset`、`revert_panel_changed_pixels=0`、`shortcuts_item_at=663,430 about_item_at=663,495`、`shortcuts_page_change_ms=1072`、`shortcuts_page_changed_pixels=56727`、`shortcuts_light_pixels=2990`、`shortcuts_text_bands=3`、`about_page_change_ms=1082`、`about_page_changed_pixels=26273`、`about_light_pixels=3404`、`about_text_bands=8`、`back_to_entries_changed_pixels=0`、`binding_loop_warnings_after_pages=0`、`cancel_button_at=1252,788`、`dialog_closed=yes`、`closed_changed_pixels=152`、`status=settings-dialog-ok`。截图目检：Keyboard Shortcuts 页 = 深紫底 + 标题「Keyboard Shortcuts」+ 说明「This shortcut will activate the applet as though it had been clicked.」+ 一行快捷键编辑控件（显示「None」+ 清除按钮），侧栏该行紫色高亮；About 页 = System Tray 应用图标 + 名称、Copyright（kde.org/plasma-desktop、License: GPL-2.0+）、Authors（Marco Martin）、Report a Bug 按钮，侧栏 About 紫色高亮；applied 面板条带最左多出白色 Notifications 铃铛，restored 回到基线无铃铛。
  - 整场回归：QML 审计 `typeerror=0 referenceerror=0 bindingloop=0 propertyredefined=0 desktoploaderror=0`；`notifications status=notification-shown`、`konsole shortcut status=shortcut-launched name=kde : bash — XMTerm`、XMTerm 900×550、`konsoleplugins-count=2 konsolepart-loaded=yes terminal-process-id=11435 part_light_pixels=4545`、KRunner 窗口 `20971544`、Ctrl+F12 `show_desktop_status=client-message-seen`、Meta `meta_launcher_surface=yes pixels=254919 meta_close_pixels=0`、Chromium `New Tab - Chromium`、kickoff `kickoff_menu_surface=yes`、XEmbed 托盘动作 `status=actions-ok`、SNI 右键菜单 `status=menu-open`、单条目/多条目/applet 页/notify 各 `status=…-ok` 均与上一轮一致。
  - 截图归档：新增 `docs/screenshots/plasma-tray-settings-shortcuts.png`、`plasma-tray-settings-shortcuts-crop.png`、`plasma-tray-settings-about.png`、`plasma-tray-settings-about-crop.png`、`plasma-tray-settings-applied.png`；同轮刷新 25 张整场截图（含 `plasma-tray-settings-{menu,general,general-crop,entries,entries-crop}.png`），总计 56 张。
- 边界与仍未完成：配置对话框现覆盖 General / Entries / Keyboard Shortcuts / About 四页、Apply 落盘（showAllItems true→面板重排→取消勾选 Apply 删键→面板复原）与 Cancel 关闭；仍未点测 OK 按钮的关闭+保存路径、Keyboard Shortcuts 页真正录制一个非空快捷键（捕获流程）、About 页 Report a Bug 链接。其余长期缺口同上轮：KWin 未构建；Konsole 两插件 GUI 对话框未点测；Places 无 Dolphin；`show dashboard` 真实最小化需 WM；kglobalaccel 其余系统级动作未验证；Steam 停在登录页；XinM-Packages/catalog.json `"apps": []`；git 未跟踪项（`ports/kde/docs/icons-*`、`ports/kde/tools/rebuild-runtime-data.sh`、`desktop` gitlink）未处理。

## 2026-12-20 进展（第十三轮）：配置对话框 OK 保存并关闭路径 + Keyboard Shortcuts 页真实录制快捷键（KGlobalAccel 注册/释放）

- 起点：5 仓 open issues 仍为 0。上一轮结尾列出的缺口「仍未点测 OK 按钮的关闭+保存路径、Keyboard Shortcuts 页真正录制一个非空快捷键（捕获流程）」为本轮目标。宿主 `/usr` 每轮重置：`check-session-deps.sh` 报缺 `notify-send` 与 `libxcb-damage0/libxcb-composite0`，按上轮方法把 apt 源换成 `https://mirrors.aliyun.com/ubuntu/` 后安装 `libnotify-bin libxcb-damage0 libxcb-composite0 libxcb-res0 libxcb-record0`，复检 `session-deps=ok`。
- 源码侦察（未改上游代码，只改测试与会话接线）：
  - `ConfigurationShortcuts.qml` 的 `saveConfig()` 为 `Plasmoid.globalShortcut = button.keySequence`；`AppletConfiguration.qml` 的 `saveConfig()` 在 `writeConfig()` 之后调用当前页的 `saveConfig()`。OK 按钮触发 `acceptAction`：先 `applyAction.trigger()`（保存并把 Apply 置灰），再 `configDialog.close()`；`closing()` 只在 `applyButton.enabled` 时弹出「Apply Settings?」提示，所以 OK 必须一步保存并关闭。
  - `KeySequenceItem` 主按钮 `checked` 后 `mainButton.forceActiveFocus()` + `helper.startRecording()`；`KeySequenceHelper` 继承 `KKeySequenceRecorder`（kguiaddons），X11 下通过 `KeyboardGrabber` → `QWindow::setKeyboardGrabEnabled(true)`（`xcb_grab_keyboard`）抓键，合成键事件无需窗口管理器焦点也能送达对话框。带修饰键的键在 KeyPress 时记入；最后一个修饰键释放后 600 ms 定时器触发 `finishRecording()` → `gotKeySequence` → `KeySequenceValidator`（查 `KGlobalAccel::isGlobalShortcutAvailable` 与 `KStandardShortcut`）→ `finished` → `updateKeySequence` → `captureFinished` → `configurationChanged` → Apply 变为可用。
  - `Plasmoid.globalShortcut` 写入 `libplasma` 的 `Applet::setGlobalShortcut()`：`QAction` 的 `objectName` 为 `activate widget <applet-id>`、`text` 为 `Activate <title> Widget`，组件名取 `QCoreApplication::applicationName()` 即 `plasmashell`；`KGlobalAccel::setShortcut(..., NoAutoloading)` → `doRegister` → D-Bus `org.kde.kglobalaccel.setShortcutKeys` → kglobalacceld 通过 `scheduleWriteSettings()` 异步写入 `kglobalshortcutsrc` 的 `[plasmashell]` 组（`<active>,<default>,<friendly>`；键用 `QKeySequence::PortableText` 编码）。
  - D-Bus `Component.allShortcutInfos` 返回的 keys 是整数（Qt key code）：`Ctrl+Alt+K` = `Qt::CTRL(0x04000000) | Qt::ALT(0x08000000) | 'K'(0x4B)` = `201326667`。
- 会话接线（`scripts/xinm-plasma-session.sh`）：dbus-daemon 在会话启动时已按 `share/dbus-1/services/org.kde.kglobalaccel.service` 自动激活 kglobalacceld（run 日志 `Activating service name='org.kde.kglobalaccel' requested by ':1.0'` / `Successfully activated service 'org.kde.kglobalaccel'`，所以本轮没有再生成手动的 `xinm-kglobalacceld.log`）。在 XEmbed/托盘测试之前新增兜底块：若 `org.freedesktop.DBus.NameHasOwner org.kde.kglobalaccel` 不为 true 则手动拉起 `$KGA` 并轮询 owner 就绪（≤15 s）；KRunner 段原先无条件再次 `"$KGA" &`，改为仅当总线名无 owner 时才启动（`KGA_PID` 只在手动启动时赋值），复用已在运行的守护进程。
- `scripts/tray-settings-dialog-test.sh` 扩展（原 General→Entries→Apply 落盘/回退→Shortcuts/About 页→Cancel 关闭流程保持），新增归档截图 `xinm-plasma-tray-settings-shortcut-recorded{,-crop}.png`、`xinm-plasma-tray-settings-ok-applied.png`、`xinm-plasma-tray-settings-ok-reverted.png`：
  - 新函数：`activate_shortcut_config`（按元组解析 `kglobalshortcutsrc` 的 `[plasmashell]` `activate widget *` 行，空值/`none` 归一为 `none`，无条目为 `unset`；合成文件单测 `unset` / `activate widget 6=Ctrl+Alt+K` / `activate widget 6=none`）、`wait_shortcut_change`（0.25 s 轮询、上限 12 s，记 `SHORTCUT_MS`/`SHORTCUT_VAL`）、`wait_dialog_closed`（0.25 s 轮询窗口消失，记 `DIALOG_CLOSED_MS`）、`kga_applet_summary`（解析 `/tmp/xinm-kga-applet*.txt` 里的 D-Bus 输出，检查 `activate widget 6` 的当前 keys 是否含 201326667）、`reopen_dialog`（import 基线→右键 chevron→sleep 2→截图求菜单 bbox（要求 ≥1500 px）→点首项→≤15 s 等窗口→windowmove 600,270→刷新 `X/Y/WIDTH/HEIGHT` 并规范化 `REOPEN_GEOM`）。
  - 快捷键录制：点主按钮 (172,77)（屏幕 772,347）→ sleep 1 → `CAPTURING` 图与 SHORTCUTS 全对话框 diff（录制态文字变为 `Input ...`，清除键隐藏，抓键生效）；随后 `xdotool keydown ctrl / keydown alt / key k / keyup alt / keyup ctrl`（间隔 0.1–0.2 s），把鼠标移到 (1500,500) 避免按钮 hover tooltip 入镜，sleep 2.5 后截 `RECORDED`。断言：对话框 diff=1162、按钮行区（dialog 130,62,190x38）diff=828（`None`→`Ctrl+Alt+K`）、Apply 按钮区（dialog 540,505,90x33）diff=334（置灰→可用）。r13a 首跑未移开鼠标，RECORDED 带 tooltip（dialog 6569 / row 1022），截图观感差；r13b 移开后干净。点 Apply：`shortcut_apply_wait_ms=250`、`shortcut_config_after_apply=activate widget 6=Ctrl+Alt+K`、D-Bus `kglobalaccel_after_apply=activate widget 6 keys=[201326667] ctrl_alt_k=yes`、对话框保持打开（`dialog_open_after_shortcut_apply=yes`）。r13a 曾用字符串 grep `Ctrl+Alt+K` 查 D-Bus 输出得到 0 命中（keys 是整数），本轮改成解析整数键。
  - 清除快捷键：录制后主按钮变宽把清除键右推，改为在 RECORDED 帧的按钮行带（dialog x 120..360, y 70..100）按亮紫填充色（b>230, r>130, g>100, r>g）找最右的 ≥15 px 簇，实测中心 (840,349)（首开时是 229,77→屏幕 829,347）；点清除 → 行区 diff=946 → 点 Apply：`shortcut_revert_wait_ms=250`、`shortcut_config_after_clear=activate widget 6=none`、D-Bus `kglobalaccel_after_clear=activate widget 6 keys=[0] ctrl_alt_k=no`、页面回到 SHORTCUTS 基线（diff=0）。
  - OK 保存并关闭：OK 按钮取 footer 填充区（dialog x=465..542 y=509..530）中心 (503,519) → 屏幕 (1103,789)。在 Cancel 关闭并核对桌面复原之后：`reopen_dialog` 重开（菜单 diff=4757、`reopen_geometry=720x540+600+270`、General 页与首开 `GENERAL_SHOT` 对话框区 diff=0）→ 点 Entries 轮询切换 `reopen_entries_change_ms=1471`，与 `ENTRIES_SHOT` diff=0 → 勾选复选框（diff=1813）→ 点 OK：`ok_close_wait_ms=0`（对话框立刻关闭，没有出现「Apply Settings?」提示）、`ok_save_wait_ms=0 config_after_ok=true`、面板条带 diff=68 px @ 1605,1040..1619,1056（Notifications 铃铛进入面板）、`dialog_open_after_ok=no`。再次 `reopen_dialog` → Entries（切换 1534 ms）→ 取消勾选（diff=1813）→ OK：`ok2_close_wait_ms=0 ok2_save_wait_ms=0 config_after_ok2=unset`、面板条带 diff=0、`ok_reverted_desktop_changed_pixels=52`、`dialog_open_after_ok2=no`。
  - 失败条件新增：`kglobalaccel-not-running`、`shortcut-capture-mode-not-entered`、`shortcut-not-recorded`、`apply-not-enabled-after-capture`、`shortcut-not-saved`、`shortcut-not-registered-with-kglobalaccel`、`shortcut-not-cleared`、`shortcut-not-reverted`、`shortcut-not-released-by-kglobalaccel`、`ok-reopen-failed`、`reopen-general-mismatch`、`reopen-entries-page-timeout`、`ok-checkbox-no-reaction`、`dialog-not-closed-by-ok`、`ok-not-saved`、`ok-panel-not-relaid-out`、`ok2-reopen-failed`、`reopen2-entries-page-timeout`、`ok2-untick-no-reaction`、`dialog-not-closed-by-ok2`、`ok2-not-reverted`、`ok2-panel-not-restored`、`ok2-desktop-not-restored`、`binding-loop-after-ok`。
- 实拍验证（r13b 整场，`run-xinm-plasma-xvfb.sh`，Xvfb 1920×1080x24、软件渲染、`EXIT=0`、`session-deps=ok`）：
  - Settings 段：`menu_changed_pixels=4773 menu_bbox=1637,987..1920,1080`、`dialog_geometry=720x540+600+270`、`general_page_changed_pixels=21969`、`entries_page_change_ms=2800`、`shell_responsive_after_entries=1`、`shell_ping_latency_ms=413`、`entries_page_changed_pixels=54852`、`entries_light_pixels=30775`、`entries_text_bands=13`、`binding_loop_warnings=0`；Apply 往返同 r12（`showall_apply_wait_ms=0`、`showall_after_apply=true`、`apply_panel_changed_pixels=68`、`showall_revert_wait_ms=0`、`showall_after_revert=unset`、`revert_panel_changed_pixels=0`）；`shortcuts_page_change_ms=1269`、`shortcut_button_at=772,347`、`kglobalaccel_running=yes`、`shortcut_config_before=unset`、`shortcut_capture_changed_pixels=6978`、`shortcut_recorded_changed_pixels=1162`、`shortcut_row_changed_pixels=828`、`shortcut_apply_state_changed_pixels=334`、`shortcut_apply_wait_ms=250`、`shortcut_config_after_apply=activate widget 6=Ctrl+Alt+K`、`kglobalaccel_after_apply=activate widget 6 keys=[201326667] ctrl_alt_k=yes`、`shortcut_clear_button_at=840,349`、`shortcut_cleared_row_changed_pixels=946`、`shortcut_revert_wait_ms=250`、`shortcut_config_after_clear=activate widget 6=none`、`shortcut_page_restored_pixels=0`、`kglobalaccel_after_clear=activate widget 6 keys=[0] ctrl_alt_k=no`、`about_page_change_ms=1182`、`about_light_pixels=3404`、`about_text_bands=8`、`back_to_entries_changed_pixels=0`、`binding_loop_warnings_after_pages=0`、`cancel_button_at=1252,788`、`dialog_closed=yes`、`closed_changed_pixels=67`、`ok_button_at=1103,789`、`reopen_menu_changed_pixels=4757`、`reopen_general_changed_pixels=0`、`reopen_entries_change_ms=1471`、`reopen_entries_changed_pixels=0`、`ok_toggled_changed_pixels=1813`、`ok_close_wait_ms=0`、`ok_save_wait_ms=0`、`config_after_ok=true`、`ok_applied_panel_changed_pixels=68 ok_applied_panel_bbox=1605,1040..1619,1056`、`dialog_open_after_ok=no`、`reopen2_entries_change_ms=1534`、`ok2_untick_changed_pixels=1813`、`ok2_close_wait_ms=0`、`ok2_save_wait_ms=0`、`config_after_ok2=unset`、`ok_reverted_panel_changed_pixels=0`、`ok_reverted_desktop_changed_pixels=52`、`dialog_open_after_ok2=no`、`binding_loop_warnings_final=0`、`status=settings-dialog-ok`。截图目检：`shortcut-recorded-crop.png` = 深紫底 Keyboard Shortcuts 页，标题/说明文字下按钮显示 `Ctrl+Alt+K` + 清除键，底部 OK/Apply（高亮可用）/Cancel，无 hover tooltip；`shortcut-crop.png`（None/Apply 置灰）保持原样；`ok-applied.png` = 对话框已关闭，底部面板托盘区最左多出白色 Notifications 铃铛；`ok-reverted.png` = 铃铛消失，面板与桌面回到基线。会话结束状态：`kglobalshortcutsrc` 的 `[plasmashell]` 为 `activate widget 6=,none,Activate System Tray Widget`（Active 为空），`plasma-org.kde.plasma.desktop-appletsrc` 中 `showAllItems` 键不存在；`plasmashell.log` 无抓键/快捷键相关告警（仅有既有的 `ConfigurationShortcuts does not have a property called cfg_*` 初始属性提示，与 r11 ConfigEntries/ConfigGeneral 同类、不进 QML 审计口径）。
  - 整场回归：QML 审计 `typeerror=0 referenceerror=0 bindingloop=0 propertyredefined=0 desktoploaderror=0`；`notifications status=notification-shown`（`toast_light_pixels=733 toast_purple_pixels=905 toast_bbox=1555,894..1868,967`）；托盘动作 `status=actions-ok`（left/middle/right/wheel_up/wheel_down）、SNI 右键菜单 `status=menu-open`、单条目 `status=popup-open-and-closes` 286x128、applet 页 `popup-applet-page-ok 444x444`（back 263x120）、notify 页 `toast_changed=9757 settle=0 reopen=2376`、多条目 `rows=3 336x136`；Konsole XMTerm 900×550 `name=kde : sh — XMTerm`，Ctrl+Alt+T `status=shortcut-launched window=23068685 name=kde : bash — XMTerm pid=6175 close=ok`；KonsolePart `konsoleplugins-count=2`、`konsolepart-loaded=yes`、`terminal-process-id=6335`、`part_light_pixels=4491`；KRunner 窗口 `visible=20971544`、Alt+Space 仍由 kglobalaccel 拉起；系统级快捷键 `activate application launcher=[16777250,150994992]`、`show dashboard=[83886139]`、`meta_launcher_surface=yes pixels=254919 meta_close_pixels=0`、`show_desktop_status=client-message-seen`；kickoff `kickoff_menu_surface=yes`；Chromium `New Tab - Chromium`。
  - 归档：新增 `docs/screenshots/plasma-tray-settings-shortcut-recorded.png`、`plasma-tray-settings-shortcut-recorded-crop.png`、`plasma-tray-settings-ok-applied.png`、`plasma-tray-settings-ok-reverted.png`；同轮刷新 34 张整场与托盘截图，`docs/screenshots` 共 60 张。`README.md` 的 `tray-settings-dialog-test.sh` 条目补快捷键录制、kglobalaccel 前置与会话复用、OK 保存+关闭两段描述。
- 边界与仍未完成：配置对话框现覆盖 General / Entries / Keyboard Shortcuts / About 四页、Apply 落盘与回退、OK 保存+关闭与回退、Cancel 关闭；Keyboard Shortcuts 只覆盖单键序列 `Ctrl+Alt+K` 的录制与清除，多键序列、纯修饰键（modifier-only）快捷方式、与全局/标准快捷键冲突时的确认或拒绝弹窗未点测；注册后没有做「按 Ctrl+Alt+K 触发 applet activated」的端到端按键验证（System Tray applet 的 activated 无可见表现，只验证了 kglobalaccel 当前 keys 与 kglobalshortcutsrc）；About 页 Report a Bug / 网站链接 / License 弹层未点测。其余长期缺口同上轮：KWin 未构建；Konsole 两插件 GUI 对话框未点测；Places 无 Dolphin；`show dashboard` 真实最小化需 WM；kglobalaccel 其余系统级动作（manage activities Meta+Q、stop current activity Meta+S 等）未验证；Steam 停在登录页（缺账号与支付凭据）；XinM-Packages/catalog.json `"apps": []`；git 未跟踪项（`ports/kde/docs/icons-*`、`ports/kde/tools/rebuild-runtime-data.sh`、`desktop` gitlink）未处理。
