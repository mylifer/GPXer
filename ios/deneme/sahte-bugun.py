"""Yük ölçümü için uydurma, yoğun bir bugün: gece yarısından (UTC) şu ana dek
sırayla araç, duruş, yürüyüş; saniyede bir ölçüm. Kullanım: sahte-bugun.py BELGELER_KLASÖRÜ"""
import datetime as dt, json, math, os, random, sys

docs, r = sys.argv[1], random.Random(7)
now = dt.datetime.now(dt.timezone.utc)
gun = now.replace(hour=0, minute=0, second=0, microsecond=0)
t, son, la, lo, sira = gun.timestamp(), now.timestamp() - 120, 41.0, 29.0, 0
satir = [json.dumps(dict(k="L", t=t, n="deneme"))]
while t < son:
    tur, sure, hiz = [("automotive", 2400, 13), ("stationary", 1500, 0), ("walking", 1200, 1.4), ("stationary", 2400, 0)][sira % 4]
    satir.append(json.dumps(dict(k="m", t=t, m=tur, s=t)))
    for i in range(sure):
        t += 1
        if t >= son: break
        if hiz:
            a = 1.2 * math.sin(i / 40) + sira
            la += hiz * math.cos(a) / 111195; lo += hiz * math.sin(a) / 84000
        elif i > 300 and i % 60: continue
        satir.append(json.dumps(dict(k="f", t=t, la=la + r.gauss(0, 1) / 111195, lo=lo + r.gauss(0, 1) / 84000, a=5, h=50 + 20 * math.sin(t / 300), ha=3, v=hiz, va=0.4)))
    sira += 1
os.makedirs(docs + "/ham", exist_ok=True)
with open(f"{docs}/ham/ham-{gun:%Y-%m-%d}.jsonl", "w") as f: f.write("\n".join(satir) + "\n")
print(len(satir), "satır")
