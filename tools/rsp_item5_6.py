import pathlib
import socket
import subprocess
import sys
import time

def run_gdb_session(elf, port, mon_port, actions):
    p = subprocess.Popen(
        ["qemu-system-arm", "-M", "virt", "-cpu", "cortex-a7", "-m", "512",
         "-nographic", "-monitor", f"tcp:127.0.0.1:{mon_port},server,nowait",
         "-serial", "none", "-gdb", f"tcp::{port}", "-S", "-kernel", elf],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
    )
    time.sleep(0.5)
    try:
        s = socket.create_connection(("127.0.0.1", port), timeout=30)
        m = socket.create_connection(("127.0.0.1", mon_port), timeout=5)
        time.sleep(0.1)
        m.recv(4096)

        def pkt(cmd):
            cs = sum(cmd.encode()) & 0xFF
            s.sendall(f"${cmd}#{cs:02x}".encode())
        def recv_pkt():
            buf = b""
            while True:
                c = s.recv(4096)
                if not c:
                    return ""
                buf += c
                i = buf.find(b"$")
                if i != -1:
                    j = buf.find(b"#", i + 1)
                    if j != -1 and len(buf) >= j + 3:
                        s.sendall(b"+")
                        return buf[i+1:j].decode(errors="replace")
        def mon(cmd):
            m.sendall((cmd + "\n").encode())
            time.sleep(0.15)
            out = b""
            m.settimeout(0.3)
            try:
                while True:
                    d = m.recv(4096)
                    if not d: break
                    out += d
            except socket.timeout:
                pass
            m.settimeout(5)
            return out.decode(errors="replace")

        pkt("Hg0"); recv_pkt()
        actions(pkt, recv_pkt, mon)
        s.close()
        m.close()
    finally:
        p.terminate()
        p.wait(timeout=3)

print("=== ITEM 6: CANARY 1 STORE IN m3b1 (PA 0x4418e094) ===")
def item6(pkt, recv_pkt, mon):
    pkt("Z0,4418e094,4"); print("Z0 0x4418e094:", recv_pkt())
    pkt("c"); stop = recv_pkt()
    pkt("g"); rh = recv_pkt()
    w = [int.from_bytes(bytes.fromhex(rh[k*8:(k+1)*8]), "little") for k in range(16)]
    print(f"Stop: {stop}")
    print(f"  PC={w[15]:#010x} R0={w[0]:#010x} R1={w[1]:#010x} R2={w[2]:#010x} R4={w[4]:#010x}")
    pkt("m4418e094,4"); print(f"  insn@0x4418e094: {recv_pkt()}")

run_gdb_session(
    str(pathlib.Path(__file__).resolve().parent.parent / "src/m2/build/m3b1-reloc-qemu.elf"),
    12347, 12348, item6
)

print("\n=== ITEM 5: BREAKPOINT AT undef_from_kernel (0x8018c0fc) IN m3b1 ===")
def item5(pkt, recv_pkt, mon):
    pkt("Z0,8018c0fc,4"); print("Z0 0x8018c0fc:", recv_pkt())
    for hit in range(3):
        pkt("c"); stop = recv_pkt()
        pkt("g"); rh = recv_pkt()
        w = [int.from_bytes(bytes.fromhex(rh[k*8:(k+1)*8]), "little") for k in range(16)]
        print(f"Hit {hit}: PC={w[15]:#010x} SP={w[13]:#010x} LR={w[14]:#010x} R0={w[0]:#010x}")
        # Read instruction at LR-4 and LR-8 (in ARM mode undef LR points to next insn, so faulting insn is LR-4)
        pkt(f"m{w[14]-4:x},4"); insn_m4 = recv_pkt()
        print(f"  *(LR-4) @ {w[14]-4:#010x}: {insn_m4}")
        if hit == 0:
            print("  QEMU gva2gpa SP:", mon(f"gva2gpa {w[13]:#x}").strip())
            print("  QEMU info registers (CP15 TTBR/SCTLR):", [l for l in mon("info registers").splitlines() if "TTB" in l or "SCTLR" in l or "SP" in l][:8])
            print("  QEMU info mem (around 0xc0000000):", [l for l in mon("info mem").splitlines() if "c0" in l or "80" in l][:12])
        pkt("z0,8018c0fc,4"); recv_pkt()
        pkt("s"); recv_pkt()
        pkt("Z0,8018c0fc,4"); recv_pkt()

run_gdb_session(
    str(pathlib.Path(__file__).resolve().parent.parent / "src/m2/build/m3b1-reloc-qemu.elf"),
    12349, 12350, item5
)
