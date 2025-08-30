#!/usr/bin/env python3
import os
import socket
import struct
import random
import time

HOST = os.environ.get("HOST", "127.0.0.1")
PORT = int(os.environ.get("PORT", "5005"))
COUNT = int(os.environ.get("COUNT", "1000"))
FPS = float(os.environ.get("FPS", "30"))
MAX_BYTES = int(os.environ.get("MAX_BYTES", "8000"))  # cap per datagram

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
addr = (HOST, PORT)

frame = 0
dt = 1.0 / FPS if FPS > 0 else 0.0333
max_pts = max(1, (MAX_BYTES - 12) // 12)
send_count = min(COUNT, max_pts)
if send_count < COUNT:
    print(f"[sender] MAX_BYTES={MAX_BYTES} caps points per datagram to {send_count}/{COUNT}")
print(f"[sender] sending to {addr} at {FPS} fps with {send_count} points")
try:
    while True:
        # Header: magic 'FCP1' (little endian), count, frameId
        buf = bytearray()
        buf += struct.pack('<I', 0x31504346)
        buf += struct.pack('<I', send_count)
        buf += struct.pack('<I', frame)
        # Payload: COUNT * float32 xyz
        for i in range(send_count):
            a = (i * 137) % 360
            r = 200 + 50 * (random.random() - 0.5)
            x = r * random.random()
            y = r * random.random() * 0.5
            z = 50 * random.random()
            buf += struct.pack('<fff', x, y, z)
        sock.sendto(buf, addr)
        frame += 1
        time.sleep(dt)
except KeyboardInterrupt:
    pass
