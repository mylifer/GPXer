# CIKTI=klasör ekranlar.sh RUN: iş bitince benzetici ekranlarını $CIKTI/ekran içine çıkarır (ortak resim: o klasörde sayfa.py AD ekran1 ekran2…)
S=${CIKTI:?CIKTI=boş bir geçici klasör verin}; R=repos/mylifer/GPXer/actions
for i in $(seq 1 260); do s=$(gh api $R/runs/$1 --jq .status); [ "$s" = completed ] && break; sleep 15; done
gh api $R/runs/$1/jobs --jq '.jobs[]|"\(.id) \(.name) \(.status) \(.conclusion)", (.steps[]|select(.conclusion=="failure")|"  x \(.name)")'
rm -rf $S/ekran; mkdir $S/ekran; cd $S; : > sim.log
for J in $(gh api $R/runs/$1/jobs --jq '.jobs[]|select(.name|test("benzetici|Derleme"))|.id'); do gh api $R/jobs/$J/logs 2>/dev/null | sed 's/^[^ ]* //' >> sim.log; done
grep -vE "^EKRAN" sim.log | grep -E "error:|Assertion|Traceback|exit code|cmp:" | cut -c1-220 | sort -u | head -40
python3 - <<'P'
import base64
for l in open('sim.log',errors='replace'):
    if l.startswith('EKRAN ') and len(l)>2000:
        _,n,b=l.split(' ',2); open(f'ekran/{n}.jpg','wb').write(base64.b64decode(b))
P
ls $S/ekran
