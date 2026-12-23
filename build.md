# 从源码构建、打包、运行

[CONTRIBUTING.md](CONTRIBUTING.md) 的「构建」小节是一张四行表格，本文件把它展开成可照做的步骤。
命令的权威定义在各脚本头部注释与 [AGENTS.md](AGENTS.md)，这里只回答三件事：**按什么顺序敲、产物在哪、装完怎么验证**。

> 版本号只改一处：`docs/VERSION`。构建脚本读取后注入服务 / TSF / 设置 / 便携 / 安装包五类产物，
> **不要**手改各仓 `Cargo.toml` 的 `version`。

## 1. 一页速查

| 你在哪台机器 | 全构建 | 装到本机 | 打安装包 | 入口脚本 |
|---|---|---|---|---|
| macOS | `scripts/mac/dev.sh 1` | `scripts/mac/dev.sh p1` | `scripts/mac/dev.sh 8` | `scripts/mac/dev.sh` |
| Windows | `.\scripts\dev.ps1 1` | `.\scripts\dev.ps1 p1` | `.\scripts\dev.ps1 8` | `scripts/dev.ps1`（或 `dev.bat`） |
| Linux（出 Windows 产物） | `./scripts/dev.sh 1` | `./scripts/dev.sh p1`（推到靶机） | `./scripts/dev.sh 8` | `scripts/dev.sh` |
| Linux（Fcitx5 前端） | 见 §5.2 | 见 §5.2 | `scripts/linux/package-deb.sh` | `wind_linux/CMakeLists.txt` |

三个脚本的命令面大体对齐，**前缀含义相同**：`d` = dev 变体、`p` = 部署、`m` = 单模块，
`8`/`9` = 打包，`k`/`l`/`t`/`f` = check / clippy / test / fmt。差异只在平台专有项：
`tt`（定向测试）只有 Linux 的 `dev.sh` 有；`stage`/`unstage`、`-Arch arm64`、签名系列只有 Windows 有。
其余平台直接敲 `cargo test -p …`，效果一样。

不带参数运行脚本会进交互菜单，菜单里每个键都对应上表的一个命令；`-h` / `help` 打印命令表。

## 2. 一次性准备

### 工具链

| 平台 | 必需 | 说明 |
|---|---|---|
| 通用 | Rust stable（rustup，含 `rustfmt`、`clippy`）、git、能访问 GitHub | 首次 `gen-data` 要下载上千 MB 词库 |
| macOS | Xcode 15+（Swift 5.9+）或 Command Line Tools | `swift` / `codesign` / `pkgbuild` / `installer` 都来自 Xcode；`jq` 可选，脚本用它向 cargo 问 target 目录，缺了回落到 `<项目>/target` |
| Windows | Visual Studio 2022（勾选「使用 C++ 的桌面开发」）、CMake、PowerShell | TSF DLL 走 MSVC + CMake 原生构建；`dev.bat` 调的是系统自带的 Windows PowerShell，`pwsh` 亦可（部署相关函数假定 64 位进程） |
| Linux | `clang-19` / `lld-19` / `llvm-19` + `cargo-xwin` | **只用于 check / clippy**；出一份能部署的 Windows 产物必须在 Windows 编译机上编（§5.1） |
| Linux（Fcitx5 前端） | Fcitx5 5.x 开发包、CMake ≥ 3.16、C++17 编译器 | 无 root 的开发机用 `scripts/linux/bootstrap-sdk.sh` 把 SDK 解到用户目录 |

### 激活 git hooks（每个 clone / worktree 各一次）

```bash
./scripts/dev.sh hooks          # 或 .\scripts\dev.ps1 hooks / scripts/mac/dev.sh hooks
```

等价于 `git config core.hooksPath .githooks`，提交前自动跑 `cargo fmt --check`。

### 邻仓

构建脚本会到**与本仓平级**的目录里找这些独立仓库；不在场时该项跳过（`wind-installer` 例外，见 §4.2）：

