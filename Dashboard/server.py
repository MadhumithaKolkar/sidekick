"""Loopback-only reader for Sidekick's redacted iOS simulator event files."""
import argparse
import json
import threading
import os
import subprocess
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parent
parser = argparse.ArgumentParser()
parser.add_argument("--device",default="booted")
parser.add_argument("--port",type=int,default=8765)
parser.add_argument("--folder",type=Path,help="Open a local archive in read-only mode")
args=parser.parse_args()
if args.folder:
    data=args.folder.resolve(strict=True)
else:
    container=subprocess.check_output(["xcrun","simctl","get_app_container",args.device,"in.sidekick.voicehack","data"],text=True).strip()
    data=Path(container)/"Library/Application Support/SidekickTraces"
    data.mkdir(exist_ok=True,parents=True)
host=f"127.0.0.1:{args.port}"
origin=f"http://{host}"
allowed={"id","run","suite","time","step","kind","action","reason","online","route","ms","status","costPaise"}
reader_lock=threading.Lock()
def reconnect():
    global data
    if args.folder or data.exists():return
    with reader_lock:
        if data.exists():return
        try:
            container=subprocess.check_output(["xcrun","simctl","get_app_container",args.device,"in.sidekick.voicehack","data"],text=True,timeout=3,stderr=subprocess.DEVNULL).strip()
            data=Path(container)/"Library/Application Support/SidekickTraces"
        except (subprocess.SubprocessError,OSError):pass
def snapshot():
    reconnect()
    out=[]
    for f in sorted(data.glob("*.jsonl"),key=lambda p:p.stat().st_mtime,reverse=True)[:200]:
        if f.is_symlink() or len(f.stem)!=36: continue
        try:
            with f.open() as lines:
                for raw in lines:
                    try:
                        row=json.loads(raw)
                        if row.get("run")==f.stem and set(row)<=allowed: out.append(row)
                    except (ValueError,AttributeError): continue
        except FileNotFoundError: pass
    return json.dumps(dict(events=out,readOnly=bool(args.folder),queued=(data/"suite.request").is_file()),ensure_ascii=False).encode()

class Handler(BaseHTTPRequestHandler):
    def log_message(self,*a): pass
    def send(self,body,mime="application/json",status=200):
        self.send_response(status)
        self.send_header("Content-Type",mime)
        self.send_header("Content-Length",str(len(body)))
        self.send_header("Cache-Control","no-store")
        self.send_header("X-Content-Type-Options","nosniff")
        self.send_header("Content-Security-Policy","default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'")
        self.end_headers()
        self.wfile.write(body)
    def do_GET(self):
        if self.headers.get("Host")!=host:return self.send_error(403)
        path=urlsplit(self.path).path
        if path=="/events":return self.send(snapshot())
        files={"/":("index.html","text/html; charset=utf-8"),"/app.js":("app.js","text/javascript; charset=utf-8"),"/style.css":("style.css","text/css"),"/medium.ttf":("../Fonts/Manrope_500Medium.ttf","font/ttf"),"/bold.ttf":("../Fonts/Manrope_800ExtraBold.ttf","font/ttf")}
        if path not in files:return self.send_error(404)
        filename,mime=files[path]
        self.send((ROOT/filename).read_bytes(),mime)
    def do_POST(self):
        if args.folder or self.headers.get("Host")!=host or self.headers.get("Origin")!=origin or self.headers.get("X-Sidekick")!="eval":return self.send_error(403)
        if self.path not in ("/run/offline","/run/map","/run/audio"):return self.send_error(404)
        reconnect()
        if not data.is_dir():return self.send_error(503)
        if self.path=="/run/audio":
            import shutil
            dest=data.parent/"SpeechFixtures"
            dest.mkdir(exist_ok=True)
            for name in ("en","hi","mix","hi2","mix2","neutral"):
                src=ROOT.parent/"build/audio"/(name+".wav")
                if not src.is_file():return self.send_error(409)
                shutil.copyfile(src,dest/src.name)
        try:
            with (data/"suite.request").open("x") as req:req.write(self.path.split("/")[-1])
        except FileExistsError:return self.send(b'{"queued":true}',status=409)
        self.send(b'{"queued":true}')
print(origin,flush=True)
ThreadingHTTPServer(("127.0.0.1",args.port),Handler).serve_forever()
