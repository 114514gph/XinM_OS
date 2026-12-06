# XinM Plasma 图标与面板组件

这套图标是 XinM OS 自有图标主题，不复用 KDE 默认图标。风格为圆角方形、紫色渐变、弱高光、轻阴影，主色 `#A855F7` / `#4C1D95`。

## 目录

- `icons/XinM/`：可安装的 Plasma 图标主题，当前包含启动器、状态、时钟三个应用图标。
- `plasmoids/org.xinm.launcher/`：面板左侧 M 字标启动器。
- `plasmoids/org.xinm.status/`：面板右侧三圆点状态图标。
- `plasmoids/org.xinm.clock/`：面板时钟。

## 安装

```bash
PREFIX=/path/to/kf6-install
cp -r icons/XinM "$PREFIX/share/icons/"
cp -r plasmoids/org.xinm.* "$PREFIX/share/plasma/plasmoids/"
```

在 `kdeglobals` 中启用：

```ini
[Icons]
Theme=XinM
```

当前启动器只有面板入口和图标，点击展开应用菜单仍需补齐 KDE `kicker` 私有 QML 插件；状态图标是 XinM 自绘组件，不冒充真实系统托盘。
