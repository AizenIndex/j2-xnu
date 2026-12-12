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
    new_args.append(a)
    i += 1

prefix = []
if saw_arch in ('armv7s', 'armv7', 'armv7k'):
    prefix += ['-target', 'armv7s-apple-ios10.3', '-mcpu=cortex-a7', '-marm']
elif saw_arch == 'x86_64':
    prefix += ['-target', 'x86_64-pc-linux-gnu']
else:
    prefix += ['-target', 'armv7s-apple-ios10.3', '-mcpu=cortex-a7', '-marm']

prefix += ['-Wno-unused-command-line-argument', '-Wno-deprecated-declarations']
if linking:
    prefix += ['-fuse-ld=${J2_TOOLS}/bin/arm-apple-darwin11-ld']

lib_dir = '${J2_TOOLS}/lib'
ld_prev = os.environ.get('LD_LIBRARY_PATH', '')
os.environ['LD_LIBRARY_PATH'] = f"{lib_dir}:{ld_prev}" if ld_prev else lib_dir

cmd = [compiler] + prefix + new_args
sys.exit(subprocess.call(cmd))
