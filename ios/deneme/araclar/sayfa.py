import sys
from PIL import Image
ad,*f=sys.argv[1:]
ims=[Image.open(f'ekran/{x}.jpg').convert('RGB') for x in f]
c=Image.new('RGB',(sum(i.width for i in ims)+20*(len(ims)-1),max(i.height for i in ims)),'white'); x=0
for i in ims: c.paste(i,(x,0)); x+=i.width+20
c.save(f'ekran/_{ad}.png')
