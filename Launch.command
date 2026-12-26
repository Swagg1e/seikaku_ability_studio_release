#!/bin/zsh
set -eu
cd "${0:A:h}"
case "${1:-}" in
 --lookup|--test) exec /bin/zsh plugins/seikaku-studio/start.command "$@";;
 *) exec /bin/zsh plugins/seikaku-studio/studio/start.command "$@";;
esac
