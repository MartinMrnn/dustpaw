#!/bin/bash
# Rebuilds Sources/Dustpaw/cat.html. Only needed after a change to cat.js or page.html, or to update the avatar engine.
# Usage: Avatar/build.sh <clone of github.com/DominikScholz/open-bot-avatar> [esbuild]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); repo=$(cd "$1" && pwd); esbuild=${2:-esbuild}
mkdir -p "$repo/dustpaw"; cp "$here/cat.js" "$repo/dustpaw/cat.js"
js=$("$esbuild" "$repo/dustpaw/cat.js" --bundle --minify --format=iife --target=safari17 --charset=utf8 \
  --alias:open-bot-avatar="$repo/packages/core/src/index.ts" \
  --alias:open-bot-avatar/dom="$repo/packages/core/src/dom/index.ts" \
  --alias:open-bot-avatar/materials/fluffy="$repo/packages/core/src/dom/materials/fluffy.ts")
{ cat "$here/page.html"
  echo "<!-- Avatar engine: Open Bot Avatar $(git -C "$repo" rev-parse --short HEAD), MIT license"; cat "$repo/LICENSE"; echo "-->"
  printf '<script>%s</script>\n' "${js//<\/script/<\\/script}"; } > "$here/../Sources/Dustpaw/cat.html"
wc -c "$here/../Sources/Dustpaw/cat.html"
