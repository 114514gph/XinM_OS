# XinM_OS

**版本：0.3.0 (Nexus)**  
**Copyright (c) 2026 MengYou Studio. All rights reserved.**

XinM_OS 是三仓组合的集成仓库：superproject 通过 git submodule 固定引用
[`XinM_Kernel`](https://github.com/114514gph/XinM_Kernel) 与
[`XinM_Desktop`](https://github.com/114514gph/XinM_Desktop)，一条命令构建
1920×1080、TTF 矢量字体、可交互的图形操作系统镜像。

![XinM_OS 0.3.0 桌面](docs/screenshots/xinm-os-0.3.png)

## 仓库结构

```text
XinM_OS/                superproject（本仓库）
├── kernel/             submodule -> XinM_Kernel
├── desktop/            submodule -> XinM_Desktop
├── Makefile            构建编排
└── docs/               架构与构建说明
```

三个仓库彼此独立：

- `XinM_Kernel`：UEFI 引导器、内核、VFS、文件系统、兼容层、ring3 Shell。
- `XinM_Desktop`：内核态图形合成器、TTF 渲染、窗口管理器与生产力套件。
- `XinM_OS`：只负责 submodule 固定与镜像打包，不复制子仓源码。

## 构建

依赖：`gcc`、`ld`、`make`、`qemu-system-x86_64`、`OVMF`、`mtools`、`dosfstools`。
没有 clang 时内核 Makefile 会使用仓库内置的 Zig fallback；Windows 测试 PE
使用 `tools/win/win-hello.exe` 预编译回退。

```sh
git clone --recursive https://github.com/114514gph/XinM_OS.git
cd XinM_OS
make image
```

产物：

```text
dist/esp-x64.img   带桌面的 64 MiB ESP
dist/data.img      128 MiB exFAT 数据盘
```

运行：

```sh
make run
```

## 版本与边界

0.3.0 已完成：1920×1080 TTF 桌面、窗口管理器/任务栏/开始菜单/文件管理器/终端/编辑器/设置/计算器/图片查看器/时钟；FAT12/FAT16 读写创建删除；FAT32 create/unlink；exFAT 递归删除。

**未完成且不会伪装完成**：NTFS 完整语义（日志、压缩、加密、配额）与 NTFS 系统根、ReFS 完整读写、Linux/Windows/x64emu 的完整 ABI 加深。详见 `kernel/docs/STATUS.md`。

## 许可

见 [LICENSE](LICENSE)。桌面字体许可见 `desktop/assets/Carlito-LICENSE.txt`。
