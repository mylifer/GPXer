"""Benzetici denemesi için uydurma arşiv: Türkiye'nin herkese açık merkezleri
çevresinde rastgele izler. Kullanım: sahte-arsiv.py arsiv.json"""
import json, math, random, sys

r = random.Random(4)
yerler = [(41.01, 28.98, "Fatih, İstanbul"), (39.92, 32.85, "Çankaya, Ankara"), (38.42, 27.14, "Konak, İzmir"), (36.89, 30.70, "Muratpaşa, Antalya"),
          (40.19, 29.06, "Osmangazi, Bursa"), (38.64, 34.83, "Nevşehir Merkez, Nevşehir"), (41.00, 39.72, "Ortahisar, Trabzon"), (42.70, 23.32, None), (37.98, 23.73, None)]
kayitlar, damga = {}, {}
for i in range(240):
    a = r.choice(yerler)
    b = r.choice(yerler) if i % 6 == 0 else (a[0] + r.gauss(0, 0.25), a[1] + r.gauss(0, 0.3), a[2])
    iz, n, d = [], 160, 0.0
    sap = r.gauss(0, 0.12)
    for k in range(n + 1):
        t = k / n
        la = a[0] + (b[0] - a[0]) * t + sap * math.sin(math.pi * t) + r.gauss(0, 0.004)
        lo = a[1] + (b[1] - a[1]) * t + sap * math.sin(2 * math.pi * t) + r.gauss(0, 0.004)
        if iz: d += math.hypot((la - iz[-2]) * 111195, (lo - iz[-1]) * 85000)
        iz += [round(la, 5), round(lo, 5)]
    bas, ad = 1.45e9 + i * 1.35 * 86400 * 5, f"GPXer-esitleme/kayitlar/gezi-{i}.gpx"
    kayitlar[ad] = dict(id=ad, name=f"Gezi {i + 1}", start=bas, end=bas + 5400 + r.random() * 9000, distance=d, lines=[iz], districts=sorted({x[2] for x in (a, b) if x[2]}))
    damga[ad] = "1|1"
json.dump(dict(records=kayitlar, stamps=damga), open(sys.argv[1], "w"))
