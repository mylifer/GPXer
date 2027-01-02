#!/bin/sh
# Uygulamanın yükü: her durumda 30 saniyelik işlemci payı. Yeni derleme, verilen
# eski iPhone işlerinin derlemeleriyle aynı benzeticide karşılaştırılır (saklanıyorlarsa).
# Kullanım (GitHub işinde, hazirla.sh'den sonra): yuk.sh [eski iş numarası…]
cd "$GITHUB_WORKSPACE"
sinirli() { perl -e 'alarm shift; exec @ARGV' "$@"; }
sn() { ps -o time= -p "$1" 2>/dev/null | awk -F: '{s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s}'; }
# simctl yavaş makinede kapatmayı kaçırabiliyor: süreç de öldürülür, yoksa önceki durum ölçülür.
kapat() { sinirli 30 xcrun simctl terminate "$UDID" $ID 2>/dev/null; pkill -9 -x GPXerTracker 2>/dev/null; sleep 2; }
mb() { sinirli 60 sudo -n footprint "$1" 2>/dev/null | grep -m1 -i "footprint:" | sed 's/.*ootprint: *//; s/ (.*//'; }

dokum() { # Belleğin kalemleri, yığındaki en büyük türler ve ayakta kalan haritalar.
  echo "DOKUM $1"
  sinirli 90 sudo -n footprint "$PID" 2>/dev/null | sed -n 5,20p | cut -c1-110 | sed 's/^/  /'
  sinirli 120 sudo -n heap -s "$PID" > yigin.txt 2>/dev/null
  grep -m1 "All zones" yigin.txt | cut -c1-160
  grep -A28 "COUNT *BYTES" yigin.txt | cut -c1-130 | sed 's/^/  > /'
  grep -E "MKMapView|Canvas|VKMapView|MKBasicMapView" yigin.txt | head -5 | cut -c1-130 | sed 's/^/  harita: /'
}

bellek() { # ad, açılış seçenekleri…
  AD=$1; shift
  kapat
  PID=$(sinirli 90 xcrun simctl launch "$UDID" $ID -autostart YES -AppleLanguages "(tr)" -AppleLocale tr_TR "$@" | awk '{print $2}')
  [ -n "$PID" ] || { echo "BELLEK $S $AD açılmadı"; return; }
  sleep "${SURE:-30}"; ONDE=$(mb "$PID")
  [ -n "$DOKUM" ] && dokum "$AD önde"
  sinirli 60 xcrun simctl launch "$UDID" com.apple.Preferences > /dev/null; sleep 12
  echo "BELLEK $S $AD önde $ONDE, arkada $(mb "$PID")"
  [ -n "$DOKUM" ] && dokum "$AD arkada"
}

olc() { # ad, açılıştan sonra bekleme, açılış seçenekleri…
  AD=$1; BEKLE=$2; shift 2
  kapat
  PID=$(sinirli 90 xcrun simctl launch "$UDID" $ID -autostart YES -AppleLanguages "(tr)" -AppleLocale tr_TR "$@" | awk '{print $2}')
  [ -n "$PID" ] || { echo "YUK $S $AD açılmadı"; return; }
  sleep "$BEKLE"
  [ "$AD" = arkada ] && { sinirli 60 xcrun simctl launch "$UDID" com.apple.Preferences > /dev/null; sleep 10; }
  A=$(sn "$PID"); T=$(python3 -c "import time; print(time.time())")
  sleep 30
  B=$(sn "$PID"); PAY=$(python3 -c "import sys, time; a, b, t = sys.argv[1:]; print('%.1f' % ((float(b) - float(a)) / (time.time() - float(t)) * 100) if a and b else 'kapandı')" "$A" "$B" "$T")
  echo "YUK $S $AD %$PAY (açılıştan beri $B sn) $(sinirli 60 sudo -n footprint "$PID" 2>/dev/null | grep -m1 -i "footprint:")"
  # Belleğin en büyük kalemleri.
  case "$AD" in yolda | duruyor | arkada) sinirli 90 sudo -n footprint "$PID" 2>/dev/null | sed -n 5,20p | cut -c1-120 ;; esac
  # Yük varsa ana iş parçacığının neyle uğraştığı.
  case "$PAY" in kapandı | [0-9].*) ;; *)
    rm -f ornek.txt
    sinirli 90 sudo -n sample "$PID" 5 -mayDie -file "$PWD/ornek.txt" 2>&1 | tail -3 | cut -c1-200
    sudo -n chmod a+r ornek.txt 2>/dev/null
    grep -A45 "Sort by top of stack" ornek.txt | cut -c1-150 | sed "s/^/  /"
    grep -E "GPXerTracker\)" ornek.txt | sed 's/^[ +!:|]*//' | sort -rn | awk '!v[$2]++' | head -25 | cut -c1-190 | sed "s/^/  > /" ;;
  esac
}

