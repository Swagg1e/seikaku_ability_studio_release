#!/bin/zsh
set -eu
cd "${0:A:h}"
case "${1:-}" in
 ""|--no-launch) ;;
 *) echo "用法：/bin/zsh Install.command [--no-launch]" >&2; exit 2;;
esac
if [[ "$(uname -s)" != Darwin || "$(sw_vers -productVersion | cut -d. -f1)" -lt 15 ]];then
 echo "需要 macOS 15 或更高版本。" >&2;exit 1
fi
if ! xcrun --find swiftc >/dev/null 2>&1 || [[ ! -x /usr/bin/python3 ]];then
 echo "请先安装 Xcode 命令行工具，再重新运行安装脚本。" >&2;exit 1
fi
cli="$(/usr/bin/python3 -IB -c 'import sys;sys.path.insert(0,"plugins/seikaku-studio/studio");import engine;print(engine.CLI or "")')"
if [[ ! -x "$cli" ]]; then
 echo "找不到 Codex。请先安装并登录 ChatGPT 桌面版或 Codex CLI。" >&2;exit 1
fi
entry="$("$cli" plugin marketplace list | sed -n 's/^seikaku-local  *//p')"
if [[ -n "$entry" && "$entry" != "$PWD" ]]; then
 echo "seikaku-local 已指向其他路径，请检查后再安装。"; exit 1
fi
app="$(/bin/zsh plugins/seikaku-studio/studio/start.command --path)"
codesign --verify --strict "$app"
if [[ -z "$entry" ]]; then "$cli" plugin marketplace add "$PWD"; fi
"$cli" plugin add seikaku-studio@seikaku-local
"$cli" plugin list --marketplace seikaku-local
/usr/bin/python3 -IB plugins/seikaku-studio/studio/installed.py "$cli" "$app"
if [[ "${1:-}" != --no-launch ]]; then
 /usr/bin/open "$app"
 echo "已打开 Seikaku Studio。"
fi
echo "建议新建对话加载最新插件说明。能力练习用「启动 Ability Studio」，性格练习用「启动 Seikaku Studio，先确认画像」。"
