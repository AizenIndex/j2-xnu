#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
J2XNU="$(cd "$SCRIPT_DIR/../.." && pwd)"
TOOLS="$HOME/j2-xnu-tools"
FAKESDK="$TOOLS/fake-sdk"
XNU="${XNU:-$HOME/xnu-build/src}"
OBJROOT="${OBJROOT:-$HOME/xnu-build/obj}"
DSTROOT="${DSTROOT:-$HOME/xnu-build/dst}"
SYMROOT="${SYMROOT:-$HOME/xnu-build/sym}"
LOGDIR="$J2XNU/build"

mkdir -p "$TOOLS/bin" "$TOOLS/hostinc/mach" "$LOGDIR" "$OBJROOT" "$DSTROOT" "$SYMROOT" "$FAKESDK/usr/local/lib/kernel" "$FAKESDK/usr/local/include/kernel" "$FAKESDK/iPhoneOS.platform"

# 1. Clean Python unifdef shim (preserves lines 43+)
cat > "$TOOLS/bin/unifdef" << 'PYEOF'
#!/usr/bin/env python3
import sys, re

defs = {}
undefs = set()
args = sys.argv[1:]
files = []
i = 0
mode_clean = False
while i < len(args):
    a = args[i]
    if a.startswith('-D'):
        val = a[2:] if len(a) > 2 else args[i+1]
        if len(a) == 2: i += 1
        if '=' in val:
            k, v = val.split('=', 1)
            defs[k] = v
        else:
            defs[val] = '1'
    elif a.startswith('-U'):
        val = a[2:] if len(a) > 2 else args[i+1]
        if len(a) == 2: i += 1
        undefs.add(val)
    elif a in ('-k', '-t', '-B', '-K', '-d', '-x', '-m'):
        if a == '-x' and len(a) == 2: pass
    elif a.startswith('-x'):
        pass
    elif a == '--':
        files.extend(args[i+1:])
        break
    elif a.startswith('-'):
        pass
    else:
        files.append(a)
    i += 1

def eval_expr(expr):
    expr = expr.strip()
    # Check if every identifier is known (in defs or undefs)
    # Replace defined(X) / defined X
    unknown = False
    def rep_defined(m):
        nonlocal unknown
        sym = m.group(1) or m.group(2)
        if sym in defs: return '1'
        if sym in undefs: return '0'
        unknown = True
        return sym
    e = re.sub(r'defined\s*\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)|defined\s+([A-Za-z_][A-Za-z0-9_]*)', rep_defined, expr)
    if unknown:
        return None
    # Replace bare identifiers
    tokens = re.findall(r'[A-Za-z_][A-Za-z0-9_]*|0x[0-9a-fA-F]+|\d+|&&|\|\||!=|==|<=|>=|[()!<>&|+\-*/]', e)
    out = []
    for tok in tokens:
        if re.match(r'^[A-Za-z_][A-Za-z0-9_]*$', tok):
            if tok in defs:
                out.append(defs[tok] if re.match(r'^(0x[0-9a-fA-F]+|\d+)$', defs[tok]) else '1')
            elif tok in undefs:
                out.append('0')
            else:
                return None
        elif tok == '&&': out.append(' and ')
        elif tok == '||': out.append(' or ')
        elif tok == '!': out.append(' not ')
        else: out.append(tok)
    try:
        v = eval(' '.join(out), {"__builtins__": {}}, {})
        return bool(v)
    except Exception:
        return None

