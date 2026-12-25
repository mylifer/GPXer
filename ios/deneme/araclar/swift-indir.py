"""Swift derleyicisini Docker katmanından indirir (swift.org ağda kapalıysa).
Kullanım: python3 -I swift-indir.py swift.tgz && mkdir swift-tc && tar -xzf swift.tgz -C swift-tc --no-same-owner"""
import json,urllib.request,subprocess,os,sys
reg='https://registry-1.docker.io/v2/library/swift/'
tok=json.load(urllib.request.urlopen('https://auth.docker.io/token?service=registry.docker.io&scope=repository:library/swift:pull'))['token']
def get(p,acc):
    r=urllib.request.Request(reg+p,headers={'Authorization':'Bearer '+tok,'Accept':acc}); return urllib.request.urlopen(r)
idx=json.load(get('manifests/6.1-noble','application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json'))
d=[m for m in idx['manifests'] if m['platform']['architecture']=='amd64' and m['platform']['os']=='linux'][0]['digest']
m=json.load(get('manifests/'+d,'application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json'))
for l in m['layers']: print(l['digest'],l['size'])
import hashlib
l=m['layers'][2]; h=hashlib.sha256()
with get('blobs/'+l['digest'],'*/*') as r, open(sys.argv[1],'wb') as f:
    while True:
        b=r.read(1<<20)
        if not b: break
        h.update(b); f.write(b)
assert 'sha256:'+h.hexdigest()==l['digest']; print('ok')
