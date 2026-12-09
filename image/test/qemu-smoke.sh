#!/usr/bin/env bash
# End-to-end smoke test of an AgentOS image in QEMU (UEFI, Secure Boot on
# when the firmware supports it):
#
#   1. boot the image as if it were a USB stick, with a blank second disk
#      and a setting filled into agentos-config.txt on the stick's settings
#      partition, as a user would on another computer; the setting must be
#      taken and the boot self-check must pass, then the VM installs AgentOS onto the
#      blank disk unattended (fw_cfg hook in agentos-selfcheck) and powers off
#   2. boot from the installed disk alone; the self-check must pass again,
#      and a screenshot of the graphical session is saved
#
# In both boots the graphical desktop (sway + agentos-shell) and the desktop
# user's task service (agentos-taskd) it connects to must come up.
#
# Usage: image/test/qemu-smoke.sh out/agentos-debian-x86_64.img [workdir]
set -euo pipefail

IMAGE="${1:?usage: $0 IMAGE [WORKDIR]}"
WORK="${2:-$(dirname "$IMAGE")/smoke}"
TIMEOUT="${TIMEOUT:-1500}"   # seconds per boot; TCG without KVM is slow
SECURE_BOOT="${SECURE_BOOT:-1}"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }

rm -rf "$WORK"; mkdir -p "$WORK"
WORK="$(cd "$WORK" && pwd)"

fw_dir=/usr/share/OVMF
if [[ $SECURE_BOOT == 1 && -f $fw_dir/OVMF_CODE_4M.secboot.fd && -f $fw_dir/OVMF_VARS_4M.ms.fd ]]; then
  CODE=$fw_dir/OVMF_CODE_4M.secboot.fd VARS=$fw_dir/OVMF_VARS_4M.ms.fd
  MACHINE="q35,smm=on"
  SB_ARGS=(-global driver=cfi.pflash01,property=secure,value=on)
  log "固件：OVMF，安全启动开启（微软密钥）"
else
  CODE=$fw_dir/OVMF_CODE_4M.fd VARS=$fw_dir/OVMF_VARS_4M.fd
  MACHINE=q35 SB_ARGS=()
  log "固件：OVMF，安全启动关闭"
fi
[[ -f $CODE ]] || die "找不到 OVMF 固件（apt install ovmf）"
cp "$VARS" "$WORK/vars.fd"

if [[ -w /dev/kvm ]]; then ACCEL=(-accel kvm -cpu host); else ACCEL=(-accel tcg -cpu max); fi

# The "USB stick": a copy-on-write overlay that is larger than the image, so
# first-boot partition growing is exercised too.
qemu-img create -q -f qcow2 -F raw -b "$(realpath "$IMAGE")" "$WORK/usb.qcow2" 12G
qemu-img create -q -f qcow2 "$WORK/disk.qcow2" 16G

# A setting filled in "on another computer": the stick's settings partition
# (GPT basic data) gets an agentos-config.txt, written into the overlay so
# the image itself stays untouched.
read -r cfg_off cfg_len < <(sfdisk --json "$IMAGE" | python3 -c '
import json, sys
t = json.load(sys.stdin)["partitiontable"]
size = t.get("sectorsize", 512)
p = [p for p in t["partitions"] if p["type"].upper() == "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7"][0]
print(p["start"] * size, p["size"] * size)')
dd if="$IMAGE" of="$WORK/cfg.img" bs=1M skip=$((cfg_off / 1048576)) count=$((cfg_len / 1048576)) status=none
printf 'AGENTOS_MODEL=agentos-smoke\r\n' > "$WORK/agentos-config.txt"
MTOOLS_SKIP_CHECK=1 mcopy -o -i "$WORK/cfg.img" "$WORK/agentos-config.txt" ::agentos-config.txt
qemu-io -f qcow2 -c "write -s $WORK/cfg.img $cfg_off $cfg_len" "$WORK/usb.qcow2" >/dev/null

run_vm() { # name, extra qemu args...
  local name=$1; shift
  qemu-system-x86_64 -machine "$MACHINE" "${ACCEL[@]}" -smp 4 -m 3072 \
    "${SB_ARGS[@]}" \
    -drive if=pflash,format=raw,unit=0,readonly=on,file="$CODE" \
    -drive if=pflash,format=raw,unit=1,file="$WORK/vars.fd" \
    -device virtio-vga -display none \
    -serial file:"$WORK/serial-$name.log" \
    -monitor unix:"$WORK/monitor-$name.sock",server,nowait \
    -nic user,model=virtio-net-pci \
    "$@" &
  QEMU_PID=$!
}

wait_for() { # log, pattern, timeout
  local deadline=$((SECONDS + $3))
  while ((SECONDS < deadline)); do
    grep -aq "$2" "$1" 2>/dev/null && return 0
    kill -0 "$QEMU_PID" 2>/dev/null || { grep -aq "$2" "$1" 2>/dev/null; return; }
    sleep 5
  done
  return 1
}

monitor() { # name, command
  python3 - "$WORK/monitor-$1.sock" "$2" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1])
time.sleep(0.5); s.recv(65536)
s.sendall((sys.argv[2] + "\n").encode()); time.sleep(2); s.close()
PY
}

ppm_to_png() { # in, out
  python3 - "$1" "$2" <<'PY'
import struct, sys, zlib
data = open(sys.argv[1], "rb").read()
parts = data.split(maxsplit=4)
w, h = int(parts[1]), int(parts[2])
px = parts[4]
raw = b"".join(b"\0" + px[y*w*3:(y+1)*w*3] for y in range(h))
def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) \
    + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
