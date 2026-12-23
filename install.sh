#!/bin/bash
# Link rextras into place and load it from Rex's config. Safe to run again.
#   ./install.sh            install
#   ./install.sh --remove   undo it (your worktrees and artifacts stay)
set -eu
repo="$(cd "$(dirname "$0")" && pwd -P)"
config="${REX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua}"
line="dofile(\"$repo/lua/rextras.lua\")"
links=(
  "$repo/bin/rex-preview|$HOME/.local/bin/rex-preview"
  "$repo/bin/rex-wt|$HOME/.local/bin/rex-wt"
  "$repo/skills/rex-artifacts|$HOME/.claude/skills/rex-artifacts"
  "$repo/skills/rex-artifacts|$HOME/.agents/skills/rex-artifacts"
)
reload() { ! command -v rex >/dev/null || rex config reload >/dev/null || echo "Could not reload Rex. Run: rex config reload" >&2; }

if [ "${1:-}" = --remove ]; then
  "$repo/bin/rex-wt" schedule off
  for l in "${links[@]}"; do
    [ "$(readlink "${l#*|}" 2>/dev/null)" != "${l%%|*}" ] || rm "${l#*|}"
  done
  if [ -f "$config" ]; then
    grep -vxF -- "$line" "$config" > "$config.tmp" || true
    cat "$config.tmp" > "$config"; rm "$config.tmp"
  fi
  reload; echo "Removed."; exit
fi

for tool in node git; do command -v "$tool" >/dev/null || { echo "rextras needs $tool." >&2; exit 1; }; done
for l in "${links[@]}"; do   # check everything before changing anything
  to="${l#*|}"
  if [ -e "$to" ] && [ ! -L "$to" ]; then echo "$to already exists and is not a link. Move it, then try again." >&2; exit 1; fi
done
for l in "${links[@]}"; do mkdir -p "$(dirname "${l#*|}")"; ln -sfn "${l%%|*}" "${l#*|}"; done
mkdir -p "$(dirname "$config")"
if ! grep -qsF 'lua/rextras.lua' "$config"; then
  # Start on a new line even if the file does not end with one.
  [ ! -s "$config" ] || [ -z "$(tail -c1 "$config")" ] || echo >> "$config"
  echo "$line" >> "$config"
elif ! grep -qxF -- "$line" "$config"; then
  echo "Note: $config already loads rextras from another path. Update it by hand if it is wrong." >&2
fi
reload
echo "Installed. Press Ctrl+Cmd+N in Rex for a new worktree, or Ctrl+Cmd+P to open an artifact."
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo "Add ~/.local/bin to your PATH, so that agents can find the commands." >&2;; esac
[ -d "/Applications/Google Chrome.app" ] || echo "Previews need Google Chrome, or REX_PREVIEW_CHROME set to another Chromium browser." >&2
