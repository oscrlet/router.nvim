#!/usr/bin/env bash
# Drive a scripted nvim session through router.nvim for demo recording.
#
# Usage:
#   scripts/record_demo.sh                # plain run (for manual recording)
#   vhs scripts/demo.tape                 # if you wire up a vhs tape
#   asciinema rec demo.cast \
#     -c "scripts/record_demo.sh"         # asciinema → agg → docs/demo.gif
#
# The script is non-destructive: it spawns a fresh nvim with a private
# data dir under /tmp so it does not touch the user's plugin state.
#
# Requirements: nvim 0.10+, snacks.nvim and router.nvim on the runtimepath.
# By default it expects router.nvim sitting next to this script and
# snacks.nvim to be lazy-loaded under ~/.local/share/nvim/lazy/snacks.nvim.
# Override paths with ROUTER_PATH / SNACKS_PATH env vars if needed.

set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
ROUTER_PATH="${ROUTER_PATH:-$ROOT}"
SNACKS_PATH="${SNACKS_PATH:-$HOME/.local/share/nvim/lazy/snacks.nvim}"

if [[ ! -d "$SNACKS_PATH" ]]; then
  echo "snacks.nvim not found at $SNACKS_PATH" >&2
  echo "set SNACKS_PATH=/path/to/snacks.nvim and re-run." >&2
  exit 1
fi

TMPDATA="$(mktemp -d -t router-demo-XXXXXX)"
trap 'rm -rf "$TMPDATA"' EXIT

INIT="$TMPDATA/init.lua"
cat > "$INIT" <<EOF
vim.opt.runtimepath:prepend("$SNACKS_PATH")
vim.opt.runtimepath:prepend("$ROUTER_PATH")
vim.opt.termguicolors = true
vim.opt.laststatus = 0
vim.opt.cmdheight = 0

require("snacks").setup({ picker = { enabled = true } })
require("router").setup({ entry_command = "Router", entry_keymap = nil })
require("router.subtrees").register_all()

-- Optional theme adapter: only fires if base46 is on the rtp.
pcall(function() require("router.theme.base46").apply() end)

vim.schedule(function() vim.cmd("Router") end)
EOF

XDG_DATA_HOME="$TMPDATA/data" \
XDG_STATE_HOME="$TMPDATA/state" \
XDG_CACHE_HOME="$TMPDATA/cache" \
nvim --clean -u "$INIT" "$@"
