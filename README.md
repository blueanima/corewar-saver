# 磁芯大战屏幕保护 / Core War Screensaver

桌面一闲，8000 格环形内存里六支 Redcode 战士互相覆写、投弹、分裂，直到只剩一个存活。macOS 原生 `.saver`，中英双语：普通步骤直接跑，只在关键步骤定格、解说。

Idle the desktop into an 8000-cell circular MARS arena where six Redcode warriors overwrite, bomb, and split until one survives. Native macOS `.saver`, bilingual UI: ordinary steps run straight through, freezing only on key tactical moments with commentary.

**[下载最新版 / Download latest](https://github.com/blueanima/corewar-saver/releases/latest)**
·
**[CoreWar.saver.zip](https://github.com/blueanima/corewar-saver/releases/download/v1.1.0/CoreWar.saver.zip)**

macOS 14.0+ / Apple Silicon（arm64）。无需第三方依赖，内置 C 语言 MARS 引擎与原生 `ScreenSaverView`。

macOS 14.0+ / Apple Silicon (arm64). Zero third-party dependencies — self-contained C MARS engine plus a native `ScreenSaverView`.

## 安装 / Install

1. 下载 `CoreWar.saver.zip` 并解压；双击 `CoreWar.saver`，或把它拖进 `~/Library/Screen Savers/`。
2. 打开「系统设置 → 墙纸 → 屏幕保护程序」，在「其他」里选 **Core War**，点「选项」调整参数。
3. 若提示「无法验证开发者」（本地 ad-hoc 签名），右键 `CoreWar.saver` → 打开，或在「隐私与安全性」点「仍要打开」。

1. Download and unzip `CoreWar.saver.zip`; double-click `CoreWar.saver`, or drag it into `~/Library/Screen Savers/`.
2. Open **System Settings → Wallpaper → Screen Saver**, pick **Core War** under *Other*, then click **Options** to tune.
3. If macOS says the developer cannot be verified (ad-hoc signature), right-click `CoreWar.saver` → **Open**, or click **Open Anyway** in *Privacy & Security*.

> 替换已安装版本前建议先 `Cmd+Q` 完全退出系统设置，否则屏保宿主可能仍加载旧包。
> Quit System Settings completely (`Cmd+Q`) before replacing an installed build, otherwise the host may keep the old bundle loaded.

## 截图 / Screenshots

宽屏运行态：左侧核心战场（读射线画出谁在读哪一格、进程丝线描出指令指针轨迹，左下角常驻「当前步骤」解读卡），右侧环形拓扑 / 战士状态 / 步骤摘要（重复折叠为 `×N`）/ 关键事件与解说，底部为中英双语图例（战士颜色、进程白点、DAT 炸弹红闪、亮度衰减、起点方块）。

Wide live view: core arena on the left (read rays show which cell each process reads, filaments trace instruction-pointer paths, with a live "Now Executing" readout in its lower-left corner), ring topology / warrior telemetry / folded step digest (`×N` repeats merged) / key events with commentary on the right, plus a bilingual legend along the bottom.

![宽屏运行 / Wide live](docs/screenshots/wide-live.png)

关键点定格：默认 24 周期/秒直跑，冷却窗口内的最高优先级事件（击杀 > 扫描命中 > 分裂 > 投弹）触发定格 3.2 秒，右侧中英解说卡说明这一步在做什么；两次定格之间至少连续运行 4.5 秒。

Key-point freeze: runs at 24 cycles/s by default; the highest-priority event since the last pause (kill > scan hit > split > bomb) freezes the arena for 3.2 s with a bilingual commentary card, with at least 4.5 s of uninterrupted running between freezes.

![关键点解说 / Key-point commentary](docs/screenshots/key-commentary.png)

可选的自动原理暂停：在配置里打开后，每段运行结束冻结并展示六条磁芯大战原理之一，随后自动继续（默认关闭，不打断运行）。

Optional principle pause: when enabled in Options, freezes after each run interval to explain one of six Core War principles, then resumes automatically (off by default so the run is never interrupted).

![宽屏讲解 / Wide analysis hold](docs/screenshots/wide-hold.png)

系统设置预览窗（窄屏）自动重排为上方战场 + 下方 2×2 卡片，不挤压、不留大片空白。

Narrow System Settings preview pane reflows to arena on top plus a 2×2 card grid below — no cramped columns or empty gaps.

![紧凑预览运行 / Compact live](docs/screenshots/compact-live.png)

![紧凑预览讲解 / Compact analysis hold](docs/screenshots/compact-hold.png)

系统设置里的封面图标，取自真实运行画面。

System Settings cover thumbnail, captured from a real running frame.

![封面缩略图 / Cover thumbnail](docs/screenshots/thumbnail.png)

## 原理与特性 / Principles & Features

- **8000 格环形内存 / 8000-cell ring**：地址 7999 的下一格是 0；指令和数据共存于同一地址空间。
- **进程轮转 / Process queue**：每周期执行队首进程一条指令后放回队尾，`SPL` 分裂出的进程一起排队抢周期。
- **覆写即攻击 / Overwrite is the weapon**：没有独立攻击指令，`MOV` 把指令写进对手执行路径；格子颜色代表最后写入者，亮度随写入时间衰减。
- **DAT 即炸弹 / DAT as bomb**：把 `DAT` 写进别人代码就是投弹，红色闪点为落点；执行到 `DAT` 的进程立即终止。
- **扫描与增殖 / Scan & split**：`CMP` 扫描目标，`SPL` 指数扩张；战士全部进程消亡即出局，最后存活者胜出。
- **六个经典战士 / Six classic warriors**：`imp` 小鬼、`dwarf` 矮人、`paper` 纸片、`stone` 石头、`scanner` 扫描器、`vampire` 吸血鬼；三组预设可切换。
- **重复自动合并 / Folded step digest**：默认 24 周期/秒运行，连续相同的指令自动折叠成一条并显示 `×N` 重复次数；左下角常驻「当前步骤」卡显示正在执行的 Redcode 与中英含义，不刷屏。
- **只在关键步骤定格 / Freeze only on key points**：冷却窗口内按优先级（击杀 > 扫描命中 > 分裂 > 投弹）挑一个事件定格 3.2 秒，两次定格之间至少连跑 4.5 秒；事件面板下半部的中英解说卡解释「发生了什么、后果是什么」，其余步骤全部直接跑过。
- **步骤摘要 / STEP DIGEST**：显示最近折叠后的周期、战士、地址与反汇编，底部固定统计折叠率与指令含义，文字自动截断不重叠。
- **读射线与进程丝线 / X-ray core**：独立只读事件环记录 A/B 读地址，扫描读画虚线弧与目标环、进程指针连成渐隐丝线；不改引擎数值行为（Read rays & process filaments, engine values untouched）。
- **真磷光 CRT / Metal phosphor CRT**：Metal 单 pass 做磷光余晖累积、玻璃曲率、RGB 微色散、辉光与扫描线荫罩；P1 绿、琥珀、柔玫瑰配色；可选的自动原理暂停（3–30 秒运行 / 1.5–10 秒暂停）默认关闭。
- **全界面中英双语 / Fully bilingual**：配置弹框、HUD、四个遥测面板、图例、讲解卡片、事件类型与指令提示全部中英对照（Redcode 指令保留原语法）。

## 配置项 / Options

| 项目 / Option | 中文 | English |
| --- | --- | --- |
| Warrior set / 战士组合 | 六战士混战 / 复制者对轰炸机 / 经典小鬼对矮人 | All-out melee (6) / Replicator vs bomber (3) / Classic imp vs dwarf (2) |
| Speed / 速度 | 4–480 周期/秒，默认 24 | 4–480 cycles/s, default 24 |
| Phosphor decay / 磷光衰减 | 60–6000，默认 1800 | 60–6000, default 1800 |
| Auto principle pause / 自动原理暂停 | 开关，默认关（不打断运行） | Toggle, off by default (run-through) |
| Run interval / 运行时长 | 3–30 秒，默认 18（仅自动原理暂停开启时生效） | 3–30 s, default 18 (only with auto principle pause on) |
| Hold duration / 暂停时长 | 1.5–10 秒，默认 5.5（仅自动原理暂停开启时生效） | 1.5–10 s, default 5.5 (only with auto principle pause on) |

## 从源码构建 / Build from source

需要 Xcode Command Line Tools（`clang`、`codesign`、`iconutil`）。

Requires Xcode Command Line Tools (`clang`, `codesign`, `iconutil`).

```bash
./build.sh --help       # 查看全部参数 / show all options
./build.sh              # 编译到 build/CoreWar.saver / build the bundle
./build.sh --render     # 渲染预览并生成缩略图与图标 / render previews, thumbnail & icon
./build.sh --proto-render  # 四模式同种子回归对比图 / A/B regression comparison shots
./build.sh --install    # 构建、生成图标并安装到 ~/Library/Screen Savers/
./build.sh --verify     # 验证已安装 bundle / verify installed bundle
./build.sh --run --fullscreen   # 原生全屏运行器，空格暂停/继续 / live fullscreen runner
```

引擎回归测试 / Engine regression test:

```bash
clang -std=gnu11 -O2 -Wall -Wextra src/mars.c src/test_mars.c -o build/test_mars && ./build/test_mars
```

> macOS 26/27 起直接命令行启动 `ScreenSaverEngine` 加载 ad-hoc 签名的 `.saver` 会因 library validation 失败。验证请用「系统设置 → 屏幕保护程序 → Core War → 预览」，或 `./build.sh --run --fullscreen`。
> On macOS 26/27, launching `ScreenSaverEngine` directly from the command line fails library validation for ad-hoc `.saver` bundles. Use System Settings preview or `./build.sh --run --fullscreen` instead.

## 目录 / Layout

```text
src/mars.h, src/mars.c        Redcode 编译与 MARS 引擎 / Redcode compiler & MARS engine
src/CoreWarView.h, .m         ScreenSaverView、渲染、双语 UI / view, rendering, bilingual UI
src/crt_pass.h, .m            Metal 单 pass 磷光光学 / Metal single-pass phosphor optic
src/proto_render.m            四模式回归对比渲染 / A/B regression renderer
src/Info.plist                bundle 元数据与图标 / bundle metadata & icon
src/render_test.m             多尺寸预览渲染 / multi-size preview renderer
src/verify.m                  安装后验证 / installed-bundle verification
src/live_preview.m            原生全屏预览 / native fullscreen runner
src/test_mars.c               引擎回归测试 / engine regression test
build.sh                      构建、图标生成、安装与验证 / build, assets, install & verify
docs/screenshots/             截图 / screenshots
dist/CoreWar.saver.zip        成品包 / ready-made bundle
```

## 许可 / License

MIT — 见 [LICENSE](LICENSE)。

MIT — see [LICENSE](LICENSE).