| 邻仓 | 用途 | 缺席的后果 |
|---|---|---|
| `../wind-setting` | 图形设置程序 | 全构建跳过；**分发包装出来没有设置程序** |
| `../wind-portable` | Windows 绿色版启动器 | 便携包内没有启动器 |
| `../wind-installer` | Windows 安装包生成器 | `8` 直接失败 |
| `../wind-ui-rust` | 只在联调未发布的 windui 时才需要 | 各下游按 crates.io 版本号依赖 `windui`，平时不用检出 |

worktree 里邻仓不在 `../` 时：

- Windows：`dev.ps1` 从仓根逐级向上探测 8 级父目录，找到含有任一邻仓的目录就当地址（`Resolve-SiblingRoot`）；
- Linux：`WIND_SETTING_DIR` / `WIND_PORTABLE_DIR` / `WIND_INSTALLER_DIR` 环境变量；
- macOS：脚本写死 `../wind-setting`，worktree 里自己建软链。

### 词库数据：`gen-data`

运行时数据不是入库文件，由 `gen-data` 下载上游词库（rime-frost / pinyin-data / OpenCC / 五笔 /
笔画 / emoji）、用 `wind-tools` 生成 unigram、`pinyin_map`、`octicode`、五笔扩展库，再和入库的
`data/` 组装成完整数据目录。

| 平台 | 数据产物 | 命令 |
|---|---|---|
| macOS | `build_mac/data`（与变体无关） | `scripts/mac/dev.sh gd` |
| Windows | `build_dev/data` | `.\scripts\dev.ps1 gd` |
| Linux | `build_dev/data`（转发编译机生成后回传） | `./scripts/dev.sh gd` |

下载物缓存在 `.cache/`（gitignore），第二次起秒级。**全构建 `1` / `d1` 会顺带跑这一步**，
只有单独要数据（比如先跑单测、或只装服务）时才需要手动 `gd`。

全构建末尾会跑一次数据校验（脚本内的 `verify_dist_data` 函数），五笔主库、拼音主库、反查表、
注释库、`opencc/*.octrie` 缺一个或体积明显偏小就中止构建，防止「忘跑 gd 就打安装包」。

## 3. macOS

`.app` 是 IMKit 壳，渲染 / 定位 / 上屏决策都在 Rust 服务里，所以**必须先有服务**再谈输入。

### 3.1 首次构建 + 安装

```bash
cd <本仓>

./scripts/mac/dev.sh sign-setup   # 一次性：建自签证书 "WindInput Dev"
./scripts/mac/dev.sh gd           # 下载 + 生成 + 组装词库 → build_mac/data
./scripts/mac/dev.sh 1            # release 全构建：服务 + .app + 设置 app + 数据校验
./scripts/mac/dev.sh p1           # 装到本机
```

`p1` 依次调用三个安装函数，全部免 `sudo`（LaunchAgent 是 per-user 域）：

1. `install_service`：服务二进制 + `data/` → `~/Library/Application Support/WindInput/service/`，
   写 `~/Library/LaunchAgents/to.feng.windinput.service.plist`（RunAtLoad + KeepAlive）并加载；
2. `install_app`：`.app` → `~/Library/Input Methods/WindInput.app`，`lsregister -f` 重读、踢掉输入源缓存进程，
   再跑 `.app` 自带的 `--register-input-source`（注册完立即退出，**不能常驻**）；
3. `install_setting`：设置 app → `~/Applications/清风输入法设置.app`。它缺席只告警、不影响 IME，
   单装用 `pm3`。

装完到 **系统设置 → 键盘 → 文本输入 → 编辑 → + → 简体中文** 里添加「清风输入法」。
列表里看不到就先注销重登一次——TIS 的输入源列表是登录会话级缓存，`lsregister` 刷不动它。

只装服务（比如只改 Rust、不动 Swift）：`m2` 后接 `pm2`。

### 3.2 dev 变体与 release 共存

```bash
./scripts/mac/dev.sh d1      # dev 全构建
./scripts/mac/dev.sh pd1     # dev 安装
```

