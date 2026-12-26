#!/bin/zsh
# Manual only. Neither chat launch nor the notification checker invokes this.
set -euo pipefail
cd "${0:A:h}"
if [[ "$#" != 1 || "$1" != --apply ]]; then
  echo "仅在用户明确要求更新且已退出 Studio 后，运行 /bin/zsh Update.command --apply。"
  exit 2
fi
[[ "$(git rev-parse --show-toplevel)" == "$PWD" ]] || { echo "请使用原安装仓库。"; exit 1; }
case "$(git remote get-url origin)" in
  https://github.com/Swagg1e/seikaku_ability_studio_release(.git|)|git@github.com:Swagg1e/seikaku_ability_studio_release(.git|)) ;;
  *) echo "来源与官方发布库不一致，未更新。"; exit 1 ;;
esac
[[ "$(git branch --show-current)" == main && -z "$(git status --porcelain --untracked-files=all)" ]] || {
  echo "需要在干净的 main 分支上更新。请先保留本地修改。"; exit 1
}
root="${SEIKAKU_HOME:-$HOME/Library/Application Support/Seikaku Studio Release}"
if /bin/ps -A -o comm= | /usr/bin/grep -Fx "$root/Seikaku Studio.app/Contents/MacOS/SeikakuStudio" >/dev/null; then
  echo "请完成练习，用 ⌘Q 退出 Studio 后再更新。"; exit 1
fi
cli="$(/usr/bin/python3 -IB -c 'import sys;sys.path.insert(0,"plugins/seikaku-studio/studio");import engine;print(engine.CLI or "")')"
[[ -x "$cli" ]] || { echo "找不到 Codex。"; exit 1; }
registered="$("$cli" plugin marketplace list | sed -n 's/^seikaku-local  *//p')"
[[ "$registered" == "$PWD" ]] || { echo "请在 Codex 原安装目录运行更新。"; exit 1; }
git fetch --no-tags origin refs/heads/main
git merge-base --is-ancestor HEAD FETCH_HEAD || { echo "本地存在额外提交，未覆盖。"; exit 1; }
git merge --ff-only FETCH_HEAD
exec /bin/zsh Install.command --no-launch
