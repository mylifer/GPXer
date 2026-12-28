"""Telefondaki yol verisini (Veri/yollar.bin) üretir: araç ve yaya yolları, yalnızca biçimleri.

Kaynak: Overture Maps, "segment" (© OpenStreetMap katkıcıları, ODbL). Önce bölge
indirilir (parquet), sonra sıkıştırılır:

  pip install pyarrow shapely numpy
  python3 yollar.py indir 25.5 35.7 45.0 42.3 tr.parquet
  python3 yollar.py yaz tr.parquet ../../GPXerTracker/GPXerTracker/Veri/yollar.bin

Dosya: "YOL2", Int32 x0, y0 (1e-5 derece), hücre, sütun, satır; UInt32 başlangıçlar
(sütun × satır + 1); sonra hücreler. Hücredeki her yol: nokta sayısı ve bayraklar
(n × 4 + yalnız yaya × 2 + tek yön), sonra noktalar: (zikzak fark x) × 2 + düğüm mü, zikzak fark y.
İlk noktanın farkı hücrenin köşesindendir. Bütün sayılar değişken uzunlukludur.
Yol, başladığı hücrededir; hücreden çıkınca biter ve ötekinde sürer.
"""
import collections, io, json, math, os, re, struct, sys, time, urllib.request
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from multiprocessing import get_context

KAYNAK = "https://overturemaps-us-west-2.s3.amazonaws.com/"
KLASOR = "release/2026-12-16.0/theme=transportation/type=segment/"
ARAC = {"motorway", "trunk", "primary", "secondary", "tertiary", "residential", "unclassified", "living_street", "service"}
YAYA = {"footway", "pedestrian", "path", "steps"}
HEPSI = ARAC | YAYA
# Site ve otopark içi, kaldırım: çizgiyi yandaki yoldan çalar.
ATLA = {"driveway", "parking_aisle", "drive_through", "sidewalk", "crosswalk"}
HUCRE = 2000
SINIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../src/assets/geo/tr-iller.geojson")


def al(url, bas={}):
    for i in range(5):
        try:
            return urllib.request.urlopen(urllib.request.Request(url, headers=bas), timeout=60).read()
        except Exception as e:
            hata = e
            time.sleep(1 + i)
    raise hata


class Uzak(io.RawIOBase):
    def __init__(s, ad, boy): s.u, s.n, s.p = KAYNAK + ad.replace("=", "%3D"), boy, 0
    def readable(s): return True
    def seekable(s): return True
    def seek(s, o, w=0): s.p = o if w == 0 else s.p + o if w == 1 else s.n + o; return s.p
    def tell(s): return s.p
    def read(s, n=-1):
        n = s.n - s.p if n < 0 else n
        if n == 0: return b""
        d = al(s.u, {"Range": f"bytes={s.p}-{s.p + n - 1}"})
        s.p += len(d)
        return d


def indir(x0, y0, x1, y1, hedef):
    import pyarrow.compute as pc, pyarrow.parquet as pq
    liste = al(KAYNAK + "?list-type=2&prefix=" + KLASOR.replace("=", "%3D")).decode()
    dosyalar = [(k, int(n)) for k, n in re.findall(r"<Key>([^<]+)</Key>.*?<Size>(\d+)</Size>", liste, re.S)]

    def kumeler(f):
        m = pq.ParquetFile(Uzak(*f)).metadata
        ix = {m.row_group(0).column(i).path_in_schema: i for i in range(m.num_columns)}
        s = lambda g, c: m.row_group(g).column(ix["bbox." + c]).statistics
        return [(f, g) for g in range(m.num_row_groups)
                if s(g, "xmin").min < x1 and s(g, "xmax").max > x0 and s(g, "ymin").min < y1 and s(g, "ymax").max > y0]

    def oku(a):
        t = pq.ParquetFile(Uzak(*a[0]), pre_buffer=True).read_row_group(a[1], columns=["geometry", "bbox", "subtype", "class", "subclass", "access_restrictions", "connectors"])
        b = t["bbox"].combine_chunks()
        f = lambda c: pc.struct_field(b, c)
        m = pc.and_(pc.and_(pc.less(f("xmin"), x1), pc.greater(f("xmax"), x0)), pc.and_(pc.less(f("ymin"), y1), pc.greater(f("ymax"), y0)))
        m = pc.and_(m, pc.and_(pc.equal(t["subtype"].combine_chunks(), "road"), pc.is_in(t["class"].combine_chunks(), value_set=__import__("pyarrow").array(sorted(HEPSI)))))
        return t.filter(m).drop(["bbox", "subtype"])

    with ThreadPoolExecutor(16) as ex: isler = [x for r in ex.map(kumeler, dosyalar) for x in r]
    yazici = None
    with ThreadPoolExecutor(6) as ex:
        for t in ex.map(oku, isler):
            yazici = yazici or pq.ParquetWriter(hedef, t.schema, compression="zstd")
            yazici.write_table(t)
    yazici.close()


def yon(kisitlar):
    """1: çizildiği yönde tek yön, -1: tersine, 0: iki yönlü."""
    for a in kisitlar or []:
        w = a["when"]
        if a["access_type"] == "denied" and a["between"] is None and w and w["heading"] and not (w["during"] or w["using"] or w["recognized"] or w["vehicle"]) \
                and (not w["mode"] or {"motor_vehicle", "vehicle", "car"} & set(w["mode"])):
            return 1 if w["heading"] == "backward" else -1
    return 0


def sayi(b, n):
    while n > 127:
        b.append(n & 127 | 128)
        n >>= 7
    b.append(n)


