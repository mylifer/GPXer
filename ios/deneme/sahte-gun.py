"""Benzetici denemesi için uydurma bir gün yazar: durak, yürüyüş, araç, uçuş.
Yerler herkese açık noktalardır. Kullanım: sahte-gun.py BELGELER_KLASÖRÜ"""
import datetime as dt, json, math, os, random, sys

docs, rnd, out = sys.argv[1], random.Random(1), {}
# İlk çıkış 07.37'de: cetvelin ilk saati (07) tam üst kenara gelir, kesilmemeli.
day = dt.datetime.now(dt.timezone.utc).replace(hour=5, minute=37, second=0, microsecond=0) - dt.timedelta(days=1)
t, lat, lon, motion = day.timestamp(), 41.0370, 28.9850, "stationary"

def put(**e):
    d = dt.datetime.fromtimestamp(e["t"], dt.timezone.utc).strftime("%Y-%m-%d")
    out.setdefault(d, []).append(json.dumps(e))

def fix(acc=5, speed=0.0):
    k = 111195
    put(k="f", t=t, la=lat + rnd.gauss(0, acc / 3) / k, lo=lon + rnd.gauss(0, acc / 3) / k / math.cos(math.radians(lat)), a=acc, h=50, ha=3, v=speed, va=0.5)

def mode(m):
    global motion
    motion = m
    put(k="m", t=t, m=m, s=t)

def stay(sec):
    global t
    mode("stationary")
    end = t + sec
    while t < end:
        t += 1 if end - t > sec - 300 else 60
        fix(5 if end - t > sec - 300 else 65)

def go(m, la, lo, speed, lost=(0, 0)):
    global t, lat, lon
    mode(m)
    d = math.hypot((la - lat) * 111195, (lo - lon) * 111195 * math.cos(math.radians(lat)))
    n = int(d / speed)
    a, o = (la - lat) / n, (lo - lon) / n
    for i in range(n):
        t += 1; lat += a; lon += o
        # Uydusuz kısım (tünel): ölçüm gelmez, yol tahmindir.
        if not lost[0] <= i < lost[1]: fix(5, speed)
        if m == "walking" and i % 5 == 0: put(k="h", t=t, q=rnd.randint(95, 125))

put(k="L", t=t, n="deneme")
stay(7200)
go("walking", 41.0415, 28.9870, 1.4)
go("automotive", 41.0620, 28.9880, 11); go("automotive", 41.0780, 29.0120, 11)
stay(5400); mark = (t, lat, lon)
go("automotive", 41.1100, 29.0000, 18); go("automotive", 41.2753, 28.7520, 28, lost=(300, 355))
stay(3600)
t += 3900; lat, lon = 38.2924, 27.1570   # uçuş: gökyüzünde ölçüm yok
go("automotive", 38.4180, 27.1290, 15)
stay(3600)

os.makedirs(docs + "/ham", exist_ok=True); os.makedirs(docs + "/veri", exist_ok=True)
for d, lines in out.items():
    with open(f"{docs}/ham/ham-{d}.jsonl", "w") as f: f.write("\n".join(lines) + "\n")
json.dump([dict(id="a", name="Taksim", lat=41.0370, lon=28.9850, radiusM=150, private=True)], open(docs + "/veri/yerler.json", "w"))
json.dump([dict(id="n", t=mark[0] - 60, lat=mark[1], lon=mark[2], text="Kahve güzeldi")], open(docs + "/veri/notlar.json", "w"))
json.dump([{"id": "deneme", "name": "Deneme gezisi", "from": day.strftime("%Y-%m-%d"), "to": day.strftime("%Y-%m-%d")}], open(docs + "/veri/geziler.json", "w"))
# Bilgisayarın dosyası: telefonda olmayan bir yer ve bir ulaşım türü.
os.makedirs(docs + "/deneme/GPXer-telefon", exist_ok=True)
tur = (int((day.timestamp() + 7600) * 1000), int((day.timestamp() + 8100) * 1000))
json.dump({"version": 1, "replaces": True, "notes": {},
           "places": {"b": {"t": 5, "v": dict(id="b", name="Kahveci", lat=mark[1], lon=mark[2], radiusM=100, private=False)}},
           "modes": {"%d-%d" % tur: {"t": 5, "v": {"from": tur[0], "to": tur[1], "mode": "train"}}}},
          open(docs + "/deneme/GPXer-telefon/masaustu-1.veri", "w"))
# Bilgisayarların eşitleme alanı: eski bir kayıt ve telefonun aynı gününün kopyası.
kayitlar = docs + "/deneme/GPXer-esitleme/kayitlar"
os.makedirs(kayitlar, exist_ok=True)
nokta = "".join(f'<trkpt lat="{41.0082 + i * 1.5e-4:.6f}" lon="{28.9784 + 2e-3 * math.sin(i / 25):.6f}"><ele>{60 + 40 * math.sin(i / 40) + rnd.gauss(0, 0.5):.1f}</ele><time>2020-05-01T08:{i // 12:02d}:{i % 12 * 5:02d}Z</time><extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>{rnd.randint(110, 150)}</gpxtpx:hr></gpxtpx:TrackPointExtension></extensions></trkpt>' for i in range(300))
for ad in ("eski-gezi", day.strftime("GPXer-%Y-%m-%d")):
    with open(f"{kayitlar}/{ad}.gpx", "w") as f: f.write(f'<gpx version="1.1" xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1"><trk><name>{ad}</name><trkseg>{nokta}</trkseg></trk></gpx>')
print(day.strftime("%Y-%m-%d"))
