#!/usr/bin/env bash
# Tests for agentos-usb-config: settings written into agentos-config.txt on
# another computer reach /etc/agentos/agentos.env (here: a temporary file) and
# leave the stick. Needs no root and no disk; runs the script on a file.
#
# Usage: image/test/usb-config-test.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../rootfs/usr/local/bin/agentos-usb-config"
TEMPLATE="$HERE/../rootfs/usr/share/agentos/agentos-config.txt"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

export AGENTOS_ENV_FILE="$WORK/etc/agentos.env"
export AGENTOS_ENV_GROUP="$(id -gn)"
export AGENTOS_NM_DIR="$WORK/nm"
export AGENTOS_USB_CONFIG_STATUS="$WORK/status"
export AGENTOS_USB_CONFIG_SEEN="$WORK/seen"

fails=0
check() { # check DESCRIPTION COMMAND...
  local what=$1; shift
  if "$@"; then
    printf 'ok   %s\n' "$what"
  else
    printf 'FAIL %s\n' "$what"
    fails=$((fails + 1))
  fi
}
value() { ( set +u; . "$AGENTOS_ENV_FILE"; printf '%s' "${!1:-}" ); }
reset() { rm -rf "$WORK/etc" "$WORK/nm" "$WORK/status" "$WORK/seen"; }
run() { bash "$SCRIPT" "$1" 2>"$WORK/stderr"; }
crlf() { awk '{ printf "%s\r\n", $0 }'; }
# fill NAME VALUE: set NAME's line of a CRLF file on stdin, value verbatim.
fill() {
  NAME=$1 VALUE=$2 awk '$0 ~ "^" ENVIRON["NAME"] "=" { print ENVIRON["NAME"] "=" ENVIRON["VALUE"] "\r"; next } { print }'
}

# 1. The template as the image ships it (CRLF, see build.sh) imports nothing.
crlf < "$TEMPLATE" > "$WORK/template.txt"
cp "$WORK/template.txt" "$WORK/stick.txt"
run "$WORK/stick.txt"
check "the shipped template is empty" grep -qx empty "$WORK/status"
check "an empty template writes no settings" test ! -e "$AGENTOS_ENV_FILE"
check "every setting it may take is in the template" bash -c '
  for k in ANTHROPIC_API_KEY AGENTOS_MODEL OPENAI_BASE_URL OPENAI_API_KEY OPENAI_MODEL AGENTOS_PLANNER \
           WIFI_SSID WIFI_PASSWORD AGENTOS_STT AGENTOS_TTS AGENTOS_SPEAK AGENTOS_VOICE_BASE_URL \
           AGENTOS_VOICE_API_KEY HASS_URL HASS_TOKEN; do
    grep -q "^$k=" "$1" || exit 1
  done' _ "$TEMPLATE"

# 2. A key pasted in Notepad: CRLF, a byte order mark, quotes, characters the
#    shell would otherwise read.
reset
key='sk-ant-api03-AbC$x`y"z'"'"'w\1_-'
fill ANTHROPIC_API_KEY "\"$key\"" < "$WORK/template.txt" |
  fill WIFI_SSID "Home Net" |
  fill WIFI_PASSWORD 'pa\ss word' > "$WORK/body"