# Uzun GPX dosyası okunurken bellek ve süre; "denemeler: yuk okuma" yalnızca bunu ölçer (benzetici gerekmez).
if [ -n "$YALNIZ_BELLEK$YALNIZ_OKUMA" ]; then
  swiftc -O -swift-version 5 -module-name TrackerCore -parse-as-library ios/deneme/araclar/okuma-olcu.swift ios/TrackerCore/Sources/TrackerCore/*.swift -o okuma-olcu 2>&1 | grep "error:" | head -5
  for N in 200000 600000; do
    ./okuma-olcu yaz $N uzun.gpx
    for K in 1 2 3; do sinirli 120 ./okuma-olcu oku uzun.gpx eski; sinirli 120 ./okuma-olcu oku uzun.gpx; done
  done
  [ -z "$YALNIZ_OKUMA" ] || exit 0
fi

mkdir -p yeni && tar -xzf uygulama.tgz -C yeni
for S in "$@" yeni; do
  if [ "$S" != yeni ]; then
    mkdir -p "$S" && gh run download "$S" -R "$GITHUB_REPOSITORY" -n uygulama -D "$S" && tar -xzf "$S/uygulama.tgz" -C "$S" || { echo "YUK $S derlemesi artık yok"; continue; }
  fi
  kapat
  sinirli 180 xcrun simctl install "$UDID" "$S/GPXerTracker.app"
  sinirli 30 xcrun simctl privacy "$UDID" grant location-always $ID
  DATA=$(xcrun simctl get_app_container "$UDID" $ID data)
  python3 ios/deneme/sahte-gun.py "$DATA/Documents"
  mkdir -p "$DATA/Library/Application Support"
  python3 ios/deneme/sahte-arsiv.py "$DATA/Library/Application Support/arsiv.json" 2500
  xcrun simctl location "$UDID" set 41.0,29.0
  python3 ios/deneme/sahte-bugun.py "$DATA/Documents"
  # "denemeler: yuk bellek": yalnızca belleğin dökümü.
  if [ -n "$YALNIZ_BELLEK" ]; then
    DOKUM=1
    bellek bugun -sekme 0
    bellek gecmis -sekme 1
    bellek pasaport -sekme 3
    bellek yollar -sekme 2 -ac yollar
    python3 ios/deneme/sahte-arsiv.py "$DATA/Library/Application Support/arsiv.json" 1
    bellek bugun-arsivsiz -sekme 0
    continue
  fi
  bellek bugun -sekme 0 -buyuk YES
  bellek gecmis -sekme 1
  # Geçmiş'e yedi kez girip çıkar: `gecmis`ten belirgin büyük çıkmamalı.
  SURE=75 bellek gecis -sekme 1 -gez YES
  bellek yerler -sekme 2
  bellek pasaport -sekme 3 -buyuk YES
  bellek kesif -sekme 2 -ac kesif
  bellek sehirler -sekme 2 -ac sehirler
  bellek rekorlar -sekme 2 -ac rekorlar
  bellek bolge -sekme 2 -ac bolge
  olc isinma 30 -sekme 0
  python3 ios/deneme/sahte-bugun.py "$DATA/Documents"
  olc duruyor 30 -sekme 0
  xcrun simctl location "$UDID" start --speed=14 --interval=1 41.0,29.0 41.1,29.1 41.2,29.0 41.3,29.1
  olc yolda 45 -sekme 0
  olc yolda-kapali 45 -sekme 0 -kapali YES
  olc arkada 30 -sekme 0
  xcrun simctl location "$UDID" clear
done
