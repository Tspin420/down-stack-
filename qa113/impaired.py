"""UDP link for two local QA processes. No system network settings change."""
import heapq
import select
import socket
import time


class Link:
    def __init__(self, host_port, profile):
        self.host = ("127.0.0.1", host_port)
        self.guest = None
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind(("127.0.0.1", 0))
        self.port = self.sock.getsockname()[1]
        self.profile = profile
        self.pending = []
        self.received = [0, 0]
        self.forwarded = [0, 0]
        self.dropped = 0
        self.first = None

    def pump(self):
        now = time.monotonic()
        while self.pending and self.pending[0][0] <= now:
            _, _, direction, payload, dest = heapq.heappop(self.pending)
            self.sock.sendto(payload, dest)
            self.forwarded[direction] += 1
        wait = max(0, min(0.02, self.pending[0][0]-now)) if self.pending else 0.02
        if not select.select([self.sock], [], [], wait)[0]:
            return
        try:
            payload, src = self.sock.recvfrom(65535)
        except ConnectionResetError:
            # Windows can report an ICMP response after the guest exits.
            return
        now = time.monotonic()
        if self.guest is None and src != self.host:
            self.guest = src
            self.first = now
        if not self.guest or src not in (self.host, self.guest):
            return
        direction = int(src == self.host)
        dest = self.guest if direction else self.host
        self.received[direction] += 1
        n = self.received[direction]
        # Limit loss to startup so it cannot discard the final disconnect.
        if self.profile == "loss" and (n == 1 or (n % 10 == 0 and now-self.first < 2.5)):
            self.dropped += 1
            return
        delay = {"latency": 0.080, "jitter": (0.015,0.090,0.030,0.060)[n % 4],
                 "loss": 0.035}[self.profile]
        heapq.heappush(self.pending, (now+delay, sum(self.received), direction, payload, dest))

    def finish(self):
        self.sock.close()
        print("LINK", self.profile, "forwarded", self.forwarded, "dropped", self.dropped, flush=True)
        if min(self.forwarded) < 2 or (self.profile == "loss" and self.dropped < 2):
            raise RuntimeError("Missing two-way traffic or loss coverage")