printf '\xef\xbb\xbf' | cat - "$WORK/body" > "$WORK/stick.txt"
mkdir -p "$WORK/etc"
printf '%s\n' "# 由 agentos-setup 生成；可以手动编辑。" "AGENTOS_PLANNER=rule" "HASS_URL=http://ha.local:8123" "MY_OWN=1" > "$AGENTOS_ENV_FILE"
run "$WORK/stick.txt"
check "the key arrives exactly" test "$(value ANTHROPIC_API_KEY)" = "$key"
check "a Claude key chooses the Claude planner" test "$(value AGENTOS_PLANNER)" = claude
check "settings already there are kept" test "$(value HASS_URL)" = http://ha.local:8123
check "lines it does not manage are kept" grep -qx MY_OWN=1 "$AGENTOS_ENV_FILE"
check "a replaced setting appears once" test "$(grep -c '^AGENTOS_PLANNER=' "$AGENTOS_ENV_FILE")" = 1
check "the env file is private" test "$(stat -c %a "$AGENTOS_ENV_FILE" 2>/dev/null || stat -f %Lp "$AGENTOS_ENV_FILE")" = 640
check "the key is gone from the stick" bash -c '! grep -qF "api03" "$1"' _ "$WORK/stick.txt"
check "the Wi-Fi password is gone from the stick" bash -c '! grep -q "WIFI_PASSWORD=pa" "$1"' _ "$WORK/stick.txt"
check "the stick says what was imported" grep -q '已导入到系统：AGENTOS_PLANNER ANTHROPIC_API_KEY WIFI_SSID WIFI_PASSWORD' "$WORK/stick.txt"
check "the stick keeps its CRLF line ends" test "$(grep -c $'\r$' "$WORK/stick.txt")" = "$(wc -l < "$WORK/stick.txt" | tr -d ' ')"
check "the status names what was imported" grep -q '^imported AGENTOS_PLANNER ANTHROPIC_API_KEY WIFI_SSID WIFI_PASSWORD$' "$WORK/status"
wifi="$AGENTOS_NM_DIR/agentos-wifi.nmconnection"
check "Wi-Fi becomes a saved connection" grep -qx 'ssid=Home Net' "$wifi"
check "the Wi-Fi password is escaped for NetworkManager" grep -qxF 'psk=pa\\ss word' "$wifi"
check "the Wi-Fi connection is private" test "$(stat -c %a "$wifi" 2>/dev/null || stat -f %Lp "$wifi")" = 600

# 3. The next boot finds nothing to take and changes nothing.
before=$(cat "$AGENTOS_ENV_FILE")
run "$WORK/stick.txt"
check "a cleared file is not imported again" grep -qxE 'empty|unchanged' "$WORK/status"
check "the settings stay as they are" test "$(cat "$AGENTOS_ENV_FILE")" = "$before"

# 4. A stick that could not be written is not imported again either.
reset
printf 'AGENTOS_MODEL=claude-test\n' > "$WORK/stick.txt"
run "$WORK/stick.txt"
printf 'AGENTOS_MODEL=claude-test\n' > "$WORK/stick.txt"
sha256sum "$WORK/stick.txt" | cut -d' ' -f1 > "$AGENTOS_USB_CONFIG_SEEN"
run "$WORK/stick.txt"
check "the same file is taken only once" grep -qx unchanged "$WORK/status"

# 5. Notepad's "Unicode" (UTF-16) and unknown or commented lines.
reset
printf '# ANTHROPIC_API_KEY=not-this\r\nOPENAI_API_KEY=sk-1\r\nOPENAI_MODEL=deepseek-chat\r\nOPENAI_BASE_URL=https://api.deepseek.com/v1\r\nSOMETHING=else\r\n' |
  iconv -f UTF-8 -t UTF-16 > "$WORK/stick.txt"
run "$WORK/stick.txt"
check "UTF-16 is read" test "$(value OPENAI_MODEL)" = deepseek-chat
check "an OpenAI-style key chooses that planner" test "$(value AGENTOS_PLANNER)" = openai
check "a commented line is not a setting" test -z "$(value ANTHROPIC_API_KEY)"
check "an unknown setting is not written" bash -c '! grep -q SOMETHING "$1"' _ "$AGENTOS_ENV_FILE"
check "an unknown setting is mentioned" grep -q SOMETHING "$WORK/stderr"

# 6. An OpenAI-style service without a model must not keep the task service
#    from starting: the planner is left for the setup assistant.
reset
printf 'OPENAI_API_KEY=sk-2\n' > "$WORK/stick.txt"
run "$WORK/stick.txt"
check "the key is still taken" test "$(value OPENAI_API_KEY)" = sk-2
check "no planner that cannot start" test -z "$(value AGENTOS_PLANNER)"

# 7. A Wi-Fi name NetworkManager would misread is left to the assistant,
#    and stays on the stick so the user sees it was not taken.
reset
printf 'WIFI_SSID=a;b\nWIFI_PASSWORD=12345678\nAGENTOS_MODEL=m\n' > "$WORK/stick.txt"
run "$WORK/stick.txt"
check "no connection for that name" test ! -e "$AGENTOS_NM_DIR/agentos-wifi.nmconnection"
check "the rest is still imported" test "$(value AGENTOS_MODEL)" = m
check "the untaken Wi-Fi stays on the stick" grep -qx 'WIFI_SSID=a;b' "$WORK/stick.txt"

if [ "$fails" -gt 0 ]; then
  echo "$fails 项失败"
  exit 1
fi
echo "全部通过"