def process_lines(lines):
    # stack entries: (state, resolved, seen_true, elif_pending)
    # state: 'KEEP', 'DROP', 'PASSTHROUGH'
    stack = []
    changed = False
    out = []
    dir_re = re.compile(r'^\s*#\s*(ifdef|ifndef|if|elif|else|endif)\b(.*)$')
    for line in lines:
        m = dir_re.match(line)
        parent_drop = any(s[0] == 'DROP' for s in stack)
        if not m:
            if not parent_drop:
                out.append(line)
            continue
        kw, rest = m.group(1), m.group(2)
        # Strip trailing comments cleanly from condition only
        cond_clean = re.sub(r'/\*.*?\*/|//.*$', '', rest).strip()
        if kw == 'ifdef':
            sym = cond_clean.split()[0] if cond_clean else ''
            val = True if sym in defs else (False if sym in undefs else None)
            if parent_drop:
                stack.append(['DROP', False, False])
            elif val is True:
                stack.append(['KEEP', True, True]); changed = True
            elif val is False:
                stack.append(['DROP', True, False]); changed = True
            else:
                stack.append(['PASS', False, False]); out.append(line)
        elif kw == 'ifndef':
            sym = cond_clean.split()[0] if cond_clean else ''
            val = False if sym in defs else (True if sym in undefs else None)
            if parent_drop:
                stack.append(['DROP', False, False])
            elif val is True:
                stack.append(['KEEP', True, True]); changed = True
            elif val is False:
                stack.append(['DROP', True, False]); changed = True
            else:
                stack.append(['PASS', False, False]); out.append(line)
        elif kw == 'if':
            val = eval_expr(cond_clean) if not parent_drop else None
            if parent_drop:
                stack.append(['DROP', False, False])
            elif val is True:
                stack.append(['KEEP', True, True]); changed = True
            elif val is False:
                stack.append(['DROP', True, False]); changed = True
            else:
                stack.append(['PASS', False, False]); out.append(line)
        elif kw == 'elif':
            if not stack: out.append(line); continue
            top = stack[-1]
            outer_drop = any(s[0] == 'DROP' for s in stack[:-1])
            if outer_drop:
                top[0] = 'DROP'
            elif top[1]: # resolved chain
                if top[2]: # already saw true branch
                    top[0] = 'DROP'
                else:
                    val = eval_expr(cond_clean)
                    if val is True:
                        top[0] = 'KEEP'; top[2] = True; changed = True
                    elif val is False:
                        top[0] = 'DROP'; changed = True
                    else:
                        top[0] = 'PASS'; top[1] = False
                        out.append('#if ' + rest + '\n')
            else:
                val = eval_expr(cond_clean)
                if val is False:
                    top[0] = 'DROP'; changed = True
                else:
                    out.append(line)
        elif kw == 'else':
            if not stack: out.append(line); continue
            top = stack[-1]
            outer_drop = any(s[0] == 'DROP' for s in stack[:-1])
            if outer_drop:
                top[0] = 'DROP'
            elif top[1]:
                top[0] = 'DROP' if top[2] else 'KEEP'
                top[2] = True
                changed = True
            else:
                top[0] = 'KEEP'
                out.append(line)
        elif kw == 'endif':
            if not stack: out.append(line); continue
            top = stack.pop()
            outer_drop = any(s[0] == 'DROP' for s in stack)
            if not outer_drop and not top[1]:
                out.append(line)
    return out, changed

data = (open(files[0], 'r', errors='surrogateescape').readlines() if files else sys.stdin.readlines())
res, changed = process_lines(data)
sys.stdout.writelines(res)
sys.exit(1 if changed else 0)
PYEOF
chmod +x "$TOOLS/bin/unifdef"

# 2. xcrun, sw_vers, embedded_device_map wrappers
cat > "$TOOLS/bin/xcrun" << EOF
#!/usr/bin/env bash
FIND_TOOL=""
ACTION=""
while [ \$# -gt 0 ]; do
  case "\$1" in
    -sdk) shift ;;
    -find) shift; FIND_TOOL="\$1" ;;
    -show-sdk-path) ACTION="sdkpath" ;;
    -show-sdk-version) ACTION="sdkver" ;;
    -show-sdk-platform-path) ACTION="platpath" ;;
    -verbose) ;;
  esac
  shift || true
done
case "\$ACTION" in
  sdkpath) echo "$FAKESDK"; exit 0 ;;
  sdkver)  echo "10.3"; exit 0 ;;
  platpath) echo "$FAKESDK/iPhoneOS.platform"; exit 0 ;;
esac
case "\$FIND_TOOL" in
  clang|cc) echo "$TOOLS/bin/xnu-clang" ;;
  clang++|c++) echo "$TOOLS/bin/xnu-clang++" ;;
  mig) echo "$TOOLS/bin/mig" ;;
  migcom) echo "$TOOLS/bin/migcom" ;;
  strip) echo "$TOOLS/bin/arm-apple-darwin11-strip" ;;
  lipo) echo "$TOOLS/bin/arm-apple-darwin11-lipo" ;;
  libtool) echo "$TOOLS/bin/arm-apple-darwin11-libtool" ;;
  nm) echo "$TOOLS/bin/arm-apple-darwin11-nm" ;;
  nmedit) echo "$TOOLS/bin/arm-apple-darwin11-nmedit" ;;
  unifdef) echo "$TOOLS/bin/unifdef" ;;
  dsymutil|ctfconvert|ctfmerge|ctf_insert|codesign_allocate) echo "/bin/true" ;;
  flex) echo "/usr/bin/flex" ;;
  bison) echo "/usr/bin/bison" ;;
  gm4) echo "/usr/bin/m4" ;;
  embedded_device_map) echo "$TOOLS/bin/embedded_device_map" ;;
  *) which "\$FIND_TOOL" 2>/dev/null || echo "/bin/true" ;;
