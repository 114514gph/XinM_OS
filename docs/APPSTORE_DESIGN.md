# XinM 应用商店设计草案

日期：2026-12-03
状态：已确认。`XinM-Packages` 与 `XinM-Store` 已建立，格式/签名/参考客户端已落地。

## 1. 结论

采用「客户端 + 包仓库 + 发布资产」三层结构：

1. `XinM-Store`：应用商店客户端，运行在 XinM Desktop / Plasma 上。
2. `XinM-Packages`：新的 GitHub 仓库，只放目录、清单和构建脚本，不放安装包本体。
3. GitHub Releases：每个应用、每个版本上传一个自包含 `.xmpkg`，客户端直接下载安装。

安装包本体不塞进 Git 历史，避免仓库膨胀；GitHub Release 资产是分发源，可选 Cloudflare R2/Workers 做国内加速镜像。

## 2. 安装包格式

`.xmpkg` 本质是 ZIP，7-Zip/WinRAR 能直接打开：

```
app.xmpkg
├── manifest.json          # 应用元数据、版本、架构、入口、文件清单
├── payload/               # 主程序与全部依赖，自包含
├── install.json           # 安装动作：desktop 文件、图标、MIME、启动参数
├── signature.ed25519      # 对 manifest.json 的签名
└── README.txt
```

约束：

- 只接受自包含包，主程序和依赖都在 `payload/` 内。
- 不允许安装时从网络拉系统级 DLL/库；缺依赖就打包进去。
- 安装脚本只允许声明式动作，不执行任意 shell。
- 包内路径禁止 `..`、绝对路径、符号链接逃逸。

## 3. 版本与增量更新

`manifest.json` 记录每个文件的 `path / size / sha256 / chunks`：

```json
{
  "id": "org.kde.kcalc",
  "version": "24.08.3",
  "arch": ["x86_64"],
  "files": [
    {"path": "bin/kcalc", "size": 812345, "sha256": "...",
     "chunks": [{"off": 0, "len": 65536, "sha256": "..."}]}
  ]
}
```

更新流程：

1. 客户端拉取 `catalog.json`，比较已安装版本。
2. 对比新旧 manifest：路径相同且 sha256 相同 → 不下载。
3. 文件变了 → 按 64 KiB 内容定义分块（FastCDC）比对，只下载缺失块。
4. 单个大二进制变化 → 回退到 `zstd --patch-from` 二进制补丁。
5. 下载完成先在临时目录重组、校验整体 sha256、验签。
6. 原子切换 `current` 指向新版本目录；旧版本保留，支持回滚。

这样不依赖「安装包重新压缩后字节对齐」，比单纯 bsdiff 稳。

## 4. 目录与仓库布局

`XinM-Packages`：

```
catalog.json
apps/
  org.kde.kcalc/
    app.json
    releases/
      24.08.3/manifest.json
      24.08.4/manifest.json
scripts/
  build-xmpkg.py
  verify-xmpkg.py
```

GitHub Release 命名：`<app-id>-<version>-<arch>.xmpkg`。Release 资产上限 2 GB，超出就拆分成分卷资产，manifest 记录分卷顺序。

## 5. 客户端安装布局

- 系统应用：`/opt/xinm/apps/<id>/<version>/`，`current` 为原子软链接。
- 用户应用：`~/Applications/<id>/<version>/`。
- 用户数据与安装目录分离：`~/.local/share/<id>/`，卸载默认保留。
- 安装后注册 `.desktop`、图标、MIME；卸载只删版本目录和注册项。

## 6. 安全

- 清单用 Ed25519 签名，公钥内置客户端。
- 强制 sha256 校验，禁止无签名包。
- 版本号只允许前进；降级需要显式确认。
- 客户端只信任仓库白名单，不执行包内任意脚本。
- GitHub PAT 不放进客户端；发布由 CI/维护者完成。

## 7. 子代理移植流水线

每个应用一个子代理任务，输入是上游源码/版本/目标架构，输出：

1. 可运行构建；
2. `.xmpkg`；
3. `manifest.json`；
4. 安装/启动截图；
5. 依赖清单与已知限制。

主代理只做验收和发布，不让子代理直接改公共仓库。验收通过后由 CI 统一签名、上传 Release、更新 `catalog.json`。

## 8. 分阶段

- P0：包格式、签名、catalog、客户端本地安装/卸载。
- P1：GitHub Releases 下载、文件级增量。
- P2：块级增量 + zstd 补丁 + 回滚。
- P3：Cloudflare 镜像、评分/截图、自动更新。
