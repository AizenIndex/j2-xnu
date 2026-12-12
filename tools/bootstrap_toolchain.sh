#!/usr/bin/env bash
set -euo pipefail

# Bootstrap host cross-toolchain and XNU build dependencies at pinned commits
# into $J2_TOOLS (default $HOME/j2-xnu-tools) and $J2_SRC_DEPS (default $HOME/j2-xnu-src).

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOLS="${J2_TOOLS:-$HOME/j2-xnu-tools}"
SRC_DEPS="${J2_SRC_DEPS:-$HOME/j2-xnu-src}"
JOBS="$(nproc 2>/dev/null || echo 4)"
TMP_BLD="/tmp/j2_bootstrap_$$"

# Pinned upstream commits
PIN_TPOECH_DISPATCH_URL="https://github.com/tpoechtrager/apple-libdispatch.git"
PIN_TPOECH_DISPATCH_REV="75d416fbffb9ef05e94559d193917ffb007c6f0d"

PIN_CCTOOLS_PORT_URL="https://github.com/tpoechtrager/cctools-port.git"
PIN_CCTOOLS_PORT_REV="ef969083aecf77dee1814d6961a06b88af23edef"

PIN_BOOTSTRAP_CMDS_URL="https://github.com/apple-oss-distributions/bootstrap_cmds.git"
PIN_BOOTSTRAP_CMDS_REV="c71d2d72f48995baaea76148f61002e5299841de"

PIN_APPLE_LIBDISPATCH_URL="https://github.com/apple-oss-distributions/libdispatch.git"
PIN_APPLE_LIBDISPATCH_REV="a2b7cb29e20128002bc5478ea0bf715357409e14"

for cmd in git curl cmake make clang clang++ bison flex m4 python3 perl arm-none-eabi-gcc llvm-ar llvm-objdump qemu-system-arm; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: Missing required host tool: $cmd" >&2
    exit 1
  fi
done

fetch_pinned() {
  local dir="$1" url="$2" rev="$3"
  if [ -d "$dir/.git" ] && [ "$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)" = "$rev" ]; then
    echo "Already at pinned commit $rev: $dir"
    return 0
  fi
  rm -rf "$dir"
  mkdir -p "$(dirname "$dir")"
  echo "Fetching $url @ $rev -> $dir"
  git init -q "$dir"
  git -C "$dir" remote add origin "$url"
  git -C "$dir" fetch --depth 1 origin "$rev"
  git -C "$dir" checkout -q FETCH_HEAD
  local got
  got="$(git -C "$dir" rev-parse HEAD)"
  if [ "$got" != "$rev" ]; then
    echo "ERROR: Expected $rev in $dir, got $got" >&2
    exit 1
  fi
}

mkdir -p "$TOOLS/bin" "$TOOLS/lib" "$TOOLS/libexec" "$TOOLS/fake-sdk/usr/local/libexec" "$SRC_DEPS" "$TMP_BLD"
trap 'rm -rf "$TMP_BLD"' EXIT

echo "=== 1. FETCH PINNED SOURCE DEPENDENCIES ==="
fetch_pinned "$SRC_DEPS/tpoechtrager-apple-libdispatch" "$PIN_TPOECH_DISPATCH_URL" "$PIN_TPOECH_DISPATCH_REV"
fetch_pinned "$SRC_DEPS/cctools-port"                  "$PIN_CCTOOLS_PORT_URL"  "$PIN_CCTOOLS_PORT_REV"
fetch_pinned "$SRC_DEPS/bootstrap_cmds"                "$PIN_BOOTSTRAP_CMDS_URL" "$PIN_BOOTSTRAP_CMDS_REV"
fetch_pinned "$SRC_DEPS/libdispatch-913.60.2"          "$PIN_APPLE_LIBDISPATCH_URL" "$PIN_APPLE_LIBDISPATCH_REV"

echo "=== 2. BUILD apple-libdispatch + cctools-port (ld64) INTO $TOOLS ==="
if [ ! -x "$TOOLS/bin/arm-apple-darwin11-ld" ]; then
  mkdir -p "$TMP_BLD/dispatch" "$TMP_BLD/cctools"
  cmake -S "$SRC_DEPS/tpoechtrager-apple-libdispatch" -B "$TMP_BLD/dispatch" \
    -DCMAKE_C_COMPILER=clang \
    -DCMAKE_CXX_COMPILER=clang++ \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$TOOLS" \
    -DENABLE_DTRACE=OFF
  make -C "$TMP_BLD/dispatch" -j"$JOBS" install

  cp -a "$SRC_DEPS/cctools-port/cctools" "$TMP_BLD/cctools_src"
  (
    cd "$TMP_BLD/cctools"
    CC=clang CXX=clang++ "$TMP_BLD/cctools_src/configure" \
      --target=arm-apple-darwin11 \
      --prefix="$TOOLS" \
      --with-libdispatch="$TOOLS" \
      --with-libblocksruntime="$TOOLS" \
      --disable-tapi-support \
      --disable-xar-support
    make -j"$JOBS" install
  )
fi

for tool in ar as codesign_allocate ctf_insert ld libtool lipo nm nmedit otool ranlib seg_hack strip; do
  if [ -x "$TOOLS/bin/arm-apple-darwin11-$tool" ]; then
    ln -sf "$TOOLS/bin/arm-apple-darwin11-$tool" "$TOOLS/bin/$tool"
  fi
done

echo "=== 3. BUILD migcom + SETUP HOST TOOLS + availability.pl ==="
"$REPO_ROOT/src/tools/build_host_tools.sh"
cp -f "$TOOLS/bin/migcom" "$TOOLS/libexec/migcom"
chmod +x "$TOOLS/libexec/migcom"

cat > "$TOOLS/fake-sdk/usr/local/libexec/availability.pl" << 'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  --ios) echo "2.0 2.1 2.2 3.0 3.1 3.2 4.0 4.1 4.2 4.3 5.0 5.1 6.0 6.1 7.0 7.1 8.0 8.1 8.2 8.3 8.4 9.0 9.1 9.2 9.3 10.0 10.1 10.2 10.3" ;;
  --macosx) echo "10.0 10.1 10.2 10.3 10.4 10.5 10.6 10.7 10.8 10.9 10.10 10.10.2 10.10.3 10.11 10.11.2 10.11.3 10.11.4 10.12 10.12.1 10.12.2 10.12.4 10.13 10.13.1 10.13.2 10.13.4" ;;
esac
EOF
chmod +x "$TOOLS/fake-sdk/usr/local/libexec/availability.pl"

echo "=== 4. SYNC XNU + INSTALLHDRS + BUILD libfirehose_kernel.a & libcc_kext.a ==="
"$REPO_ROOT/src/tools/sync_xnu_wsl.sh"
"$REPO_ROOT/src/tools/xnu-build.sh" installhdrs
"$REPO_ROOT/tools/build_firehose.sh"
"$REPO_ROOT/tools/build_cc_kext.sh"

echo "BOOTSTRAP COMPLETE: $TOOLS"
