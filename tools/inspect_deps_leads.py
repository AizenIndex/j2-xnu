#!/usr/bin/env python3
import os, subprocess, urllib.request, urllib.error, json

def sh(cmd):
    return subprocess.run(cmd, capture_output=True, text=True).stdout.strip()

print("=== bootstrap_cmds commit introducing mach_msg_destroy_from_kernel ===")
print(sh(["git", "-C", os.path.join(os.environ.get("J2_SRC_DEPS", os.path.expanduser("~/j2-xnu-src")), "bootstrap_cmds"), "log", "-S", "mach_msg_destroy_from_kernel", "-p", "-n", "1"])[:2500])

print("\n=== bootstrap_cmds tags near 90-115 ===")
tags = sh(["git", "-C", os.path.join(os.environ.get("J2_SRC_DEPS", os.path.expanduser("~/j2-xnu-src")), "bootstrap_cmds"), "tag"])
print([t for t in tags.splitlines() if any(x in t for x in ["-9", "-10", "-11", "-8"])])

print("\n=== libdispatch tags matching 913 / 1000 ===")
ltags = sh(["git", "ls-remote", "--tags", "https://github.com/apple-oss-distributions/libdispatch.git"])
for l in ltags.splitlines():
    if "913" in l or "890" in l or "912" in l:
        print(l)

print("\n=== LEADS GitHub API check ===")
repos = [
    "dipa-studio/ios-sweet",
    "oosexgang/hakios-xnu-kernel",
    "wardevsa/ios-a5xelte",
    "Exynos3475/android_kernel_samsung_exynos3475",
    "Musicalista/sm-t530-xnu",
    "ignatiusmarcels/ios-j7prime",
    "theatlasteam/ios-j5xnlte",
]
for r in repos:
    url = f"https://api.github.com/repos/{r}"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "j2-xnu-check"})
        with urllib.request.urlopen(req, timeout=8) as resp:
            d = json.loads(resp.read().decode())
            print(f"{r}: HTTP 200 | stars={d.get('stargazers_count')} | pushed={d.get('pushed_at')} | branch={d.get('default_branch')} | desc={d.get('description')}")
    except urllib.error.HTTPError as e:
        print(f"{r}: HTTP {e.code}")
    except Exception as e:
        print(f"{r}: ERR {e}")
