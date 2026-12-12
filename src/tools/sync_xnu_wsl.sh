#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT="$REPO_ROOT"
WIN_XNU="$ROOT/src/xnu-4570.71.2"
WSL_ROOT="${XNU_WSL_ROOT:-$HOME/xnu-build}"
WSL_SRC="$WSL_ROOT/src"

echo "=== Syncing xnu-4570.71.2 working tree (LF) to $WSL_SRC ==="
T0=$(date +%s)
rm -rf "$WSL_SRC"
mkdir -p "$WSL_SRC"

# Copy repository xnu-4570.71.2 tree cleanly into WSL ext4 filesystem
tar --exclude=.git -C "$WIN_XNU" -cf - . | tar -x -C "$WSL_SRC"

# Ensure executable permissions and LF line endings on build scripts
find "$WSL_SRC" -maxdepth 4 -type f \( -name '*.sh' -o -name '*.awk' -o -name '*.pl' -o -name '*.py' \) -exec chmod +x {} + -exec sed -i 's/\r$//' {} +
chmod +x "$WSL_SRC/SETUP/config/doconf" 2>/dev/null || true

T1=$(date +%s)
echo "=== Sync finished in $((T1 - T0))s at $WSL_SRC ==="
