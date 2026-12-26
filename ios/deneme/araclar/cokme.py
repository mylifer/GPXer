"""Son dakikalarda oluşan GPXer çökme raporlarının özetini yazar; varsa 1 ile çıkar."""
import glob, json, os, sys, time

found = [f for f in glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/**/GPXer*"), recursive=True) if time.time() - os.path.getmtime(f) < 60 * float(sys.argv[1] if len(sys.argv) > 1 else 15)]
for f in found:
    print("ÇÖKME", os.path.basename(f))
    try:
        head, body = open(f, errors="replace").read().split("\n", 1)
        d = json.loads(body)
    except ValueError:
        print(open(f, errors="replace").read()[:4000])
        continue
    for k in ("procName", "captureTime", "procLaunch", "exception", "termination", "asi", "lastExceptionBacktrace"):
        if k != "lastExceptionBacktrace" and k in d: print(" ", k, json.dumps(d[k], ensure_ascii=False)[:600])
    images = d.get("usedImages", [])
    def show(frames):
        for x in frames[:40]:
            i = images[x["imageIndex"]] if x.get("imageIndex", -1) < len(images) else {}
            print("   ", i.get("name", "?"), x.get("symbol", hex(x.get("imageOffset", 0))), "+", x.get("symbolLocation", ""), x.get("sourceFile", ""), x.get("sourceLine", ""))
    if d.get("lastExceptionBacktrace"): print("  özel durum:"); show(d["lastExceptionBacktrace"])
    for t in d.get("threads", []):
        if t.get("triggered"): print("  iş parçacığı:", t.get("queue", t.get("name", ""))); show(t["frames"])
sys.exit(bool(found))
