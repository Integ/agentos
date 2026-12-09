# 把 AgentOS 安装到一台新 PC

AgentOS 以一个**可启动的磁盘镜像**发布：写进 U 盘，从 U 盘启动就能直接用；想长期使用时，一条命令（或首次设置里点一下）就能装到电脑的内置硬盘上。

已经有一台在用的 Linux，只想要任务内核（后台任务服务和 `agentos` 命令）？不用写镜像，见 [install-standalone.md](install-standalone.md)。

## 你需要

- 一台 x86-64 PC，UEFI 启动（2012 年以后的电脑基本都是）。**安全启动（Secure Boot）可以保持开启。**
- 一个 8GB 以上的 U 盘（内容会被清空）。
- 安装到硬盘时：一块至少 8GB、可以被整盘清空的硬盘。
- 网络（有线或 Wi-Fi）和一个模型 API key（Claude 或任意 OpenAI 兼容接口）；不联网也能用离线规则规划器试用。

## 三步安装

### 1. 下载镜像并写入 U 盘

从 GitHub Releases 下载：每次发布 release 时，CI 会构建两种镜像并附加到这个 release 上。也可以在 Actions → **Image** → Run workflow 里手动构建，再从这次运行的产物里下载。

| 文件 | 说明 |
| --- | --- |
| `agentos-debian-x86_64.img.xz` | 默认，基于 Debian 13 |
| `agentos-ubuntu-x86_64.img.xz` | 基于 Ubuntu 24.04，内核对很新的硬件支持更好 |

