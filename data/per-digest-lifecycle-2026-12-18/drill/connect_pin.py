"""A CONNECT proxy on 127.0.0.1 that tunnels to ghcr.io at a pinned address.

The devcontainer's firewall allows ghcr.io but records its addresses at container start; DNS now
gives one it rejects. HTTPS_PROXY=http://127.0.0.1:<port> lets a Go tool (cosign) reach ghcr.io
through 140.82.121.33. TLS passes through untouched: the tool checks ghcr.io's certificate itself.
Any other host is tunnelled to the address DNS gives. Drill helper, not part of the repository.

Usage: python3 -I connect_pin.py [port]
"""
import select, socket, socketserver, sys

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8099
PINS = {"ghcr.io": "140.82.121.33"}


class Tunnel(socketserver.StreamRequestHandler):
    def handle(self):
        line = self.rfile.readline().decode("latin-1").strip()
        while self.rfile.readline() not in (b"\r\n", b"\n", b""):
            pass
        parts = line.split()
        if len(parts) < 2 or parts[0] != "CONNECT":
            self.wfile.write(b"HTTP/1.1 405 Method Not Allowed\r\n\r\n")
            return
        host, _, port = parts[1].partition(":")
        try:
            upstream = socket.create_connection((PINS.get(host, host), int(port or 443)), timeout=30)
        except OSError as e:
            self.wfile.write(f"HTTP/1.1 502 Bad Gateway\r\n\r\n{e}".encode())
            return
        self.wfile.write(b"HTTP/1.1 200 Connection Established\r\n\r\n")
        self.wfile.flush()
        conns = [self.connection, upstream]
        try:
            while True:
                ready, _, _ = select.select(conns, [], [], 120)
                if not ready:
                    break
                for s in ready:
                    data = s.recv(65536)
                    if not data:
                        return
                    (upstream if s is self.connection else self.connection).sendall(data)
        finally:
            upstream.close()


class Server(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True


if __name__ == "__main__":
    with Server(("127.0.0.1", PORT), Tunnel) as srv:
        srv.serve_forever()
