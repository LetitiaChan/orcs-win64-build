# Orcs Win64 构建仓库

私有构建仓库：从上游 `stablyai/orca` 的**正式 Release tag** 构建 Orcs 品牌化的 Windows x64 安装包，**不签名**，产物上传到本仓库的 GitHub Release。

## 工作方式

- 每 2 小时检查一次上游最新正式 Release（`releases/latest`，自动排除 pre-release）。
- 发现新版本后：
  1. 浅克隆上游对应 tag 到 `source/`；
  2. 应用 `patches/orcs-win64.patch`（3-way 合并成功时，发布后自动刷新补丁）；
  3. 复制 `overlay/resources/win32/bin/orcs.cmd`；
  4. 用 `scripts/set-package-bin.mjs` 给 `package.json` 增加 `bin.orcs`；
  5. 安装桌面与 `mobile/` 依赖；
  6. `pnpm run build:desktop` → `ensure:electron-runtime` → `electron-builder --win --x64`；
  7. 运行 `scripts/verify-win64.ps1` 验收；
  8. 在本仓库创建 release tag `orcs-v<版本>`（例如 `orcs-v1.4.287`）并上传安装包 `orcs-windows-setup.exe` 与 `latest.yml`。
- **幂等**：本仓库已存在同名 release tag 就跳过；构建失败不建 tag，下一轮自动重试。

## 手动触发

```bash
gh workflow run win64-release.yml -f tag=v1.4.281
```

留空 `tag` 则取上游最新正式版。

## 维护补丁

`patches/orcs-win64.patch` 要基于**当前要构建的上游 Release tag** 生成，不要基于 `main`：CI 打补丁的对象是 tag，`main` 与 tag 可能相隔数百个提交。补丁只保留会影响产物的改动，纯注释改动不要放进来（它们会随上游措辞变化而失效）。

CI 先严格 `git apply`；失败时读取 `patches/orcs-win64.base`（补丁基线 tag），拉取该 tag 的原始文件后改用 `git apply --3way` 做三方合并：

- 只是上下文漂移 → 自动合并，构建继续；**发布成功后自动把合并结果写回 `patches/orcs-win64.patch`，并把 `.base` 更新为本次构建的 tag**（`publish` job 自动提交推送）；
- 真正改到同一处 → 仍然显式失败，不会静默产出错误包。

只有出现真正的冲突时才需要手工处理：

1. 在本地把补丁重放到新 tag（`git apply --reject` 后手工修正 `.rej`，或直接 `git apply --3way`）；
2. 重新生成 `patches/orcs-win64.patch`，并把 `patches/orcs-win64.base` 更新为新 tag；
3. 提交并推送本仓库。

不要自动解决冲突（3-way 只合并互不重叠的改动）。

## 已知风险

- 全新 pnpm store 首次安装可能触发 node-pty 的 `EPERM`（Windows 目录 rename 被占用）。workflow 已带 3 次重试与 pnpm store 缓存；若仍失败，需要在 workflow 里追加一个 rename 失败时复制发布的兜底补丁。
- `windows-2022` 托管 runner 的 VS2022/Rust 工具链与本地 VS2019 有差异；首次运行需确认。
- 构建产物**未签名**，Windows SmartScreen/自动更新签名校验可能提示或拒绝。

## 验证记录

- **2026-11-28，v1.4.281，windows-2022**：构建成功（run 46150557646，约 16 分钟）。
  - 安装包 `228,541,813` 字节，SHA256 `e88233e80ed500f0aace5fd170cb05a1575b31d3fd4583fe89b19a4ef6754962`。
  - 验收通过：版本 1.4.281、x64、7 个 CLI shim 齐全、`NotSigned`。
  - Release：<https://github.com/LetitiaChan/codebuddy-win64-build/releases/tag/v1.4.281>
- 首次运行在打补丁步骤失败：Windows runner 默认 `core.autocrlf=true`，上游源码被 checkout 成 CRLF；已通过关闭 autocrlf + `.gitattributes` 锁定 LF 修复。
- 幂等已验证：Release 已存在时再次触发，`detect` 成功、`build`/`publish` 跳过。
- **2026-11-30，v1.4.283/1.4.284**：打补丁失败。补丁基于 11-28 的 `main` 生成，与 tag 相隔 431 个提交；`config/electron-builder.config.cjs`（`devChannelRepo` 折叠为单行）和 `src/shared/updater/release-channel.ts`（移除 `daily`、数组折叠为单行）上下文失效。已在 **v1.4.284** 上重放补丁、修正冲突并重新生成。
- **2026-11-30，v1.4.284**：补丁重建后构建成功（run 46445225368）。
  - 安装包 `203,782,090` 字节，SHA256 `a873c9b49b76a6f1d5487d6c1bac08145cd42030132915eff4e93c4db62fdaf2`。
  - 补丁精简为 **16 个文件**（移除纯注释 hunk），新增 `patches/codebuddy-win64.base` 与 3-way 兜底。
- **2026-12-03，品牌统一为 Orcs**：Windows 包名、可执行名、CLI shim 与安装包名统一为 Orcs（`Orcs.exe`、`orcs.cmd`、`orcs-windows-setup.exe`、`bin.orcs`）。补丁为 `patches/orcs-win64.patch`（基线 v1.4.287，27 个文件），已在 v1.4.287 干净树上验证 `git apply --check` 与 `tsc --noEmit`。release tag 前缀 `orcs-v`；旧 `v1.4.281`~`v1.4.287` 的 Release 已标为 pre-release，由 `isOrcsReleaseTag` 过滤。安装/卸载/进程探测继续兼容旧安装名。
- **2026-12-03，仓库改名并公开**：构建仓库迁至 `LetitiaChan/orcs-win64-build`，并转为 public，使 electron-updater 能匿名拉取 `latest.yml` 与安装包。同日启用更新检查（`ORCS_UPDATES_DISABLED = false`）。

## 自动更新

当前 Orcs 构建**禁用**了更新检查（`ORCS_UPDATES_DISABLED = true`），只暴露 stable 通道；包未签名，构建配置省略 `publisherName` 并设置 `verifyUpdateCodeSignature: false`。

未签名更新依赖 `app-update.yml` 中**不写** `publisherName`：electron-updater 的 `NsisUpdater.verifySignature` 在 `publisherName == null` 时会跳过 Authenticode 校验。`win.verifyUpdateCodeSignature` 是构建期开关，不会写入 `app-update.yml`。

要启用自动更新，需要：

1. 准备一个**公开**的发布位置（公开仓库 Release 或静态服务器）；私有仓库资产无法匿名下载。
2. 修改 `src/shared/updater/release-channel.ts`、`updater-setup.ts`、`updater-prerelease-feed.ts`、`updater-release-readiness.ts` 里的 11 处 `stablyai/orca` 仓库/URL。
3. 把 `ORCS_UPDATES_DISABLED` 改为 `false`。
4. 重新打包并验证跨版本升级。

## 目录

```text
.github/workflows/win64-release.yml   构建与发布流程
patches/orcs-win64.patch              产品定制补丁（50 个文件，含应用图标与更新源）
patches/orcs-win64.base               补丁基线 tag（3-way 兜底用）
overlay/resources/win32/bin/          新增文件（orcs.cmd）
scripts/set-package-bin.mjs           注入 bin.orcs
scripts/verify-win64.ps1              产物验收
```