用 [balenaEtcher](https://etcher.balena.io/) 直接选 `.img.xz` 写入 U 盘即可（它能直接读 xz 压缩的镜像，Windows 上也可以用 Rufus）。命令行方式：

```sh
# Linux（把 /dev/sdX 换成你的 U 盘，务必确认！）
xz -dc agentos-debian-x86_64.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress

# macOS（diskutil list 找到 U 盘，例如 /dev/disk4）
diskutil unmountDisk /dev/disk4
xz -dc agentos-debian-x86_64.img.xz | sudo dd of=/dev/rdisk4 bs=4m
```

### 填好 API key（可选，推荐）

API key 很长，在新电脑上一个字一个字地敲很麻烦。写好 U 盘后，可以先在现在这台电脑上把它填进 U 盘里的设置文件：

1. 写完镜像后重新插一下 U 盘。Windows 和 macOS 会显示一个名为 **AGENTOS** 的小盘（只有 32MB；另一个 EFI 分区会被系统隐藏，不用管）。如果 Windows 提示某个盘“需要格式化”，点取消，**不要格式化**。
2. 用记事本（macOS 上用“文本编辑”）打开里面的 `agentos-config.txt`。
3. 在等号后面填上值，例如 Claude：

   ```
   ANTHROPIC_API_KEY=sk-ant-api03-……
   ```

   用 DeepSeek 等 OpenAI 兼容接口就填 `OPENAI_BASE_URL`、`OPENAI_API_KEY`、`OPENAI_MODEL` 三项。也可以顺便填 Wi-Fi（`WIFI_SSID`、`WIFI_PASSWORD`）、语音和 Home Assistant。文件里有每一项的说明。
4. 保存，安全弹出 U 盘。

从 U 盘启动时，系统在进入桌面之前读取这些设置，然后把值从 U 盘上的文件里清除，密钥不会一直留在 U 盘上（文件开头会写明导入了哪些）。设置窗口照常出现，填过的项显示“已保存”，直接下一步即可。不认识的项会被忽略；OpenAI 兼容接口缺了模型名时，规划器先用离线规则规划器，等你在设置窗口里补上。导入的情况记在日志里：`journalctl -t agentos-usb-config`。

想改设置时，以后都在桌面的设置窗口里改；在 U 盘的文件里重新填写，下次从 U 盘启动时也会再导入一次。装到硬盘之后不再读 U 盘上的这个文件。

### 2. 从 U 盘启动

插上 U 盘开机，按启动菜单键（常见的是 F12、F11、F8 或 Esc），选择 U 盘。几秒后会自动登录并进入 AgentOS 桌面，桌面上会弹出设置窗口：

1. **欢迎页**
2. **网络**：插网线会自动连接；要连 Wi-Fi 就选「连接 Wi-Fi」
3. **AI 规划器**：选 Claude / OpenAI 兼容接口 / 离线规则规划器，再填 API key 和模型

设置完关掉窗口，就可以在桌面中间的意图栏直接输入意图（拼音输入法用 **Ctrl+空格** 切换）。第一次从 U 盘启动时，系统会自动把分区扩展到占满整个 U 盘。

### 3. 安装到硬盘

首次设置最后会问「要把它安装到这台电脑的硬盘上吗？」，选「安装到硬盘」，再选一块硬盘、输入 `yes` 确认。以后也可以点左上角的 AgentOS 图标，选「安装到这台电脑的硬盘」，或者在终端里运行：

```sh
sudo agentos-install                 # 交互式选择硬盘
sudo agentos-install /dev/nvme0n1    # 直接指定
```

安装器会：清空目标硬盘并分区（512MB EFI 分区 + ext4 根分区）→ 把当前系统复制过去（包括刚才填好的设置、API key 和 Wi-Fi）→ 写入带签名的 shim + grub 引导 → 在 UEFI 里添加「AgentOS」启动项。完成后拔掉 U 盘重启即可。

## 使用小贴士

- 左上角的 AgentOS 图标是系统菜单：打开终端、网络和 AI 设置、安装到硬盘、重启、关机。
- **Win+回车** 打开终端。终端是一个普通窗口：拖标题栏移动、拖边缘改大小，F11 全屏，Win+H 最小化（再按 Win+回车找回），右键菜单里有复制、粘贴，快捷键是 Ctrl+Shift+C / Ctrl+Shift+V。见 [shell.md](shell.md#终端窗口)。
- 高风险操作（比如清空笔记、安装插件）会弹出确认窗口，默认焦点在「拒绝这一步」，Esc 也是：这一步不执行，任务换别的办法继续；要整个停下，点「停止任务」。
- 设置保存在 `/etc/agentos/agentos.env`（可以手动编辑），任务、笔记、PIN 和审计日志在 agent 用户的 `~/.local/state/agentos`。
- 出了问题先在终端运行 `agentos doctor`：它列出任务服务哪里不对、每件事怎么办，见 [troubleshooting.md](troubleshooting.md)。
- 日志都在 journal 里，重启后也保留：`journalctl -t agentos-taskd`（任务服务，包括崩溃报告和调用栈）、`journalctl -t agentos-shell`（图形界面）、`journalctl -b -1`（上一次开机）。任务服务崩溃后由它的用户单元自动重启（连续崩溃时间隔逐渐拉长到 30 秒），重启后在审计日志和桌面的「最近活动」里记一条，完整报告另存为状态目录下的 `crash.prev.txt`。
- 图形桌面起不来时会自动退回文本菜单（`agentos-console`）；也可以在开机菜单选「排障模式」，直接在文本控制台打开管家工作台。
- 更新：系统菜单里的「检查更新…」，或在终端运行 `sudo agentos-update`（AgentOS 本身）/ `sudo agentos-update --system`（再加上基础系统的 apt 升级）。详见 [update.md](update.md)。

## 自己构建镜像

在 Linux x86-64 上只需要 Docker：

```sh
image/build-in-docker.sh                   # Debian 13，输出 out/agentos-debian-x86_64.img
DISTRO=ubuntu image/build-in-docker.sh     # Ubuntu 24.04
COMPRESS=1 image/build-in-docker.sh        # 同时生成 .img.xz
```

或者在 Debian/Ubuntu 主机上直接运行（需要 root、debootstrap、fdisk、dosfstools、mtools、e2fsprogs）：

```sh
sudo image/build.sh
```

在 QEMU 里做完整冒烟测试（安全启动开启 → U 盘自检 → 自动装到第二块盘 → 从硬盘启动再自检 + 截图）：

```sh
sudo apt install qemu-system-x86 qemu-utils ovmf
sudo image/test/qemu-smoke.sh out/agentos-debian-x86_64.img
```

## 镜像里有什么

| 部分 | 内容 |
| --- | --- |
| 底层 | Debian 13 或 Ubuntu 24.04 最小系统，发行版内核和固件，NetworkManager |
| 引导 | 发行版签名的 shim + grub（支持安全启动），根分区按 UUID 挂载 |
| 会话 | tty1 自动登录用户 `agent` → sway → `agentos-desktop`：登录时启动任务服务 `agentos-taskd`（用户单元），前台全屏图形桌面 `agentos-shell` 连接它（见 [shell.md](shell.md)）；首次启动时桌面上会打开图形设置助理（文本模式下是 `agentos-setup` 向导）；图形界面起不来时退回文本菜单 `agentos-console` |
| 中文 | Noto CJK 字体，fcitx5 拼音输入法，`zh_CN.UTF-8`，时区 Asia/Shanghai |
| 插件运行时 | bubblewrap 沙箱，Python 3 |
| AgentOS | `/usr/local/bin/agentos-taskd`、`agentos`、`agentos-shell`、`agentos-web-shell`，以及 `agentos-session`、`agentos-desktop`、`agentos-system`、`agentos-setup`、`agentos-install`、`agentos-update`、`agentos-console`；`agentosd` 只是给旧版更新程序用的垫片 |
| 开机服务 | `agentos-growroot`（首次启动扩展分区）、`agentos-selfcheck`（用离线规划器跑一遍任务服务和 MCP，检查插件沙箱、网络、桌面和日志） |
| 日志 | journald 持久保存（上限 200MB），agentos-taskd 和 agentos-shell 的输出都进 journal |

## 目前的限制

- 只支持 UEFI，不支持老式 BIOS/CSM 启动。
- 整盘安装，暂不支持和 Windows 双系统共存。
- P0 阶段 `agent` 用户无需密码即可 `sudo`，开机自动登录；Agent 能做什么由 AgentOS 策略引擎把关，但这台机器本身没有登录保护。
- 拼音输入法依赖 sway 的输入法协议，需要在真机上进一步验证。
