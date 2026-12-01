# i20 face sidecar (build 15, owner: "everything heavy on my server"): face-aware head-and-shoulders crop boxes for
# round player photos, worked out once here (OpenCV YuNet) instead of Vision on every phone.
#   GET /box?url=<picture>  ->  {"box": [x, y, w, h]}  (normalised to the picture's width / height; may reach past
#                                the edges = transparent padding)   or {"box": null} when no face is found.
# Same framing as the app's FaceCrop.faceRect: face ~47% of the circle, eyes a little above the centre.
import json, os, threading, urllib.parse, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import numpy as np, cv2

MODEL = os.environ.get("MODEL", "/app/yunet.onnx")
RELAY = os.environ.get("RELAY", "http://relay:8787")
lock = threading.Lock()
det = cv2.FaceDetectorYN.create(MODEL, "", (320, 320), 0.75, 0.3, 50)
cv2.setNumThreads(1)

def fetch(u):
    host = urllib.parse.urlparse(u).hostname or ""
    src = u if host.endswith("irqus.com") else RELAY + "/x/u?url=" + urllib.parse.quote(u, safe="")
    req = urllib.request.Request(src, headers={"User-Agent": "i20-face/1.0"})
    with urllib.request.urlopen(req, timeout=8) as r:
        return r.read()

def box(data):
    a = np.frombuffer(data, np.uint8)
    img = cv2.imdecode(a, cv2.IMREAD_UNCHANGED)
    if img is None: return None
    if img.ndim == 2: img = cv2.cvtColor(img, cv2.COLOR_GRAY2BGR)
    if img.shape[2] == 4:      # cut-out headshots: on mid grey, like a card
        al = img[:, :, 3:4].astype(np.float32) / 255.0
        img = (img[:, :, :3].astype(np.float32) * al + 128 * (1 - al)).astype(np.uint8)
    H, W = img.shape[:2]
    s = min(1.0, 640.0 / max(W, H))
    small = cv2.resize(img, (max(1, int(W * s)), max(1, int(H * s)))) if s < 1 else img
    h, w = small.shape[:2]
    with lock:
        det.setInputSize((w, h))
        _, faces = det.detect(small)
    if faces is None or len(faces) == 0: return None
    f = max(faces, key=lambda r: r[2] * r[3])
    fx, fy, fw, fh = [float(v) / s for v in f[:4]]
    side = max(fh, fw) / 0.47
    side = min(side, min(W, H) * 1.15)
    eyes = fy + fh * 0.42
    x = fx + fw / 2 - side / 2
    y = eyes - side * 0.44
    return [round(x / W, 4), round(y / H, 4), round(side / W, 4), round(side / H, 4)]

def resize(data, w, h):
    """Build 25: news thumbnail — cover-crop to w x h (centre), INTER_AREA, JPEG q80."""
    a = np.frombuffer(data, np.uint8)
    img = cv2.imdecode(a, cv2.IMREAD_COLOR)
    if img is None: return None
    H0, W0 = img.shape[:2]
    s = max(w / W0, h / H0)
    nw, nh = max(w, int(round(W0 * s))), max(h, int(round(H0 * s)))
    img = cv2.resize(img, (nw, nh), interpolation=cv2.INTER_AREA if s < 1 else cv2.INTER_LINEAR)
    x, y = (nw - w) // 2, (nh - h) // 2
    img = img[y:y + h, x:x + w]
    ok, enc = cv2.imencode(".jpg", img, [int(cv2.IMWRITE_JPEG_QUALITY), 80, int(cv2.IMWRITE_JPEG_PROGRESSIVE), 1])
    return enc.tobytes() if ok else None

def fit(data, m, q=78):
    """Build 27 (owner: Legends photos load slowly): a photo scaled down so its longer side is at most m px (never
    up), no crop, JPEG progressive. Transparent cut-outs go on the app's card colour."""
    a = np.frombuffer(data, np.uint8)
    img = cv2.imdecode(a, cv2.IMREAD_UNCHANGED)
    if img is None: return None
    if img.ndim == 2: img = cv2.cvtColor(img, cv2.COLOR_GRAY2BGR)
    if img.shape[2] == 4:
        al = img[:, :, 3:4].astype(np.float32) / 255.0
        img = (img[:, :, :3].astype(np.float32) * al + 18 * (1 - al)).astype(np.uint8)
    H0, W0 = img.shape[:2]
    s = min(1.0, m / float(max(W0, H0)))
    if s < 1: img = cv2.resize(img, (max(1, int(round(W0 * s))), max(1, int(round(H0 * s)))), interpolation=cv2.INTER_AREA)
    ok, enc = cv2.imencode(".jpg", img, [int(cv2.IMWRITE_JPEG_QUALITY), q, int(cv2.IMWRITE_JPEG_PROGRESSIVE), 1])
    return enc.tobytes() if ok else None

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        p = urllib.parse.urlparse(self.path)
        if p.path != "/resize":
            self.send_response(404); self.end_headers(); return
        q = urllib.parse.parse_qs(p.query)
        try:
            if q.get("fit"):
                m = max(32, min(1600, int(q["fit"][0])))
                n = int(self.headers.get("Content-Length") or 0)
                if n <= 0 or n > 12_000_000: raise ValueError("size")
                out = fit(self.rfile.read(n), m)
                if not out: raise ValueError("decode")
                self.send_response(200); self.send_header("Content-Type", "image/jpeg"); self.send_header("Content-Length", str(len(out))); self.end_headers()
                self.wfile.write(out); return
            w = max(16, min(640, int((q.get("w") or ["240"])[0]))); h = max(16, min(640, int((q.get("h") or ["160"])[0])))
            n = int(self.headers.get("Content-Length") or 0)
            if n <= 0 or n > 8_000_000: raise ValueError("size")
            out = resize(self.rfile.read(n), w, h)
            if not out: raise ValueError("decode")
            self.send_response(200); self.send_header("Content-Type", "image/jpeg"); self.send_header("Content-Length", str(len(out))); self.end_headers()
            self.wfile.write(out)
        except Exception as e:
            b = str(e)[:100].encode(); self.send_response(422); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        p = urllib.parse.urlparse(self.path)
        if p.path == "/health":
            self.send_response(200); self.end_headers(); self.wfile.write(b"ok"); return
        if p.path != "/box":
            self.send_response(404); self.end_headers(); return
        u = (urllib.parse.parse_qs(p.query).get("url") or [""])[0]
        if not u.startswith("https://"):
            self.send_response(400); self.end_headers(); return
        try:
            b = json.dumps({"box": box(fetch(u))}).encode()
            self.send_response(200)
        except Exception as e:
            b = json.dumps({"error": str(e)[:200]}).encode()
            self.send_response(502)
        self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(b))); self.end_headers()
        self.wfile.write(b)

if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 8791), H).serve_forever()
