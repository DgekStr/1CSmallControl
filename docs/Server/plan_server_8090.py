import http.server, os, socketserver
from datetime import datetime

ROOT = r"E:\_Project\1CSmallControl\docs\Server"
FILE = "new-server-plan.html"
PORT = 8090
LOG = r"C:\Users\DgekStr\AppData\Local\Temp\plan_server.log"

def log(line):
    try:
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except Exception:
        pass
    try:
        print(line, flush=True)
    except Exception:
        pass

class Handler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path in ("/", "/index.html", "/plan", "/plan.html"):
            self.path = "/" + FILE
        return super().do_GET()

    def log_message(self, fmt, *args):
        # На кривом запросе (TLS на HTTP-порт, HTTP/2 preface и т.п.)
        # headers ещё не разобраны — нельзя падать в логгере.
        try:
            ua = (self.headers.get("User-Agent") or "")[:90]
        except Exception:
            ua = "-"
        try:
            msg = fmt % args
        except Exception:
            msg = str(fmt)
        log("%s  %-15s  %s  [%s]" % (
            datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
            self.address_string(),
            msg,
            ua))

os.chdir(ROOT)
socketserver.ThreadingTCPServer.allow_reuse_address = True
with socketserver.ThreadingTCPServer(("0.0.0.0", PORT), Handler) as httpd:
    log("%s  START  serving %s on http://0.0.0.0:%d/" % (
        datetime.now().strftime("%Y-%m-%d %H:%M:%S"), FILE, PORT))
    httpd.serve_forever()
