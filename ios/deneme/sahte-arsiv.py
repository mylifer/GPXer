"""Benzetici denemesi için uydurma arşiv: Türkiye'nin herkese açık merkezleri
çevresinde rastgele izler. Kullanım: sahte-arsiv.py arsiv.json [ek kayıt sayısı]
Ek kayıtlar aynı şehirde üst üste binen, sık noktalı yollardır (harita hızı için)."""
import json, math, random, sys, time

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
# Son bir yılın gündelik yolları.
simdi = time.time()
for i in range(210):
    a, ad = yerler[i % 3], f"GPXer-esitleme/kayitlar/yol-{i}.gpx"
    yon, boy, iz = r.random() * 2 * math.pi, r.uniform(0.02, 0.3), []
    for k in range(61):
        t = k / 60
        iz += [round(a[0] + boy * t * math.sin(yon) + 0.02 * math.sin(9 * t), 5), round(a[1] + boy * t * math.cos(yon) + 0.02 * math.sin(7 * t), 5)]
    bas = simdi - (3 + r.random() * 355) * 86400
    kayitlar[ad] = dict(id=ad, name=f"Yol {i + 1}", start=bas, end=bas + 3600, distance=boy * 120000, lines=[iz], districts=[a[2]])
    damga[ad] = "1|1"
# Eski sürümün yanlış topladığı dosya: olanaksız gün sayılmamalı.
ad = "GPXer-esitleme/kayitlar/bozuk.gpx"
kayitlar[ad] = dict(id=ad, name="Bozuk", start=1.4985e9, end=1.4985e9 + 80000, distance=3.3e7, lines=[[39.9, 32.8, 40.1, 33.0]], districts=[])
damga[ad] = "1|1"
# Gerçek uzak yolculuk ve bir günün ortasında okyanusta görünen tek nokta.
for ad, bas, sure, yol, iz in [("uzak", 1.57e9, 4e5, 9e4, [40.70, -74.02, 40.75, -73.98, 40.80, -73.90, 41.00, -73.70]),
                               ("okyanus-a", 1.571e9, 3600, 9e3, [41.01, 28.98, 41.05, 29.02]), ("okyanus-b", 1.57102e9, 60, 0, [39.5, -174.0, 39.5, -174.0]),
                               ("okyanus-c", 1.57104e9, 3600, 9e3, [41.01, 28.98, 41.05, 29.02])]:
    ad = f"GPXer-esitleme/kayitlar/{ad}.gpx"
    kayitlar[ad] = dict(id=ad, name=ad.split("/")[-1][:-4], start=bas, end=bas + sure, distance=yol, lines=[iz], districts=[])
    damga[ad] = "1|1"
# Şehirler arası gidiş gelişler (Yollarım).
for i, (a, b, saat) in enumerate([(0, 1, 5.2), (0, 2, 5.6), (0, 4, 2.4), (1, 5, 3.4), (2, 3, 6.1)] * 5):
    a, b = yerler[a], yerler[b]
    for don in (0, 1):
        x, y = (b, a) if don else (a, b)
        iz = []
        for k in range(121):
            t = k / 120
            iz += [round(x[0] + (y[0] - x[0]) * t + 0.12 * math.sin(math.pi * t) * math.cos(9 * t), 5), round(x[1] + (y[1] - x[1]) * t + 0.1 * math.sin(7 * math.pi * t), 5)]
        bas, ad = 1.5e9 + i * 9.7e6 + don * 2.6e5, f"GPXer-esitleme/kayitlar/sehir-{i}-{don}.gpx"
        yol = 115000 * math.hypot(b[0] - a[0], (b[1] - a[1]) * 0.77)
        kayitlar[ad] = dict(id=ad, name=f"{x[2].split(', ')[1]} – {y[2].split(', ')[1]}", start=bas, end=bas + (saat + r.uniform(-0.4, 0.9)) * 3600, distance=yol, lines=[iz], districts=sorted([a[2], b[2]]))
        damga[ad] = "1|1"
# Geçen yıllarda bugün: gidiş, dönüşlü gezi, ilçe içi ve iki gün süren kayıt; adları dosya adı gibi.
bugun = time.localtime()
for i, (yil, saat, sure, yol, ad, iz) in enumerate([
        (1, 9.5, 1.2, 81000, "WayLog-GPX-20250101093000", [38.462, 27.220, 38.40, 26.80, 38.323, 26.305]),
        (1, 14, 3.5, 130000, "1 Oca 2025 14:00:00", [38.462, 27.220, 38.60, 27.05, 38.668, 26.760, 38.60, 27.05, 38.463, 27.221]),
        (2, 12, 0.3, 700, "Track 004", [38.462, 27.220, 38.465, 27.223]),
        (4, 15, 26, 240000, "31 Ara 2020 15:00:00", [38.462, 27.220, 38.61, 27.43, 39.65, 27.88])]):
    bas, kimlik = time.mktime((bugun.tm_year - yil, bugun.tm_mon, bugun.tm_mday, 0, 0, 0, 0, 0, -1)) + saat * 3600, f"GPXer-esitleme/kayitlar/gecen-{i}.gpx"
    kayitlar[kimlik] = dict(id=kimlik, name=ad, start=bas, end=bas + sure * 3600, distance=yol, lines=[iz], districts=["Bornova, İzmir"])
    if sure > 24:
        kayitlar[kimlik]["days"] = {time.strftime("%Y-%m-%d", time.localtime(bas + k * 86400)): yol / 2 for k in (0, 1)}
        kayitlar[kimlik]["rule"] = 3
    damga[kimlik] = "1|1"
for i in range(int(sys.argv[2]) if len(sys.argv) > 2 else 0):
    a, ad, m = yerler[0], f"GPXer-esitleme/kayitlar/cok-{i}.gpx", i % 40
    iz = []
    for k in range(400):
        iz += [round(a[0] + 0.0006 * k * math.sin(m) + 0.01 * math.sin(k / 15 + m) + r.gauss(0, 4e-5), 5), round(a[1] + 0.0008 * k * math.cos(m) + 0.01 * math.cos(k / 11) + r.gauss(0, 4e-5), 5)]
    bas = simdi - (400 + i) * 86400 / 2
    kayitlar[ad] = dict(id=ad, name=f"Çok {i + 1}", start=bas, end=bas + 3600, distance=30000 + i, lines=[iz], districts=[a[2]])
    damga[ad] = "1|1"
if len(sys.argv) > 2:
    # Harita hızı izlerin üstünde ölçülsün: uzak kayıtlar kalırsa harita okyanusa ortalanıyor.
    kayitlar = {k: v for k, v in kayitlar.items() if all(40.4 < l[0] < 41.7 and 28 < l[1] < 30 and 40.4 < l[-2] < 41.7 and 28 < l[-1] < 30 for l in v["lines"])}
    damga = {k: damga[k] for k in kayitlar}
json.dump(dict(records=kayitlar, stamps=damga), open(sys.argv[1], "w"))