| | release | dev |
|---|---|---|
| `.app` | `WindInput.app` | `WindInputDev.app` |
| bundleID | `to.feng.inputmethod.WindInput` | `…WindInputDev`（Swift 侧按 `hasSuffix("Dev")` 判变体） |
| 数据目录 | `~/Library/Application Support/WindInput` | `…/WindInputDev` |
| LaunchAgent | `to.feng.windinput.service` | `…service.dev`（plist 注入 `WIND_VARIANT=dev`） |
| 目标目录 | `target/release` | `target/dev-variant` |

两变体是两套独立进程 / 管道 / SHM，可以同时装着。**日常开发用 dev 变体**，别让自己的正式版被半成品覆盖。

### 3.3 打包 `.pkg`

```bash
WIND_MAC_UNIVERSAL=1 ./scripts/mac/dev.sh 8   # 分发包：arm64 + x86_64 通用二进制
./scripts/mac/dev.sh 8                        # 只出本机架构，自用/调试更快
./scripts/mac/dev.sh 8s                       # 不重新编译，直接用现有产物打包
```

产物：`wind_macos/dist/WindInput-<版本>-macOS.pkg`（dev 为 `WindInputDev-…`）。
`8` 会顺带跑完整构建（服务 + 数据 + `.app` + 设置 app），并在 `pkgbuild` 前逐个
`lipo -archs` 校验架构，缺一半就拒绝出包。

前置条件：

- 通用二进制需要 `rustup target add x86_64-apple-darwin`（Homebrew 装的 Rust 没有 rustup，加不了 target，只能出单架构或走 CI）。
- 设置仓在场却缺设置 app 时**打包直接失败**（宁可出不了包，也不能发出一个打不开设置的包）；设置仓完全不在场才算「本次不带它」。
- 签名身份默认自动挑：优先带 Team ID 的 Apple 证书，没有才回落自签的 `WindInput Dev`。

安装与卸载：

```bash
sudo installer -pkg wind_macos/dist/WindInput-<版本>-macOS.pkg -target /
./scripts/mac/dev.sh u      # 卸载 release（保留用户数据）；dev 用 ud
```

### 3.4 运行与验证

```bash
./scripts/mac/dev.sh status   # 服务 state/pid、二进制时间、push socket、.app 签名、IME 进程
./scripts/mac/dev.sh run      # 重启服务（launchctl kickstart，不重编）
./scripts/mac/dev.sh logs     # 跟服务日志 + IME 系统日志
./scripts/mac/dev.sh data     # 把已装 service/data 快照回 build_mac/data（改词库后复用）
```

日志：服务在 `~/Library/Logs/windinput.out.log` / `.err.log`（dev 为 `windinput_dev.*`），
IME 侧用 `log stream --predicate 'process == "WindInput"' --info`。

协议层 smoke（不需要 IMKit，直接连 socket 收发帧）：

```bash
cd wind_macos
swift test            # 协议帧 roundtrip / 响应路由
swift run wind-smoke  # 发一个 KeyEvent，监听 push 10 秒
```

### 3.5 三个必踩的坑

| 现象 | 原因 | 处理 |
|---|---|---|
| 输入源列表里有、能切过去，但**打不出字** | 纯 ad-hoc 签名的 IME 在 macOS 26+ 上 IMK 不拉起控制器 | 跑 `sign-setup` 建自签证书后重装；`codesign --force --sign -` 重签救不了 |
| 重装后偶发切不过去 / 设置里状态不对 | TIS 与输入源列表是登录会话级缓存 | **注销重登**，不要往「代码坏了」方向查 |
| 命令直通车按键合成、智能配对光标回退**静默不工作**，但辅助功能开关是亮的 | 自签证书的授权钉在当次构建的 cdhash 上，重新部署即失效 | `tccutil reset Accessibility to.feng.inputmethod.WindInput` 后重新授权；根治是换带 Team ID 的证书 |

另外：`install_app` 装完会删掉 `build/` 里的 `.app`（防止 LaunchServices 把同 bundleID 的中间产物
登记成重复输入源），所以 `8s` 找不到 `.app` 时会自动转成「先构建再打包」。
`u` / `ud` 只删 `service/` 子目录，`~/Library/Application Support/WindInput[Dev]/` 下的
`config.toml` 与用户 `data/` 保留。