def zikzak(n): return n * 2 if n >= 0 else -n * 2 - 1


def cevir(a):
    """Bir küme yolu hücrelere böler: {(sütun, satır): bayt}."""
    import numpy as np, pyarrow.parquet as pq, shapely
    dosya, grup = a
    t = pq.ParquetFile(dosya).read_row_group(grup)
    g = shapely.from_wkb(t["geometry"].to_numpy(zero_copy_only=False))
    ic = shapely.intersects(ULKE, g)
    cikan = collections.defaultdict(bytearray)
    sinif, alt, kisit, bag = t["class"].to_pylist(), t["subclass"].to_pylist(), t["access_restrictions"].to_pylist(), t["connectors"].to_pylist()
    for i in np.flatnonzero(ic):
        if sinif[i] not in HEPSI or alt[i] in ATLA: continue
        c = shapely.get_coordinates(g[i])
        k = math.cos(math.radians(c[0, 1]))
        m = c * (111320 * k, 110574)
        s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(m, axis=0).T))])
        dugum = sorted({0, len(c) - 1} | {int(np.abs(s - b["at"] * s[-1]).argmin()) for b in bag[i] or [] if b["connector_id"] in ORTAK})
        nokta = []
        for x, y in zip(dugum, dugum[1:]):
            p = shapely.get_coordinates(shapely.simplify(shapely.linestrings(m[x:y + 1]), 2.5 if sinif[i] in ("unclassified", "path") else 1.5)) / (111320 * k, 110574)
            # Uzun düz parça hücre atlamasın.
            for j in range(1, len(p)):
                n = max(1, math.ceil(max(abs(p[j] - p[j - 1])) * 1e5 / 1000))
                for z in range(n): nokta.append((p[j - 1] + (p[j] - p[j - 1]) * z / n, j == 1 and z == 0))
        nokta.append((c[-1], True))
        q = []
        for p, d in nokta:
            z = (int(round(p[0] * 1e5)), int(round(p[1] * 1e5)))
            if q and q[-1][0] == z: q[-1] = (z, q[-1][1] or d)
            else: q.append((z, d))
        if len(q) < 2: continue
        yaya = sinif[i] in YAYA
        tek = 0 if yaya else yon(kisit[i])
        if tek < 0: q.reverse()
        bas = 0
        while bas < len(q) - 1:
            h = (q[bas][0][0] // HUCRE, q[bas][0][1] // HUCRE)
            son = bas + 1
            while son < len(q) - 1 and (q[son][0][0] // HUCRE, q[son][0][1] // HUCRE) == h: son += 1
            b = cikan[h]
            sayi(b, (son - bas + 1) * 4 + yaya * 2 + (tek != 0))
            px, py = h[0] * HUCRE, h[1] * HUCRE
            for j in range(bas, son + 1):
                (x, y), d = q[j]
                sayi(b, zikzak(x - px) * 2 + (d or j == bas or j == son))
                sayi(b, zikzak(y - py))
                px, py = x, y
            bas = son
    return {h: bytes(b) for h, b in cikan.items()}


def yaz(kaynak, hedef):
    global ULKE, ORTAK
    import numpy as np, pyarrow.compute as pc, pyarrow.parquet as pq, shapely
    iller = []
    for f in json.load(open(SINIR))["features"]:
        s = f["geometry"]["coordinates"]
        # Yalnız dış sınır; bozuk (tek noktalı) halkalar atlanır.
        iller += [shapely.polygons(p[0]) for p in (s if f["geometry"]["type"] == "MultiPolygon" else [s]) if len(p[0]) > 3]
    ULKE = shapely.simplify(shapely.union_all(shapely.make_valid(np.array(iller))).buffer(0.01), 0.002)
    shapely.prepare(ULKE)
    pf = pq.ParquetFile(kaynak)
    # Yalnızca iki yolun paylaştığı bağlantılar düğümdür.
    say = collections.Counter()
    for g in range(pf.num_row_groups):
        t = pf.read_row_group(g, columns=["class", "connectors"])
        t = t.filter(pc.is_in(t["class"], value_set=__import__("pyarrow").array(sorted(HEPSI))))
        if len(t): say.update(pc.struct_field(pc.list_flatten(t["connectors"].combine_chunks()), "connector_id").to_pylist())
    ORTAK = {k for k, n in say.items() if n > 1}
    del say
    hepsi = collections.defaultdict(bytearray)
    with ProcessPoolExecutor(4, mp_context=get_context("fork")) as ex:
        for r in ex.map(cevir, [(kaynak, g) for g in range(pf.num_row_groups)]):
            for h, b in r.items(): hepsi[h] += b
    x0, x1 = min(h[0] for h in hepsi), max(h[0] for h in hepsi)
    y0, y1 = min(h[1] for h in hepsi), max(h[1] for h in hepsi)
    nx, ny = x1 - x0 + 1, y1 - y0 + 1
    yer, govde = [0], bytearray()
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            govde += hepsi.get((x, y), b"")
            yer.append(len(govde))
    with open(hedef, "wb") as f:
        f.write(b"YOL2" + struct.pack("<5i", x0 * HUCRE, y0 * HUCRE, HUCRE, nx, ny) + struct.pack(f"<{len(yer)}I", *yer) + govde)
    print(len(hepsi), "hücre,", os.path.getsize(hedef) // 1024, "KB")


if __name__ == "__main__":
    if sys.argv[1] == "indir": indir(*map(float, sys.argv[2:6]), sys.argv[6])
    else: yaz(sys.argv[2], sys.argv[3])
