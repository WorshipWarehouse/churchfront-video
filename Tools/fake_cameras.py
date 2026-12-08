#!/usr/bin/env python3
"""Three pretend VISCA over IP cameras on this Mac, for testing Churchfront Video with no hardware.

    python3 Tools/fake_cameras.py [first port]

Answers on UDP 52381, 52382 and 52383 (or from the port given), acknowledges every VISCA
command and prints it. Point the app's cameras at 127.0.0.1 with proto sonyUDP and these
ports: CUEVIDEO_FAKECAMS=127.0.0.1 adds three cameras on those ports for a self-test.
"""
import socket, sys, threading

FIRST = int(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1].isdigit() else 52381


def cam(port):
    n = port - FIRST + 1
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("0.0.0.0", port))
    print(f"Fake camera {n} on VISCA over IP UDP {port}", flush=True)
    while True:
        b, addr = s.recvfrom(256)
        if len(b) >= 8 and b[0] == 0x01:
            print(f"CAM{n} VISCA", b[8:].hex(" "), flush=True)
            seq = b[4:8]
            s.sendto(bytes([0x01, 0x11, 0, 3]) + seq + bytes([0x90, 0x41, 0xFF]), addr)  # ACK
            s.sendto(bytes([0x01, 0x11, 0, 3]) + seq + bytes([0x90, 0x51, 0xFF]), addr)  # done
        elif b[:2] == bytes([0x02, 0x00]):
            # The VISCA over IP sequence reset, answered once so the app knows it is there.
            s.sendto(bytes([0x02, 0x01, 0, 1, 0, 0, 0, 0, 0x01]), addr)


for i in range(3):
    threading.Thread(target=cam, args=(FIRST + i,), daemon=True).start()

print("Ctrl-C to stop.", flush=True)
threading.Event().wait()