open(sys.argv[2], "wb").write(png)
PY
}

fail() {
  kill "$QEMU_PID" 2>/dev/null || true
  echo "---- serial log ($1) ----"; tail -n 150 "$WORK/serial-$1.log" || true
  die "$2"
}

log "第 1 步：从「U 盘」启动，自检后自动安装到第二块盘"
run_vm usb \
  -drive if=virtio,format=qcow2,file="$WORK/usb.qcow2" \
  -drive if=virtio,format=qcow2,file="$WORK/disk.qcow2" \
  -fw_cfg name=opt/agentos/autoinstall,string=/dev/vdb
wait_for "$WORK/serial-usb.log" 'AGENTOS-SELFCHECK: OK' "$TIMEOUT" || fail usb "U 盘启动自检失败"
log "U 盘启动自检通过：$(grep -ao 'AGENTOS-SELFCHECK: [^)]*)' "$WORK/serial-usb.log" | tail -1)"
wait_for "$WORK/serial-usb.log" 'AGENTOS-TASKD: OK' 120 || fail usb "任务服务、agentos 命令或 MCP server 自检失败"
log "任务服务：$(grep -ao 'AGENTOS-TASKD: OK[^\r]*' "$WORK/serial-usb.log" | tail -1)"
wait_for "$WORK/serial-usb.log" 'AGENTOS-SANDBOX: OK' 120 || fail usb "bubblewrap 沙箱里跑不起 Python"
log "插件沙箱（bubblewrap + Python）可用"
wait_for "$WORK/serial-usb.log" 'AGENTOS-SUDO: OK' 60 || fail usb "agent 不能免密 sudo（检查 /etc/sudoers.d 属主）"
wait_for "$WORK/serial-usb.log" 'AGENTOS-USBCONFIG: OK (imported AGENTOS_MODEL)' 60 \
  || fail usb "没有从 U 盘的 agentos-config.txt 导入设置"
log "U 盘设置文件已导入"
wait_for "$WORK/serial-usb.log" 'AGENTOS-MICLED: OK' 60 || fail usb "桌面用户不能控制 Caps Lock 指示灯（udev 规则）"
wait_for "$WORK/serial-usb.log" 'AGENTOS-CJK: OK' 60 || fail usb "没有中文字体"
log "中文：$(grep -ao 'AGENTOS-CJK: OK[^\r]*' "$WORK/serial-usb.log" | tail -1)"
wait_for "$WORK/serial-usb.log" 'AGENTOS-IME: OK' 60 || fail usb "fcitx5 的 GTK 输入法模块没装（候选框不显示）"
wait_for "$WORK/serial-usb.log" 'AGENTOS-NETWORK: OK' 120 || fail usb "网络没有自动连上（NetworkManager + DNS）"
log "有线网络自动连接、DNS 正常"
wait_for "$WORK/serial-usb.log" 'AGENTOS-DESKTOP: OK' 240 || fail usb "图形桌面（agentos-shell）没有就绪"
log "图形桌面就绪：$(grep -ao 'AGENTOS-DESKTOP: OK[^\r]*' "$WORK/serial-usb.log" | tail -1)"
wait_for "$WORK/serial-usb.log" 'AGENTOS-TASKD-SESSION: OK' 180 || fail usb "登录后没有启动桌面用户的任务服务（agentos-taskd.service）"
log "桌面用户的任务服务：$(grep -ao 'AGENTOS-TASKD-SESSION: OK[^\r]*' "$WORK/serial-usb.log" | tail -1)"
wait_for "$WORK/serial-usb.log" 'AGENTOS-JOURNAL: OK' 60 || fail usb "agentos-taskd 的输出没有进 journal（用户单元 agentos-taskd.service）"
wait_for "$WORK/serial-usb.log" 'AGENTOS-AUTOINSTALL: OK' "$TIMEOUT" || fail usb "自动安装失败"
log "安装完成，等待关机"
for _ in $(seq 120); do kill -0 "$QEMU_PID" 2>/dev/null || break; sleep 1; done
kill "$QEMU_PID" 2>/dev/null || true; wait "$QEMU_PID" 2>/dev/null || true

log "第 2 步：只从安装好的硬盘启动"
run_vm disk -drive if=virtio,format=qcow2,file="$WORK/disk.qcow2"
wait_for "$WORK/serial-disk.log" 'AGENTOS-SELFCHECK: OK' "$TIMEOUT" || fail disk "硬盘启动自检失败"
log "硬盘启动自检通过"
wait_for "$WORK/serial-disk.log" 'AGENTOS-DESKTOP: OK' 240 || fail disk "硬盘启动后图形桌面没有就绪"
log "硬盘启动后图形桌面就绪"
wait_for "$WORK/serial-disk.log" 'AGENTOS-TASKD-SESSION: OK' 180 || fail disk "硬盘启动后任务服务没有启动"
sleep "${SCREENSHOT_DELAY:-20}"   # let the setup assistant settle over the desktop
# Wiggle the pointer so the compositor repaints the whole output first.
for xy in "40 40" "-40 -40" "40 40"; do monitor disk "mouse_move $xy"; done
sleep 5
monitor disk "screendump $WORK/screen.ppm"
[[ -s $WORK/screen.ppm ]] && ppm_to_png "$WORK/screen.ppm" "$WORK/screen.png" && rm -f "$WORK/screen.ppm" \
  && log "截图：$WORK/screen.png"
monitor disk quit || true
wait "$QEMU_PID" 2>/dev/null || true

log "冒烟测试通过"
