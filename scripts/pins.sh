#!/usr/bin/env bash
# Writes the pinned Neovim version and a cache key for the git mirrors to
# $GITHUB_OUTPUT. The key changes when the lock or the spec changes.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
spec=${1:-install.spec.lua}
lock="$root/managers.lock"
nvim=$(sed -n 's/.*"neovim": *{ *"version": *"\([^"]*\)".*/\1/p' "$lock")
[ -n "$nvim" ] || { echo "could not read the Neovim version from $lock" >&2; exit 1; }
key=$(cat "$lock" "$spec" | { sha256sum 2>/dev/null || shasum -a 256; } | cut -c1-16)
out=${GITHUB_OUTPUT:-/dev/stdout}
{ echo "nvim=$nvim"; echo "key=$key"; } >> "$out"
