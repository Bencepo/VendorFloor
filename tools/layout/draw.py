# python3 tools/layout/draw.py DIR: draws every page of pages.lua as DIR/<page>.png and lists what is not
# centred: texts and icons of buttons, texts of panels that hold one line only.
import json, sys, glob, os
from PIL import Image, ImageDraw, ImageFont
D = sys.argv[1]
S = 1.6
ROOT = os.path.dirname(os.path.abspath(__file__)) + "/../../"
F = "/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed.ttf"
C = ROOT + "Libs/BencepoUI/art/Cinzel-Bold.ttf"
cache = {}
def font(size, title):
    k = (round(size * S), title)
    if k not in cache: cache[k] = ImageFont.truetype(C if title else F, max(k[0], 6))
    return cache[k]
def rgb(c, k=1.0): return tuple(int(255 * max(0, min(1, v)) * k) for v in c[:3])
def span(t):  # the visible text's box
    l, r, top, bot = t["r"]; w = min(t["tw"], r - l) if t["lines"] == 1 else r - l
    if t["jh"] == "LEFT": return l, l + w
    if t["jh"] == "RIGHT": return r - w, r
    m = (l + r) / 2
    return m - w / 2, m + w / 2
report = []
for path in sorted(glob.glob(D + "/*.json")):
    name = os.path.basename(path)[:-5]
    rows = json.load(open(path), strict=False)
    if not rows: continue
    x0, x1, y1, y0 = rows[0]["r"]
    im = Image.new("RGB", (int((x1 - x0) * S) + 2, int((y1 - y0) * S) + 2), (16, 13, 10))
    dr = ImageDraw.Draw(im, "RGBA")
    X = lambda v: (v - x0) * S
    Y = lambda v: (y1 - v) * S
    byp = {}
    for o in rows:
        l, r, t, b = o["r"]
        if "clip" in o:
            cl, cr, ct, cb = o["clip"]
            if b >= ct or t <= cb or l >= cr or r <= cl: continue
        byp.setdefault(o["p"], []).append(o)
        if r <= l or t <= b: continue
        box = [X(l), Y(t), X(r), Y(b)]
        if o["kind"] == "FontString":
            if o.get("edit"): dr.text((X(l), Y((t + b) / 2)), o["text"], font=font(12, False), fill=(255, 255, 255), anchor="lm"); continue
            f = font(o["size"], o["title"])
            lines = o["text"].replace("\x01", "●").split("\n")
            if o["lines"] > len(lines):
                out = []
                for ln in lines:
                    cur = ""
                    for w in ln.split(" "):
                        if cur and f.getlength(cur + " " + w) > (r - l) * S: out.append(cur); cur = w
                        else: cur = (cur + " " + w).strip()
                    out.append(cur)
                lines = out
            h = o["size"] * S
            y = Y((t + b) / 2) - h * (len(lines) - 1) / 2
            for ln in lines:
                if o["jh"] == "LEFT": dr.text((X(l), y), ln, font=f, fill=rgb(o["col"]), anchor="lm")
                elif o["jh"] == "RIGHT": dr.text((X(r), y), ln, font=f, fill=rgb(o["col"]), anchor="rm")
                else: dr.text((X((l + r) / 2), y), ln, font=f, fill=rgb(o["col"]), anchor="mm")
                y += h
        elif "tex" in o:
            c = o["vc"] or [0.6, 0.6, 0.6, 0.6]
            a = int(255 * max(0, min(1, c[3])))
            small = r - l < 40 and t - b < 40 and r - l > 6 and t - b > 6 and "WHITE" not in o["tex"].upper() and o["tex"] != ""
            if small: dr.ellipse(box, outline=rgb(c) + (max(a, 90),), width=1)
            elif "pill" in o["tex"] or "WHITE" in o["tex"].upper() or o["tex"] == "": dr.rectangle(box, fill=rgb(c) + (a,))
        elif o.get("bg") or o.get("edge"):
            dr.rectangle(box, fill=rgb(o["bg"]) + (int(255 * o["bg"][3]),) if o.get("bg") else None, outline=rgb(o["edge"]) + (int(255 * o["edge"][3]),) if o.get("edge") else None)
    im.save(D + "/" + name + ".png")
    # buttons: texts and small icons together against the button's middle
    for o in rows:
        if o["kind"] != "Button" or not o.get("click"): continue
        l, r, t, b = o["r"]
        if r - l < 8 or r - l > 330 or t - b > 60: continue
        kids = [k for k in byp.get(o["n"], []) if k["r"][1] > k["r"][0]]
        texts = [k for k in kids if k["kind"] == "FontString"]
        icons = [k for k in kids if "tex" in k and 6 < k["r"][1] - k["r"][0] < 40 and 6 < k["r"][2] - k["r"][3] < 40 and k["r"][1] - k["r"][0] < (r - l) * .8 or ("tex" in k and k["r"][1] - k["r"][0] > 6 and abs((k["r"][1] - k["r"][0]) - (k["r"][2] - k["r"][3])) < 1 and k["r"][1] - k["r"][0] < min(r - l, 40) - 1)]
        parts = [span(k) for k in texts] + [(k["r"][0], k["r"][1]) for k in icons]
        if not parts: continue
        if len(texts) == 1 and texts[0]["jh"] != "CENTER": continue  # the head of a column, a row, a switch's label
        dx = (min(p[0] for p in parts) + max(p[1] for p in parts)) / 2 - (l + r) / 2
        dy = max((((k["r"][2] + k["r"][3]) / 2 - (t + b) / 2) for k in texts + icons), key=abs)
        over = max(p[1] for p in parts) > r + .5 or min(p[0] for p in parts) < l - .5
        if abs(dx) > 1 or abs(dy) > 1 or over:
            report.append((name, "%-34s dx %+6.1f dy %+5.1f  %3dx%-3d%s" % (" / ".join(k["text"].strip().replace("\n", " ") for k in texts)[:34] or "(icon)", dx, dy, r - l, t - b, " OVER" if over else "")))
last = None
for n, line in report:
    if n != last: print("==", n); last = n
    print("  ", line)
