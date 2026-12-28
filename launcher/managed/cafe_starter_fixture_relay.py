"""Only a disposable, loopback-bound Starter transport fixture; never a command relay."""
import http.server
import pathlib
import ssl
import sys


def main():
    cert, key, control = map(pathlib.Path, sys.argv[1:])

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass  # Never emit request headers or body.

        def do_POST(self):
            valid = (
                self.path == '/device/starter/poll'
                and self.headers.get('Authorization') == 'Bearer ' + 'z' * 43
                and self.headers.get('Content-Length') == '15'
                and self.rfile.read(15) == b'{"ready":false}'
            )
            if valid and (control / 'reject').is_file():
                # Evidence that an authenticated real native trial reached this
                # intentionally failing fixture, not just a local preflight.
                (control / 'rejected-once').write_text('valid non-ready poll rejected', encoding='ascii')
                self.send_error(503)
                return
            if not valid:
                self.send_error(503)
                return
            answer = b'{"start":null}'
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Content-Length', str(len(answer)))
            self.end_headers()
            self.wfile.write(answer)

    server = http.server.HTTPServer(('127.0.0.1', 18443), Handler)
    server.timeout = 5
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.minimum_version = ssl.TLSVersion.TLSv1_2
    tls.load_cert_chain(str(cert), str(key))
    server.socket = tls.wrap_socket(server.socket, server_side=True)
    server.serve_forever()


if __name__ == '__main__':
    main()