esac
EOF
chmod +x "$TOOLS/bin/xcrun"

cat > "$TOOLS/bin/sw_vers" << 'EOF'
#!/usr/bin/env bash
echo "10.13.6"
EOF
chmod +x "$TOOLS/bin/sw_vers"

cat > "$TOOLS/bin/embedded_device_map" << 'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$TOOLS/bin/embedded_device_map"

# 3. xnu-clang / xnu-clang++ compiler driver wrappers
cat > "$TOOLS/bin/xnu-clang" << EOF
#!/usr/bin/env python3
import os, sys, subprocess

is_cxx = sys.argv[0].endswith('++')
compiler = 'clang++' if is_cxx else 'clang'
args = sys.argv[1:]
new_args = []
i = 0
linking = True
saw_arch = None
while i < len(args):
    a = args[i]
    if a in ('-c', '-S', '-E', '-M', '-MM'):
        linking = False
    if a == '-arch' and i + 1 < len(args):
        saw_arch = args[i + 1]
        i += 2
        continue
    if a.startswith('-miphoneos-version-min=') or a.startswith('-mwatchos-version-min=') or a.startswith('-mmacosx-version-min='):
        i += 1
        continue
    if a == '-Wl,-new_linker':
        i += 1
        continue
    if a == '-lcc_kext':
        new_args.append('$FAKESDK/usr/local/lib/kernel/libcc_kext.a')
        i += 1
        continue
    new_args.append(a)
    i += 1

prefix = []
if saw_arch in ('armv7s', 'armv7', 'armv7k'):
    prefix += ['-target', 'armv7s-apple-ios10.3', '-mcpu=cortex-a7', '-marm']
elif saw_arch == 'x86_64':
    prefix += ['-target', 'x86_64-pc-linux-gnu']
else:
    prefix += ['-target', 'armv7s-apple-ios10.3', '-mcpu=cortex-a7', '-marm']

prefix += ['-Wno-unused-command-line-argument', '-Wno-deprecated-declarations', '-ffile-prefix-map=$XNU=xnu', '-ffile-prefix-map=$OBJROOT=obj']
if linking:
    prefix += ['-fuse-ld=$TOOLS/bin/arm-apple-darwin11-ld']
    if '-fapple-kext' in new_args or '-mkernel' in new_args:
        prefix += ['-static']

lib_dir = '$TOOLS/lib'
ld_prev = os.environ.get('LD_LIBRARY_PATH', '')
os.environ['LD_LIBRARY_PATH'] = f"{lib_dir}:{ld_prev}" if ld_prev else lib_dir

cmd = [compiler] + prefix + new_args
sys.exit(subprocess.call(cmd))
EOF
chmod +x "$TOOLS/bin/xnu-clang"
ln -sf "$TOOLS/bin/xnu-clang" "$TOOLS/bin/xnu-clang++"

# 3b. xnu-host-cc for SETUP/ native tools inside XNU make
cat > "$TOOLS/bin/xnu-host-cc" << EOF
#!/usr/bin/env python3
import sys, subprocess
args = sys.argv[1:]
new_args = []
linking = True
is_kextsym = False
for a in args:
    if a in ('-c', '-S', '-E'): linking = False
    if a.startswith('-mmacosx-version-min='): continue
    if 'kextsymboltool' in a: is_kextsym = True
    new_args.append(a)
prefix = ['-w', '-include', '$TOOLS/hostinc/hostcompat.h', '-include', '$TOOLS/hostinc/mach/mach_init.h', '-I$TOOLS/hostinc']
extra = ['-lstdc++'] if (linking and is_kextsym) else []
sys.exit(subprocess.call(['clang'] + prefix + new_args + extra))
EOF
chmod +x "$TOOLS/bin/xnu-host-cc"

