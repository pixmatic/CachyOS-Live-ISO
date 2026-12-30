#!/usr/bin/env python3
"""Servidor web de prueba que exige certificado de cliente.

Uso: test-server.py <dir>    con clients.pem, server.pem y server.key
https://localhost:8443 usa TLS 1.3 (firma PSS) y https://localhost:8444, TLS 1.2.
"""
import http.server, ssl, sys, threading, time

d = sys.argv[1]


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        cert = self.connection.getpeercert()
        name = dict(x[0] for x in cert["subject"])["commonName"]
        images = "".join(f'<img src="/{i}.png" alt="{i} ">' for i in range(6)) if self.path == "/" else ""
        body = f"<h1>Identificado: {name}</h1><p>{self.connection.version()}</p>{images}".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        print(f"{self.server.server_port}: OK {name} {self.connection.version()}", flush=True)

    def log_message(self, *a):
        pass


class Server(http.server.ThreadingHTTPServer):
    # La negociación, en el hilo de cada conexión: puede tardar lo que tarde polkit
    def finish_request(self, request, client):
        start = time.monotonic()
        try:
            request.do_handshake()
        except (OSError, ssl.SSLError) as e:
            print(f"{self.server_port}: handshake failed after {time.monotonic() - start:.1f}s: {e}", flush=True)
            return
        print(f"{self.server_port}: handshake {time.monotonic() - start:.1f}s", flush=True)
        super().finish_request(request, client)


def serve(port, version):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ctx.maximum_version = version
    ctx.load_cert_chain(f"{d}/server.pem", f"{d}/server.key")
    ctx.load_verify_locations(f"{d}/clients.pem")
    ctx.verify_mode = ssl.CERT_REQUIRED
    srv = Server(("127.0.0.1", port), Handler)
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True, do_handshake_on_connect=False)
    srv.serve_forever()


threading.Thread(target=serve, args=(8444, ssl.TLSVersion.TLSv1_2), daemon=True).start()
serve(8443, ssl.TLSVersion.TLSv1_3)
