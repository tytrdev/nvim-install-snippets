#!/usr/bin/env bash
# Installs a Neovim release from GitHub into a versioned dir (reused when
# cached) and puts its bin/ on the PATH for later steps.
set -euo pipefail
version=$1
dest="${NIS_NVIM_ROOT:-$HOME/.local/share/nvim-install-snippets}/nvim-$version"
if [ ! -x "$dest/bin/nvim" ]; then
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) asset=nvim-linux-x86_64 ;;
    Linux-aarch64 | Linux-arm64) asset=nvim-linux-arm64 ;;
    Darwin-arm64) asset=nvim-macos-arm64 ;;
    Darwin-x86_64) asset=nvim-macos-x86_64 ;;
    *) echo "no Neovim release for $(uname -s) $(uname -m)" >&2; exit 1 ;;
  esac
  mkdir -p "$dest"
  curl -fsSL "https://github.com/neovim/neovim/releases/download/$version/$asset.tar.gz" |
    tar -xz -C "$dest" --strip-components=1
fi
"$dest/bin/nvim" --version | head -1
if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$dest/bin" >> "$GITHUB_PATH"
fi