export PATH="$TOOLS/bin:$PATH"
export LD_LIBRARY_PATH="$TOOLS/lib:${LD_LIBRARY_PATH:-}"
export MIGCOM="$TOOLS/libexec/migcom"
export MIGCC="$TOOLS/bin/xnu-clang"
export KERNEL_BUILD_DATE="${KERNEL_BUILD_DATE:-Thu Jan  1 00:00:00 UTC 1970}"
export KERNEL_BUILDER="${KERNEL_BUILDER:-j2-ios-port}"
export ZERO_AR_DATE="${ZERO_AR_DATE:-1}"

COMMON_VARS=(
  "VERSDIR=$XNU"
  "SRCROOT=$XNU"
  "OBJROOT=$OBJROOT"
  "DSTROOT=$DSTROOT"
  "SYMROOT=$SYMROOT"
  "PLATFORM=iPhoneOS"
  "SDKVERSION=10.3"
  "SDKROOT=$FAKESDK"
  "SDKROOT_RESOLVED=$FAKESDK"
  "HOST_SDKROOT=$FAKESDK"
  "HOST_SDKROOT_RESOLVED=$FAKESDK"
  "PLATFORMPATH=$FAKESDK/iPhoneOS.platform"
  "ARCH_CONFIGS=ARM"
  "KERNEL_CONFIGS=DEVELOPMENT"
  "MACHINE_CONFIGS=EXYNOS3475"
  "DEFAULT_ARM_MACHINE_CONFIG=EXYNOS3475"
  "BUILD_WERROR=0"
  "BUILD_LTO=0"
  "BUILD_DSYM=0"
  "DO_CTFCONVERT=0"
  "DO_CTFMERGE=0"
  "DO_CTFMACHO=0"
  "RC_XBS=NO"
  "MAKEJOBS=-j4"
  "SYSCTL_HW_PHYSICALCPU=4"
  "SYSCTL_HW_LOGICALCPU=4"
  "MEMORY_SIZE=8589934592"
  "KERNEL_BUILDS_IN_PARALLEL=1"
  "CC=$TOOLS/bin/xnu-clang"
  "CXX=$TOOLS/bin/xnu-clang++"
  "MIG=$TOOLS/bin/mig"
  "MIGCOM=$TOOLS/libexec/migcom"
  "MIGCC=$TOOLS/bin/xnu-clang"
  "UNIFDEF=$TOOLS/bin/unifdef"
  "STRIP=$TOOLS/bin/arm-apple-darwin11-strip"
  "NM=$TOOLS/bin/arm-apple-darwin11-nm"
  "LIBTOOL=$TOOLS/bin/arm-apple-darwin11-libtool"
  "LIPO=$TOOLS/bin/arm-apple-darwin11-lipo"
  "NMEDIT=$TOOLS/bin/arm-apple-darwin11-nmedit"
  "DSYMUTIL=/bin/true"
  "CTFCONVERT="
  "CTFMERGE="
  "CTFINSERT=/bin/true"
  "XCRUN=$TOOLS/bin/xcrun"
  "HOST_CC=$TOOLS/bin/xnu-host-cc"
  "HOST_FLEX=/usr/bin/flex"
  "HOST_BISON=/usr/bin/bison"
  "HOST_GM4=/usr/bin/m4"
  "HOST_OS_VERSION=10.13.6"
  "HOST_CODESIGN=/bin/true"
  "HOST_CODESIGN_ALLOCATE=/bin/true"
  "EMBEDDED_DEVICE_MAP=$TOOLS/bin/embedded_device_map"
  "PLUTIL=/bin/true"
  "USE_BINARY_PLIST=0"
  "LD_KERNEL_LIBS=-L$FAKESDK/usr/local/lib/kernel -lcc_kext"
)

touch -d "2000-01-01" "$OBJROOT/.mach_kernel.timestamp" "$OBJROOT/.symbolset.timestamp"
rm -f "$OBJROOT/.mach_kernel.timestamp.new" "$OBJROOT/.symbolset.timestamp.new"

cd "$XNU"
MODE="${1:-all}"
LOG="$LOGDIR/xnu_build_${MODE}.log"
T_START=$(date +%s%N)
echo "=== Running xnu-build ($MODE) at $XNU ===" | tee "$LOG"

set +e
make "${COMMON_VARS[@]}" "$MODE" 2>&1 | tee -a "$LOG"
RC=${PIPESTATUS[0]}
set -e
T_END=$(date +%s%N)
ELAPSED_MS=$(( (T_END - T_START) / 1000000 ))
echo "=== xnu-build ($MODE) exited $RC in ${ELAPSED_MS}ms ===" | tee -a "$LOG"
exit "$RC"
