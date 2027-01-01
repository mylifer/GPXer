"""Benzetici denemesi için Sağlık'tan gelmiş gibi duran uydurma yürüyüşler (benzeticide
Sağlık izni verilemez). Kullanım: sahte-saglik.py "Application Support klasörü" """
import datetime, math, os, sys

os.makedirs(sys.argv[1] + "/saglik", exist_ok=True)
for gun, ad, boy in [("2021-05-03", "Yürüyüş", 0.006), ("2021-05-09", "Koşu", 0.011), ("2022-10-16", "Doğa Yürüyüşü", 0.02)]:
    t0 = datetime.datetime.fromisoformat(gun + "T07:30:00+00:00")
    satir = []
    for k in range(400):
        a = 2 * math.pi * k / 399
        la, lo = 41 + boy * math.sin(a) + boy / 6 * math.sin(5 * a), 29 + boy * 1.3 * (1 - math.cos(a)) + boy / 5 * math.sin(4 * a)
        satir.append(f'<trkpt lat="{la:.6f}" lon="{lo:.6f}"><ele>{60 + 30 * math.sin(a):.1f}</ele><time>{(t0 + datetime.timedelta(seconds=k * boy * 2500)).strftime("%Y-%m-%dT%H:%M:%SZ")}</time></trkpt>')
    with open(f"{sys.argv[1]}/saglik/GPXer-{gun}-uydurma.gpx", "w") as f:
        f.write(f'<?xml version="1.0"?><gpx version="1.1" creator="deneme" xmlns="http://www.topografix.com/GPX/1/1"><trk><name>{ad}</name><trkseg>{"".join(satir)}</trkseg></trk></gpx>')