## 4. Windows

### 4.1 构建与安装

```powershell
.\scripts\dev.ps1          # 交互菜单
.\scripts\dev.ps1 1        # release 全构建 → build\
.\scripts\dev.ps1 d1       # dev 全构建 → build_dev\
.\scripts\dev.ps1 p1       # 系统安装（自动 UAC 提权）
.\scripts\dev.ps1 pd1      # 安装 dev 变体
```

`1` 依次构建核心 → TSF → 设置程序 → 便携启动器 → 词库数据 → 数据校验，产物目录内容**等于**安装目录内容。
单模块重编：`m1`（TSF x64+x86）、`m2`（核心 exe）、`m3`（设置）、`m4`（便携启动器），前加 `d` 为 dev。

`build\` 里的东西：

| 文件 | 说明 |
|---|---|
| `wind_input.exe` | 核心服务（`wind_service`，dev 为 `wind_input_dev.exe`） |
| `wind_input_ext.exe` | 扩展程序宿主（核心按 exe 同目录找它） |
| `wind_input_sync.exe` | 数据同步进程（同上） |
| `wind_cli.bat` | CLI 包装器：`wind_cli.bat config get ui.theme.name` |
| `wind_tsf.dll` / `wind_tsf_x86.dll` | TSF 接口层（x64 宿主 / 32 位宿主各一份） |
| `wind_setting.exe` | 设置程序（邻仓缺席则没有） |
| `wind_portable.exe` | 便携启动器（邻仓缺席则没有） |
| `data\` | 运行时词库 + 配置源文件 |

装完按 `Win + Space` 切换。部署目标默认在 `Program Files\WindInput[Dev]`，
可在 `scripts\deploy.local.ps1` 覆盖。

设备上只想跑绿色版（不注册 COM、不写自启）：

```powershell
.\scripts\dev.ps1 pb1     # 便携部署 → $WIND_DIR_PORTABLE_RELEASE（deploy.local.ps1 可改）
```

便携目录**不能**落在 `Program Files\` 或 `Windows\` 下——`wind_portable` 探测到自身在受保护目录会直接
拒绝启用便携模式（所以脚本默认给的是 `D:\WindInputPortable`）。便携用户数据在 `<便携目录>\userdata\`，
重新部署与卸载都保留它。

### 4.2 打包安装包 / 便携包

```powershell
.\scripts\dev.ps1 8      # 安装包：全构建 + 打包 → dist\WindInput-Setup-<版本>.exe (+ .sha256)
.\scripts\dev.ps1 8s     # 跳过编译，直接打包现有 build\
.\scripts\dev.ps1 9      # 便携包 → dist\WindInput-Portable-<版本>.zip
.\scripts\dev.ps1 9s     # 跳过编译
```

dev 变体产物名为 `WindInputDev-Setup-…` / `WindInputDev-Portable-…`。

- `8` 依赖 `../wind-installer`（通用安装器生成器）：清单基底是 `config/app.toml`，脚本只替换
  `[app]`/`[ime]`/`[package]` 三段为变体值与机器路径。邻仓不在场直接失败。
- `9` 不依赖安装器：`build\` 内容打成 zip，内含便携标记，不含 `userdata\`。
- **默认不签名**。要签：`.\scripts\dev.ps1 sign 8`（签名次数按月计费，不写 `sign` 一次都不消耗）。
  发版前用 `verify-sign` 验 `dist\`；`sign-status` 查证书与签名会话。

**Windows on ARM**（`-Arch arm64`）：

```powershell
.\scripts\dev.ps1 -Arch arm64 d1     # → build_dev_arm64\
.\scripts\dev.ps1 -Arch arm64 8      # → dist\WindInput-Setup-<版本>-arm64.exe
```

ARM64 包里 TSF 是「ARM64X 转发器 + arm64 / x64 / x86 三份实现」，构建后按 PE 头校验。
支持的命令集：`1`/`d1`、`m1..m4`/`dm1..dm4`、`k`/`l`、`8`/`9` 打包、`stage`/`unstage`、`sign`；
**部署尚未接线**，`-Arch arm64 p1` 会被显式拒绝（部署布局仍按 x64 写死）。

### 4.3 远程编译机（可选）

编译吃满 CPU 时，把构建整体转到另一台 Windows 机器，产物回传本机、部署仍在本机：

```powershell
copy scripts\build.local.ps1.example scripts\build.local.ps1   # 填内网地址与账号（不入库）
.\scripts\dev.ps1 d1           # 自动转发
.\scripts\rc.ps1 test -p wind-coordinator   # 细粒度 cargo
$env:WIND_NO_REMOTE = "1"      # 临时回落本机
```

不建 `build.local.ps1` 时行为与从前一致。同一台编译机同时只跑一个构建（脚本自动排队），
因为全构建开头会清空 `build[_dev]/`，并发会互相删产物。中断导致锁卡死时用 `dev.ps1 runlock`。

## 5. Linux

Linux 上分三条互不相干的链路，别混在一起。

### 5.1 出 Windows 产物（`scripts/dev.sh`）

**构建类命令默认转发到 Windows 编译机**，本机只做 `k` / `l` / `t`：

```bash
cp scripts/build.local.example scripts/build.local   # 填编译机 SSH；不建则构建类命令硬失败
./scripts/dev.sh k          # cargo-xwin check（本机）
./scripts/dev.sh l          # clippy
./scripts/dev.sh t          # cargo test（本机原生跑）
./scripts/dev.sh ci         # fmt --check + clippy + test
./scripts/dev.sh 1          # 全构建（转发编译机，产物回传 build/）
./scripts/dev.sh 8          # 安装包（转发编译机打包，回传 dist/）
./scripts/dev.sh p1         # 推送到靶机（deploy.local 配置 SSH）
```

⚠️ 转发出去打出的安装包 / 便携包**未签名**，只能用来自测安装流程，不能发版（发版走 `stage` →
本机 `unstage` → `sign 8s` 那条链，见 [docs/design/release-from-linux.md](docs/design/release-from-linux.md)）。

为什么不本机出交付物：clang / cargo-xwin 交叉编出的 `wind_tsf.dll` 在带安全加固的宿主
（企业微信 / TIM 等）里 COM 激活失败，同 commit 的原生 MSVC 版正常——差异在工具链代码生成层，
换 cargo-xwin 的用法或版本都无效。`WIND_BUILD_LOCAL=1` 能强行本机出二进制，但那份**不能部署、
不能发版**。

### 5.2 Fcitx5 前端（`wind_linux`）

```bash
# addon
cmake -S wind_linux -B wind_linux/build/cmake -G Ninja
cmake --build wind_linux/build/cmake
cmake --install wind_linux/build/cmake --prefix /usr
# 无 root 时装到用户前缀，再让 fcitx5 去那儿找：
#   cmake --install wind_linux/build/cmake --prefix ~/.local
#   export FCITX_ADDON_DIRS=~/.local/lib/fcitx5 FCITX_DATA_DIRS=~/.local/share

