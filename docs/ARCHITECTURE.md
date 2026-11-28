# XinM_OS 组合架构

## 三层职责

| 层 | 仓库 | 职责 |
|---|---|---|
| 内核 | `XinM_Kernel` | UEFI 引导、内存/调度、VFS、FAT/exFAT、兼容层、用户态 Shell |
| 桌面 | `XinM_Desktop` | 1920×1080 合成器、TTF 字体、窗口/任务栏/开始菜单、生产力应用 |
| 集成 | `XinM_OS` | submodule 固定、构建顺序、镜像打包 |

## 构建链

1. `make -C desktop lib` 生成 `build/libxinm_desktop.a` 与 `assets/UI.TTF`。
2. `make -C kernel BUILD=build-os image DESKTOP_DIR=$(CURDIR)/desktop` 将桌面
   `src/desktop.c`、`src/ttf.c` 作为外部对象链接进内核；`-DXINM_DESKTOP`
   打开图形启动路径。
3. 内核 `image` 把 `BOOTX64.EFI`、内核 ELF、init ELF、Linux/Windows 测试
   程序和 `UI.TTF` 写入 FAT32 ESP。
4. `make -C kernel BUILD=build-os data` 生成 exFAT 数据盘。
5. superproject 只把两张镜像复制到 `dist/`，不复制子仓源码。

## submodule 规则

`.gitmodules` 固定 GitHub URL；gitlink 固定到具体 commit。升级任一层时：

```sh
cd kernel && git checkout <new-commit>
cd .. && git add kernel && git commit -m "kernel: bump to <version>"
```

禁止在 superproject 内直接修改 submodule 文件而不提交到子仓；否则
`git status` 会显示 dirty submodule，发布包与仓库不一致。
