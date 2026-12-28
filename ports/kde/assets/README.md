# XinM Plasma 图标与面板组件

这套图标是 XinM OS 自有图标主题，不复用 KDE 默认图标。风格为圆角方形、紫色渐变、弱高光、轻阴影，主色 `#A855F7` / `#4C1D95`。

## 目录

- `icons/XinM/`：可安装的 Plasma 图标主题，包含启动器、状态、时钟及浅色 XinM Fluent 覆盖图标：
  - `scalable/apps/`：`klipper-symbolic`、通知、时钟、启动器；
  - `scalable/actions/`：`user`、`mail-sent`、`globe`（含 `-symbolic` 变体），供 About 页作者头像与外部链接按钮使用；
  - `scalable/devices/`：`input-keyboard`、`input-keyboard-virtual`（含 `-symbolic` 变体），供系统托盘 Entries 页的 Keyboard Layout / Input Method 行使用。
  这些覆盖图标使用显式浅紫/白填充与 `#7C3AED`/`#A855F7` 弱高光，避免在深紫对话框上回退到 Breeze 的深色 `#232629` symbolic 图标而变成深色剪影。
- `plasmoids/org.xinm.launcher/`：面板左侧 M 字标启动器。
- `plasmoids/org.xinm.status/`：面板右侧三圆点状态图标。
- `plasmoids/org.xinm.clock/`：面板时钟。

## 安装

```bash
PREFIX=/path/to/kf6-install
sh scripts/install-xinm-icons.sh
cp -r plasmoids/org.xinm.* "$PREFIX/share/plasma/plasmoids/"
```

`scripts/install-xinm-icons.sh` 会把 `assets/icons/XinM` 同步到 `$PREFIX/share/icons/XinM` 并重建图标缓存；`run-xinm-plasma-xvfb.sh` 每次启动会话前都会调用它，避免宿主前缀重置后丢失 XinM 覆盖图标。

在 `kdeglobals` 中启用：

```ini
[Icons]
Theme=XinM
```

当前启动器只有面板入口和图标，点击展开应用菜单仍需补齐 KDE `kicker` 私有 QML 插件；状态图标是 XinM 自绘组件，不冒充真实系统托盘。