# 服务必须开 linux-host 特性
cd wind_input && cargo build --release -p wind_service --features linux-host
```

`make -C wind_linux test` 只跑纯逻辑单测（不需要 Fcitx5 头文件与 CMake 配置）。

跑完在「Fcitx5 配置」里把清风输入法加进输入法列表；系统输入法框架必须是 Fcitx5，改完注销重登。
端到端（真 fcitx5 + DBus 扮演的应用 + 打字断言上屏）：

```bash
scripts/linux/bootstrap-sdk.sh      # 一次性：把 SDK 解到用户前缀，不写 /usr
scripts/linux/e2e.sh
```

### 5.3 安装包

```bash
scripts/linux/package-deb.sh                    # → dist/linux/windinput_<版本>_<架构>.deb
scripts/linux/verify-deb.sh <deb> amd64         # 架构 / ELF / glibc ≤ 2.35 / 文件齐全 / 权限
scripts/linux/package-rpm.sh                    # 复用同一棵安装树 → .rpm（试验性）
```

- `.deb` 必须在 **Ubuntu 22.04** 容器里构建（`scripts/linux/docker/jammy.Dockerfile`）：更新的
  发行版会引入 `GLIBC_2.38+` 符号，22.04 上装不了。需要 docker，且 `DATA_DIR`（默认
  `build_dev/data`）与 `../wind-setting` 都要在。
- 包内布局：`/usr/lib/windinput/{wind_input,data/,wind_setting}`、
  `/usr/lib/<multiarch>/fcitx5/libwindinput.so`、`/usr/share/fcitx5/{addon,inputmethod}/windinput.conf`。
- CI 的原生产物会重命名为发布资产名 `WindInput-<版本>-linux-<架构>.deb`，与 Windows / macOS 同口径。

Nix（任意发行版 / NixOS）：

```bash
nix build .#windinput     # 汇总包（服务 + addon + 设置 + 桌面集成）
nix develop               # 开发环境
```

运行期目录：配置 `~/.config/WindInput[Dev]`，缓存与日志 `~/.local/share/WindInput[Dev]/logs`，
socket 走 `$XDG_RUNTIME_DIR/WindInput[Dev]/`（无该变量时兜底 `/tmp/wind_input[_dev]-<uid>/`，
`WIND_INPUT_RUNTIME_DIR` 可显式覆盖）。

## 6. 只验证输入逻辑（三平台通用）

改引擎 / 词库 / 候选逻辑时不必先装输入法——REPL 直接吃数据目录，打印「编码 → 候选」：

```bash
cd wind_input
cargo run --release -p wind-repl -- /path/to/data
```

或让脚本自己挑数据目录（Windows/Linux 挑 `build_dev/data`，macOS 挑 `build_mac/data`）：

```bash
./scripts/dev.sh r          # .\scripts\dev.ps1 r / scripts/mac/dev.sh r
```

交互：输入编码回车看候选，`:l` 列方案，`:s <id>` 切方案，`:q` 退出。

服务二进制本身也带离线 CLI（不启动服务，处理完就退出）：

```bash
cargo run --release -p wind_service -- help
cargo run --release -p wind_service -- config get ui.theme.name
```

CLI 子命令：`config` / `schema` / `theme` / `dict` / `phrase` / `backup` / `restart` / `ui` / `ime` / `sync` / `system`。
`config list|describe|get|export|check` 纯本地可用；`set` / `import` 优先经 RPC 交给运行中的 core 热重载。

## 7. 测试

```bash
cd wind_input
cargo test --workspace --no-fail-fast
```

**数据类用例依赖仓库根的 `build_dev/data`**：Windows / Linux 跑过 `gd` 就有了；macOS 的 `gd`
写的是 `build_mac/data`，需要补一个链接，否则这批用例大多直接 `return`（显示 ok、耗时 0.0x 秒）：

```bash
mkdir -p build_dev && ln -sfn ../build_mac/data build_dev/data
```

少数用真实数据做基线比对的用例（如 `wind-coordinator` 的 `ui_stream_golden`、`session_output`）
在缺数据时**本地直接 panic**，只在设了 `CI` 环境变量时打印原因跳过——这是刻意的，本地不允许悄悄跳过。
所以「跳过」不等于「通过」：看到 0.0x 秒全绿，先确认 `build_dev/data` 在位。

只跑刚改的那一块（避免重链接全部测试二进制）：

```bash
./scripts/dev.sh tt -p wind-coordinator --test it <模块名>::
./scripts/dev.sh tt -p wind-engine --test it <模块名>::<用例名>
```

`tt` 只有 Linux 的 `dev.sh` 提供（它会先跑 `check-it-tests.sh` 自检，再用受限并行槽跑 cargo）。
macOS / Windows 上等价写法是直接敲 cargo：

```bash
cargo test -p wind-coordinator --test it <模块名>::
```

提交前对齐 CI：`dev.sh ci` / `dev.ps1 ci` / `scripts/mac/dev.sh ci`（fmt 检查 + clippy + 全部测试）。

## 8. 产物与目录一览

| 路径 | 内容 | 谁产生 |
|---|---|---|
| `wind_input/target/<profile>/` | cargo 中间产出（`release` / `dev-variant`；通用二进制在 `universal/`） | `cargo` |
| `build/`、`build_dev/` | Windows / Linux 的全构建产物，内容 = 安装目录内容 | `dev.ps1` / `dev.sh` |
| `build_arm64/`、`build_dev_arm64/` | Windows on ARM 产物 | `dev.ps1 -Arch arm64` |
| `build_mac/data` | macOS 组装好的运行时数据（安装数据源） | `scripts/mac/dev.sh gd` |
| `wind_macos/build/*.app` | 拼好的 `.app` 壳（装完即被清理） | `scripts/mac/dev.sh m1` |
| `wind_macos/dist/` | macOS `.pkg` | `scripts/mac/dev.sh 8` |
| `dist/` | Windows 安装包 / 便携包 / 发布中转包（`*-Stage-*.zip`） | `dev.ps1 8/9/stage` |
| `dist/linux/` | `.deb` / `.rpm` | `scripts/linux/package-*.sh` |
| `.cache/` | 下载的词库与生成物（gitignore，可随时删） | `gen-data` |

以上全部在 `.gitignore` 里（`build/`、`dist/` 是通配规则，所以 `wind_macos/build`、`wind_macos/dist`
一并被忽略），不随仓库提交。

产物文件名（版本号来自 `docs/VERSION`）：

| 平台 | 产物 |
|---|---|
| macOS | `WindInput-<版本>-macOS.pkg`（dev 为 `WindInputDev-…`），含服务 + `.app` + 设置 app + 数据 |
| Windows | `WindInput-Setup-<版本>.exe` + `.sha256`；便携包 `WindInput-Portable-<版本>.zip`；发布中转 `WindInput-Stage-<版本>.zip` |
| Linux | `windinput_<版本>_<架构>.deb`（含服务 + addon + 设置 + 数据） |

## 9. 排错速查

| 现象 | 先查什么 |
|---|---|
| 候选为空 / 五笔打不出词 | 是否跑了 `gen-data`；`data/` 是否与可执行文件同目录（服务按 `current_exe().parent()/data` 定位） |
| 测试「全绿」但只用 0.0x 秒 | `build_dev/data` 不在位，数据类用例直接返回或 panic——见 §7 |
| 装完切不过去 / 打不出字（macOS） | 签名方式（§3.5）；辅助功能授权是否随重部署失效 |
| 打出来的包没有设置程序 | `../wind-setting` 不在场，构建时被跳过了 |
| 安装包里 `data/` 明显偏小 | 没跑 `gd`；全构建末尾的数据校验会拦下并中止，别绕过 |
| 版本号显示成 0.0.0 或旧版本 | `docs/VERSION` 内容；它是唯一真源，改完重编对应产物 |
| 构建类命令在 Linux 上直接失败 | 没建 `scripts/build.local`（§5.1），这是刻意的 |
| clippy 只报一个错、改完再冒一个 | 手敲 `cargo clippy` 没带 `--keep-going`；用脚本的 `l`（已带），CI 额外加 `-D warnings` |

## 10. 一次走通的最小路径

**macOS（本机开发）**

```bash
./scripts/mac/dev.sh hooks && ./scripts/mac/dev.sh sign-setup
./scripts/mac/dev.sh d1 && ./scripts/mac/dev.sh pd1
# 系统设置 → 键盘 → 文本输入 → 添加「清风输入法开发版」
./scripts/mac/dev.sh status
```

**Windows（本机或编译机）**

```powershell
.\scripts\dev.ps1 hooks
.\scripts\dev.ps1 1         # 全构建 → build\
.\scripts\dev.ps1 p1        # 装到本机；只想核对安装流程就出 8
```

**只改核心逻辑（任一平台）**

```bash
./scripts/mac/dev.sh gd && ./scripts/mac/dev.sh r    # macOS
./scripts/dev.sh gd && ./scripts/dev.sh r            # Linux（数据落 build_dev/data）
.\scripts\dev.ps1 gd; .\scripts\dev.ps1 r            # Windows
```

不装输入法也能验候选：REPL 只读数据目录，不走管道、不拉服务、不碰 TSF。
