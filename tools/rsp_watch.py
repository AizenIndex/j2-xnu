import socket
import subprocess
import sys
import time

elf = sys.argv[1]
p = subprocess.Popen(
    ["qemu-system-arm", "-M", "virt", "-cpu", "cortex-a7", "-m", "512",
     "-nographic", "-monitor", "none", "-serial", "none",
     "-gdb", "tcp::12346", "-S", "-kernel", elf],
    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
)
time.sleep(0.4)
try:
    s = socket.create_connection(("127.0.0.1", 12346), timeout=30)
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
    pkt("Hg0"); recv_pkt()
    pkt("Z2,c0034c60,4"); print("Z2 VA 0xc0034c60:", recv_pkt())
    for hit in range(2):
        pkt("c")
        stop = recv_pkt()
        pkt("g")
        regs_hex = recv_pkt()
        words = [int.from_bytes(bytes.fromhex(regs_hex[k*8:(k+1)*8]), "little") for k in range(16)]
        print(f"Hit {hit}: stop={stop} PC={words[15]:#010x} LR={words[14]:#010x} SP={words[13]:#010x} R0={words[0]:#010x}")
        pkt("z2,c0034c60,4"); recv_pkt()
        pkt("s"); recv_pkt()
        pkt("Z2,c0034c60,4"); recv_pkt()
    s.close()
finally:
    p.terminate()
    p.wait(timeout=3)
