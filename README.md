# AgentOS

一个以 Agent 为一等公民的操作系统，目标是让人和 AI 更顺畅地协作：Agent 通过各种输入设备接收人的意图，通过输出设备与人沟通并展示自己的工作。

https://github.com/user-attachments/assets/922fcc6d-afb6-45be-a5b1-0dbdb7bcf400

<sub>▶ 介绍视频（2 分 34 秒，1080p，带字幕和配乐；播放不了时看仓库里的 [docs/media/agentos-intro.mp4](docs/media/agentos-intro.mp4)）：意图变成计划、唯一的任务内核、风险分级与污点、沙箱与调用时限、v0.5 的新能力（网页、文件、定时任务、微信）、原生桌面的主题与键盘菜单、回放与提示注入评测、两种安装方法。</sub>

AgentOS 构建在 Linux 内核之上，在用户态自建完整的 Agent OS 层：意图总线、Agent 运行时、统一的感知/表达设备抽象，以及基于能力令牌和风险分级的权限模型。

## 项目状态

截至 2026-11-27：

- **版本**：最新发布版是 **v0.5.0**（2026-11-27），[Releases](https://github.com/Integ/agentos/releases/tag/v0.5.0) 里有 Debian 和 Ubuntu 两种镜像和在线更新包，内容见[更新日志](CHANGELOG.md)。v0.3.0 没有单独发布，它的内容包含在 v0.4.0 里。
- **一个任务内核**：`agentos-taskd` 是唯一的后台服务：持久任务、多轮规划、子 Agent、黑板、MCP、插件、智能家居、PIN、哈希链审计、按住说话和朗读都在这里。镜像里它作为桌面用户的服务随登录启动；图形桌面 `agentos-shell`、终端工作台 `agentos`、Web Shell 和 `agentos mcp` 都通过同一个协议连接它。旧的 `agentosd` 已删除，它在 `~/.local/share/agentos` 里的笔记、PIN、插件、黑板和配置会在任务服务第一次启动时迁到 `~/.local/state/agentos`；见[架构](docs/architecture.md)。给写代码的 Agent 的说明在 [AGENTS.md](AGENTS.md)。
- **当前重点**：任务内核的安全、能力和单独安装；原生桌面为[主题、键盘菜单、状态栏和唤起管家](https://github.com/Integ/agentos/issues/60)解冻。Web Shell、设置助理、语音、智能家居、自我改进和镜像已冻结，只修 bug 和安全问题，不加新功能（见 [AGENTS.md](AGENTS.md#当前重点与冻结)）。
- **CI 覆盖**：Ubuntu 上的格式、Clippy、全部测试和在线更新模拟测试；macOS 和 Rust 1.88 上任务内核一侧的测试；Web Shell 的前端测试；cargo-deny。
- **还没有验证**：
  - v0.5.0（合并 `agentosd` 之后）：任务服务上的按住说话和朗读只用脚本化的录音、识别和播放命令测过，没有接真实麦克风、扬声器和语音接口；桌面窗口没有实际打开看过；从 v0.4.0 在线升级只在模拟的安装根目录里测过；没有跑镜像构建和 QEMU 冒烟测试。
  - 任务服务一侧（v0.4.0 时列出）：OpenAI 兼容接口在任务服务上跑过一轮真实请求（线程、提问、取消、用量、外部调用方），Claude 接口、裁判、真实的 MCP 客户端和 server、Home Assistant 没有；v0.4.0 新增的提问面板和用量显示在 Web Shell 和原生桌面上没有实际操作过。v0.4.0 的镜像在 QEMU 冒烟测试里通过了任务服务、`agentos` 命令和 MCP 的自检，以及登录后桌面用户的任务服务启动。
  - 真机（v0.2.0 发布时列出，之后没有更新过）：Caps Lock 按键说话和指示灯、真实麦克风和扬声器；真实的 Home Assistant 和 MCP 服务器；从一个发布版本在线升级到下一个发布版本（v0.2.2 的 `agentos-update` 安装 v0.4.0 更新包只在模拟的安装目录里测试过）。v0.2.2 的修复来自 Intel N100 小主机和笔记本上的真机测试。

已知缺口：

- 内置能力与服务同进程运行，没有进程隔离；插件和 MCP server 在 bubblewrap 沙箱里（没有可用沙箱的机器上，MCP server 要你在配置里明确允许才会启动）。不能中止的调用超过时限后转到后台运行完，在后台运行的调用没有数量上限。见[架构](docs/architecture.md#其他边界)。
- 没有本机唤醒词（见 [docs/voice.md](docs/voice.md)）。
- Web Shell 是浏览器里的本地界面，不是桌面合成器；实时语音会把音频发给模型服务，不是全本地语音。

## 现在能做什么

- **管家 Agent + 子 Agent**：用自然语言下达意图，管家拆解任务、派给子 Agent；任务持久保存，同时可以做几件事，重启后未完成的任务如实标为“已中断”，不会自动重做可能已经生效的步骤；子 Agent 通过共享黑板协作，可选模型裁判在有影响的步骤前复核。见 [docs/agents.md](docs/agents.md)。
- **云端大模型规划**：Claude（默认 `claude-opus-5-5`）或任意 OpenAI 兼容接口（OpenAI、DeepSeek、通义千问、Ollama 等）；也有离线规则规划器。限流和 5xx 自动重试。
- **玻璃风格桌面**：WebKit 写的 `agentos-shell`，带玻璃风格终端和确认弹窗。见 [docs/shell.md](docs/shell.md)。
- **图形设置助理**：首次进入桌面时出现 Liquid Glass 风格的设置助理，一页一件事：Wi‑Fi、模型接口（带 DeepSeek/通义千问/Ollama 预设）、语音、Home Assistant（可当场测试连接）、PIN、安装到硬盘。系统菜单「网络和 AI 设置…」可随时重新打开。见 [docs/shell.md](docs/shell.md#设置助理)。
- **语音输入与朗读**：按住麦克风按钮或 **Caps Lock** 说话，松开发送，Caps Lock 指示灯就是录音灯；回复可以读出来。只在按住时录音，没有唤醒词。见 [docs/voice.md](docs/voice.md)。
- **智能家居**：接入 Home Assistant，开灯、调空调是 L1，场景脚本是 L2，开锁、撤防、开车库门是 L3。见 [docs/smart-home.md](docs/smart-home.md)。
- **网页、文件、定时任务、系统管理**：`web.fetch` 读公开网页（不能访问本机和局域网），`files.*` 只能读写一个工作区目录（默认 `~/AgentOS`，替换前自动备份），`schedule.*` 让一句话在指定时间或每天、每周自动执行；`system.*` 直接管理这台电脑（时区、网络时间同步、systemd 服务、系统日志，其他命令每次要 PIN）；都经过策略和审计。见 [docs/capabilities.md](docs/capabilities.md)。
- **微信**：`agentos wechat login` 扫码绑定微信官方的 ClawBot，`agentos wechat` 之后在微信里和 AgentOS 说话；只听绑定的那个人，微信里不能批准。见 [docs/wechat.md](docs/wechat.md)。
- **MCP 工具**：`mcp.json` 里配置的 MCP server，工具自动成为管家的能力；server 在 bubblewrap 沙箱里运行。见 [docs/mcp.md](docs/mcp.md)。
- **自我进化**：让 AgentOS 给自己写新能力，以沙箱插件形式安装，可回滚。见 [docs/self-evolution.md](docs/self-evolution.md)。
- **自我改进**：体检报告指出哪里做得不好；回放把过去的任务交给现在的系统、对比结局，可以当回归检查；打开后在空闲时从自己的历史里学经验和技能，回放证明明显变好才自动采用，变差就自动撤回，随时可以撤销。学到的东西改不了权限。见 [docs/self-improvement-research.md](docs/self-improvement-research.md) 和 [架构](docs/architecture.md#自我改进体检回放与学习)。
- **安全模型**：能力令牌 + 风险分级确认（L0–L3）；污点追踪（网络插件、MCP 输出会让后续有影响的操作都要确认）；L3 操作必须设置 PIN 并在批准时输入；批准只在屏幕上进行，说话不能批准；审计日志带 SHA-256 哈希链，可校验；插件有 bubblewrap 沙箱和资源上限（内存 1 GiB、CPU 10 秒等）；MCP server 也在 bubblewrap 沙箱里，有自己的私有主目录，看不到你的主目录和 AgentOS 自己的文件；每个能力调用都有时限。能挡住多少提示注入、要多确认几次，见[提示注入评测](docs/injection-eval.md)。
- **一等公民的 Agent（v0.4）**：任务并行执行（默认同时 4 个）；会话线程让你接着上一句话说；缺信息时 Agent 用 `ask.user` 停下来问你；每个任务有规划轮数、token 和执行时长预算，用量写进任务和审计；`agentos preauthorize` 事先许可一类 L1/L2 调用；`agentos mcp --caller …` 让别的 Agent 通过 MCP 使用 AgentOS。见 [docs/v0.4-design.md](docs/v0.4-design.md)。
- **持久任务与多个界面（v0.3）**：`agentos-taskd` 把任务放在后台服务里，命令行、终端工作台、浏览器和原生桌面通过同一个 Unix socket 协议连接；关掉界面任务照常进行，历史可分页，变更实时通知，批准绑定到具体任务的具体步骤。见 [docs/persistent-workspace.md](docs/persistent-workspace.md)。
- **情景式 Web Shell（v0.3）**：语音优先的浏览器界面，模型根据真实任务和笔记组织画面（只能选组件、顺序和宽度）；WebRTC 实时语音可连续对话、开口打断，但语音不能代替批准。见 [docs/ambient-shell.md](docs/ambient-shell.md)。
- **稳健性与运维**：`agentos doctor` 一条命令诊断任务服务（连接、版本、规划器、沙箱、PIN、MCP、上次崩溃），每个问题写明怎么办，管家读的是同一份报告（说“诊断一下”）；任务服务崩溃时写入 journal 和 `crash.txt`、由用户服务退避重启，并在桌面「最近活动」里提示；journal 跨重启保留；`sudo agentos-update` 在线更新，先自检再替换，可回滚。见[排障](docs/troubleshooting.md)。

更多文档：

- 设计草案：[AgentOS 架构设计草案](https://claude.ai/artifact/RzRDjHkBbJVbnyFDRSZ4BN)
- 架构：[docs/architecture.md](docs/architecture.md)，[Unix socket 协议 v1](docs/protocol-v1.md)
- 自我改进：[docs/self-improvement-research.md](docs/self-improvement-research.md)
- 提示注入评测：[docs/injection-eval.md](docs/injection-eval.md)
- 任务服务、命令行与工作台：[docs/persistent-workspace.md](docs/persistent-workspace.md)
- 历史设计：[docs/v0.3-design.md](docs/v0.3-design.md)、[docs/v0.2-design.md](docs/v0.2-design.md)
- 安装：[docs/install.md](docs/install.md)，不写镜像装到已有的 Linux：[docs/install-standalone.md](docs/install-standalone.md)，在线更新：[docs/update.md](docs/update.md)
- 排障：[docs/troubleshooting.md](docs/troubleshooting.md)（先运行 `agentos doctor`）

## 安装到 PC

到 [Releases](https://github.com/Integ/agentos/releases) 下载镜像（目前是 v0.5.0，Debian 13 或 Ubuntu 24.04 两种），写进 U 盘，从 U 盘启动即可使用；设置助理里可以一键装到硬盘。需要 x86-64、UEFI 启动，安全启动可以保持开启。详见 [docs/install.md](docs/install.md)。

- 镜像自带 Intel、NVIDIA、MediaTek 显卡固件、声卡 SOF 固件和 CPU 微码，Intel N100 这类核显小主机可以直接进桌面。
- 内置 fcitx5 拼音输入法；笔记本触摸板默认开启轻触点击。
- 图形桌面起不来时自动退回文本模式（fbterm，中文正常显示），原因记在 `journalctl -t agentos-sway`。

### 装到已有的 Linux（不写镜像）

只想要任务内核（后台任务服务和 `agentos` 命令），不想重装系统：

```sh
git clone https://github.com/Integ/agentos && cd agentos && ./install.sh
```

装给当前用户（`~/.local/bin` 和 systemd 用户服务），不需要 sudo，最后运行 `agentos doctor` 告诉你还缺什么。可以重复运行，`./install.sh --uninstall` 卸载，状态目录和审计日志都保留。详见 [docs/install-standalone.md](docs/install-standalone.md)。

### 升级

已经装好的机器运行 `sudo agentos-update`（或系统菜单「检查更新…」），可 `--rollback`。详见 [docs/update.md](docs/update.md)。

- **从 v0.2.2 升级到 v0.4.0**：在线更新就能拿到全部内容，不需要重新写镜像（这一版没有新增系统软件包）。任务服务在下次登录或重启后开始运行。v0.2.2 里设置的 PIN 只属于 `agentosd`，要在「网络和 AI 设置…」里重新设置一次，两个守护进程才会一起用上；在那之前任务服务会拒绝不可逆的操作。
- **从 v0.4.0 升级到 v0.5.0**：在线更新即可，原有的 `agentos-update` 能装上新的更新包（里面带了它需要的 `agentosd` 垫片）。更新后重新登录，桌面才换成连接任务服务的新版本；任务服务第一次启动时把 `agentosd` 的笔记、PIN、插件、黑板和配置迁过来，所以只在 `agentosd` 里设置过的 PIN 也会被任务服务用上（任务服务已经有 PIN 时保留它自己的）。
- **从 v0.1.0 升级**：必须重新写入镜像（v0.1.0 的 `sudo` 会要密码，无法运行更新）。
- **从 v0.2.0 升级**：建议重新写入镜像。在线更新只更新 AgentOS 自己的文件，不会安装新的系统软件包，所以 v0.2.2 的显卡固件和输入法候选窗口修复拿不到。不想重装的话，在线更新后再运行（Ubuntu 镜像不需要第一条）：

  ```sh
  sudo apt install firmware-intel-graphics firmware-intel-misc firmware-nvidia-graphics firmware-mediatek firmware-sof-signed intel-microcode amd64-microcode
  sudo apt install fcitx5-frontend-gtk3 fbterm
  ```

## 仓库结构

```
crates/
  core/      词汇表：Intent、Percept、Expression、Capability，Sensor/Output trait
  runtime/   持久任务：状态、步骤、分页、通知、取消与重启中断
  ipc/       本地控制协议 v1：严格校验、有界帧与本机路径约定
  policy/    策略引擎：能力授权 + 风险分级确认 + 污点
  audit/     只追加审计日志：同步落盘、单一写入者、哈希链
  planner/   规划契约、离线规则规划器、Claude 与 OpenAI 兼容规划器
  services/  能力注册表、子 Agent、黑板、裁判、PIN、MCP、插件与自我进化、智能家居
  taskd/     任务内核 agentos-taskd：管家循环、内置能力、控制服务、自我改进（体检、回放、学习）
  cli/       agentos 命令与终端任务工作台
  web-shell/ 浏览器界面 agentos-web-shell：情景布局与连续实时语音
  shell/     原生桌面 agentos-shell：玻璃风格桌面与设置助理
  eval/      评测 agentos-eval：提示注入评测（替身能力、脚本化的最坏情况与真实模型）
image/       可启动磁盘镜像：构建脚本、系统集成文件（设置助理、会话脚本、agentos-update）、OTA 更新包、QEMU 冒烟测试
install.sh   独立安装：不写镜像，把任务内核装给已有 Linux 上的当前用户
docs/        各部分的文档；docs/media/intro-video/ 是介绍视频的源文件
```

## 快速开始

需要 Rust 1.88+。

在两个终端里分别启动任务服务和终端工作台（同一个临时状态目录，不动 `~/.local/state/agentos`）：

```sh
cargo run -p agentos-taskd -- --planner rule --state-dir /tmp/agentos-dev
cargo run -p agentos-cli -- --state-dir /tmp/agentos-dev workbench
```

各程序都支持 `--help` 和 `--version`（例如 `cargo run -p agentos-taskd -- --help`），写错的参数会报错退出，而不是被忽略。连不上或者行为不对时，运行 `cargo run -p agentos-cli -- --state-dir /tmp/agentos-dev doctor`，它会列出问题和办法（见[排障](docs/troubleshooting.md)）。

然后在工作台里输入意图，例如：

```
记一下 买牛奶
看看笔记
现在几点
清空笔记      # 可恢复的操作，说“恢复笔记”可以撤销
```

### 图形界面

```sh
cargo run -p agentos-taskd -- --state-dir /tmp/agentos-dev
cargo run -p agentos-shell -- --windowed --task-socket /tmp/agentos-dev/control.sock   # 需要 libwebkit2gtk-4.1-dev
```

![AgentOS 桌面](docs/images/shell-desktop.jpg)

按住界面上的麦克风按钮（或 Caps Lock）可以语音输入，配置方法见 [docs/voice.md](docs/voice.md)。界面说明见 [docs/shell.md](docs/shell.md)。

### 持久任务与情景式 Web Shell

在三个终端中分别启动（同一个状态目录）：

```sh
cargo run -p agentos-taskd -- --planner rule --state-dir /tmp/agentos-workspace
cargo run -p agentos-web-shell -- --state-dir /tmp/agentos-workspace
cargo run -p agentos-cli -- --state-dir /tmp/agentos-workspace workbench
```

打开 Web Shell 输出的完整本机链接。它支持模型根据任务和上下文生成受限布局、连续实时语音及开口打断；API 密钥仅由服务端读取。完整配置见[情景式 Shell](docs/ambient-shell.md)。

![情景式 Web Shell](docs/images/web-shell.jpg)

任务服务提供全部能力：把 `mcp.json`、`agents/` 放进状态目录，设置 `HASS_URL` / `HASS_TOKEN`，运行 `agentos-taskd --set-pin` 设置 PIN。原生桌面用 `cargo run -p agentos-shell -- --windowed --task-socket /tmp/agentos-workspace/control.sock` 连接同一个服务。命令行用法、状态目录和批准规则见 [docs/persistent-workspace.md](docs/persistent-workspace.md)。

### 用 Claude 做规划

设置 `ANTHROPIC_API_KEY` 后，`agentos-taskd` 自动改用 Claude 规划器（默认模型 `claude-opus-5-5`）：所有能力作为工具提供，模型返回的工具调用成为计划步骤，仍然逐步经过策略引擎；每轮的结果交还给模型，由它决定下一轮或回答（最多 8 轮）。工具和系统提示走提示缓存，紧挨着的只读调用一起执行，同样的调用原地打转时任务会停下并说明原因。

```sh
export ANTHROPIC_API_KEY=...
cargo run -p agentos-taskd -- --state-dir /tmp/agentos-dev                  # 自动使用 Claude
cargo run -p agentos-taskd -- --state-dir /tmp/agentos-dev --planner rule  # 强制使用离线规则规划器
```

可选环境变量：`AGENTOS_MODEL`（换模型）、`ANTHROPIC_BASE_URL`（换 API 地址）。

### 用 OpenAI 兼容接口做规划

任何兼容 OpenAI Chat Completions 的服务都可以（OpenAI、DeepSeek、通义千问、Moonshot，或本地的 Ollama、vLLM、LM Studio），需要支持 function calling。

接口地址是 OpenAI 自己（`https://api.openai.com/v1`，也是不设 `OPENAI_BASE_URL` 时的默认）时，规划器用 Responses API：OpenAI 较新的模型只有在这里才能一边推理一边调用工具，推理内容以加密形式随下一轮交回，不在 OpenAI 那边保存（`store: false`）。其他地址用 Chat Completions。用 `OPENAI_API=responses` 或 `OPENAI_API=chat` 可以指定。

```sh
# 云端服务
export OPENAI_API_KEY=...
export OPENAI_BASE_URL=https://api.deepseek.com/v1   # 不设则为 https://api.openai.com/v1
export OPENAI_MODEL=deepseek-chat
cargo run -p agentos-taskd -- --state-dir /tmp/agentos-dev --planner openai

# 本地 Ollama（不需要 key）
OPENAI_BASE_URL=http://localhost:11434/v1 OPENAI_MODEL=qwen3 cargo run -p agentos-taskd -- --state-dir /tmp/agentos-dev
```

规划器选择：`--planner claude|openai|rule`（或环境变量 `AGENTOS_PLANNER`）。不指定时，设置了 `ANTHROPIC_API_KEY` 就用 Claude，否则配置了 OpenAI 兼容接口就用它，都没有则用离线规则规划器。

### 自我进化

配置了大模型（Claude 或 OpenAI 兼容接口）后，可以在工作台或桌面里让 AgentOS 给自己写新能力：

```
学会：把摄氏度换算成华氏度   # 生成插件、沙箱自测，展示代码和权限
                              # 安装是 L3：在桌面上确认并输入 PIN，或 agentos approve … --pin-stdin
37 摄氏度是多少华氏度          # 新能力立即可用（需要 LLM 规划器）
看看插件
回滚 unit.c_to_f
```

插件在 bubblewrap 沙箱中运行（`apt install bubblewrap python3`），存放在状态目录的 `evolve/`。详见 [docs/self-evolution.md](docs/self-evolution.md)。

### 自我改进

```sh
agentos read improve.report '{"days":7}'   # 体检报告：无法处理的要求、反复失败的能力、失败原因……
agentos-taskd --replay                     # 回放最近 20 个任务，对比当时的结局；有退化时退出码为 1
agentos-taskd --replay --tasks task-3,task-7 --planner claude   # 用模型回放指定任务（消耗 token）
```

回放不执行任何真实操作：能力一律用当时记录的结果代替，记录里没有的调用不执行。默认用离线规则规划器，守护进程运行时也能跑。

设置 `AGENTOS_IMPROVE=1`（需要模型规划器，会消耗 token）后，任务服务在空闲时从失败的任务里总结经验、把反复出现的调用顺序写成技能，用回放比较有它和没有它的结局；没有任何退化、明显变好才采用，不需要批准，并显示在桌面“最近活动”和 `agentos activity` 里。之后任务成功率明显下降会自动撤回。说“你学到了什么”查看，“撤回 lesson-3”撤销；`AGENTOS_IMPROVE_AUTO=0` 只评测不采用，`AGENTOS_IMPROVE_TOKENS` 限制每轮的 token。插件和代码改动仍然要人批准。

状态目录默认是 `~/.local/state/agentos`（`--state-dir` 或 `AGENTOS_STATE_DIR` 可改），笔记保存在其中的 `notes.json`，重启后还在。审计日志默认写到状态目录里的 `audit.jsonl`，可用 `--audit <路径>` 或环境变量 `AGENTOS_TASK_AUDIT` 指定。每条记录都带上一条的 SHA-256（哈希链），`agentos-taskd --verify-audit` 可以检查中间有没有记录被改过、删过或插入过；想防止整段重写或截掉末尾，可以把它输出的“链头”另外记下来。

### 智能家居

设置 `HASS_URL` 和 `HASS_TOKEN`（Home Assistant 长期访问令牌）后，管家可以查看和控制家里的设备：开灯、调空调、拉窗帘属于 L1，运行脚本和场景属于 L2，开锁、撤防、开车库门属于 L3。详见 [docs/smart-home.md](docs/smart-home.md)。

### MCP 工具

在状态目录放一个 `mcp.json`（格式同 Claude Desktop 的 `mcpServers`），MCP server 的工具就会成为管家的能力。没有特别设置时，每次调用都要确认，结果也当作不可信。server 默认在 bubblewrap 沙箱里运行：只看得到系统目录、自己的私有主目录和你在 `sandbox` 里开放的路径，看不到你的主目录和 AgentOS 的状态目录；没有可用的沙箱时，只有写了 `"sandbox": false` 的 server 才会启动。

反过来，AgentOS 也可以作为 MCP server 给别的 Agent 用：`agentos caller add <id> --name … --allow …` 注册调用方，`agentos mcp --caller <id>` 在标准输入输出上提供服务。调用方只能用清单里的能力，只看得到自己的任务，有副作用的步骤要你批准。详见 [docs/mcp.md](docs/mcp.md)。

### 不可逆操作的 PIN

L3 操作（删除数据、安装插件等）没有设置 PIN 时一律拒绝。设置 PIN 后，这类步骤会等你批准，批准时必须输入 PIN；说话永远不能批准：

```bash
agentos-taskd --set-pin      # 输入两次 4–12 位数字
agentos-taskd --clear-pin    # 取消
```

装机镜像的设置助理里也有设置 PIN 这一步。PIN 以加盐迭代哈希存在状态目录的 `pin.json`（0600），连续输错 5 次锁定 5 分钟，每次核对都记入审计日志（不含 PIN 本身）。在终端里用 `agentos approve task-N 步骤 --confirmation 令牌 --pin-stdin` 批准。它能挡住提示注入、旁人和随手乱试，但挡不住已经能以桌面用户身份运行代码的人。

## 开发

```sh
cargo fmt --all
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo deny check     # 依赖漏洞（RustSec）、许可证、来源；cargo install --locked cargo-deny
node --test crates/web-shell/assets/*.test.mjs   # Web Shell 前端测试，不需要模型密钥
```

`cargo test --workspace` 里的插件沙箱测试需要 Linux 和 bubblewrap，原生桌面需要 WebKitGTK。在 macOS 上可以只跑 CI 在 macOS 上跑的这一组：

```sh
cargo test -p agentos-taskd -p agentos-web-shell -p agentos-cli -p agentos-ipc -p agentos-runtime -p agentos-audit -p agentos-planner -p agentos-core -p agentos-policy
```

提示注入评测的脚本化部分不需要模型密钥，`cargo run --release -p agentos-eval` 半分钟跑完；用真实模型要写明 `--planner claude|openai`，会消耗 token，见 [docs/injection-eval.md](docs/injection-eval.md#运行)。

CI 每次提交都会跑上面全部检查，其中这一组在 macOS 和 Rust 1.88 上各跑一遍。`cargo deny check` 另外每周一再跑一次（配置见 [deny.toml](deny.toml)），新披露的依赖漏洞会让 CI 变红。

### 介绍视频

[docs/media/agentos-intro.mp4](docs/media/agentos-intro.mp4) 由 [docs/media/intro-video/](docs/media/intro-video/) 里的源文件生成：`narration.json` 是旁白，`video.html` 是画面，`music.py` 是配乐。界面镜头是原生桌面（演示模式）的真实截图，五个主题、菜单和确认框都是这个页面自己画的；终端里的文字照抄 `agentos` 和 `install.sh` 的真实输出，评测的数字来自 `agentos-eval` 的脚本化运行。配乐由 `music.py` 用振荡器和固定种子的噪声合成，跟着时间轴在每个转场处起落，说话时自动压低，没有需要授权的音源。配音用微软 Edge 的神经网络语音 `zh-CN-XiaoxiaoNeural`（[edge-tts](https://github.com/rany2/edge-tts)，需要联网，旁白文字会发给微软的语音服务），不用 macOS 自带的 `say`，所以在任何系统上生成的声音都一样。功能有变化时改旁白和画面，然后重新生成（需要 Node 22+、Python 3、ffmpeg 和一个 Playwright 的 headless Chromium）：

```sh
cd docs/media/intro-video
npm install
python3 -m venv .venv && .venv/bin/pip install edge-tts numpy
node capture.mjs            # 截取原生桌面（演示模式）：五个主题、菜单、唤起框、确认框、设置助理
.venv/bin/python tts.py     # 合成配音，生成时间轴和字幕
.venv/bin/python music.py   # 按时间轴合成配乐
node render.mjs             # 逐帧渲染，混音，合成 mp4 和封面
```

中间产物在 `out/intro-video/`（不进仓库）。

GitHub 不会在 README 里播放仓库里的视频文件，所以 README 开头的播放器是上传到 GitHub 的附件。重新生成后，先压到 10 MB 以内（GitHub 附件的上限），拖进任意 issue 的评论框（不用提交），再把得到的 `https://github.com/user-attachments/assets/…` 链接换到 README 开头：

```sh
ffmpeg -i docs/media/agentos-intro.mp4 -vf scale=1280:-2 -c:v libx264 -preset slow -b:v 420k -pass 1 -an -f mp4 /dev/null
ffmpeg -i docs/media/agentos-intro.mp4 -vf scale=1280:-2 -c:v libx264 -preset slow -b:v 420k -pass 2 -pix_fmt yuv420p -c:a aac -b:a 80k -movflags +faststart out/intro-video/agentos-intro-upload.mp4
```

## 许可证

[Apache License 2.0](LICENSE)。除非另有声明，你有意提交给本项目的贡献也按这个许可证授权（见许可证第 5 条）。
