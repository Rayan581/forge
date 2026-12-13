import sys, numpy as np
from PIL import Image, ImageDraw, ImageFont
from psd_tools import PSDImage
SRC='/mnt/project-files/final1_presentation/poster/FORGE_FYP_Poster_Pixel_v6.psd'
OUT=sys.argv[1]
F='/usr/share/fonts/opentype/inter/'
FONTS={'PixelifySans-Regular':F+'Inter-Regular.otf','PixelifySans-Medium':F+'Inter-SemiBold.otf',
       'PixelifySans-Bold':F+'Inter-Bold.otf','Silkscreen-Bold':F+'InterDisplay-ExtraBold.otf'}
BLUE=(185,229,236); WHITE=(255,255,255); COCOA=(61,35,30)
SCALE=0.88   # Inter is larger per pt than the pixel fonts
psd=PSDImage.open(SRC); W,H=psd.size
class CL(list):
    def _c(self,t):
        g,n,im=t; b=im.getbbox()
        return (g,n,(im.crop(b),b) if b else (None,None))
    def append(self,t): super().append(self._c(t))
    def insert(self,i,t): super().insert(i,self._c(t))
layers=CL()
def blank(): return Image.new('RGBA',(W,H),(0,0,0,0))
def font(path,size): return ImageFont.truetype(path,int(round(size)))

def recolor_blue(im):
    a=np.array(im); m=(a[...,0]==185)&(a[...,1]==229)&(a[...,2]==236)
    a[m,:3]=WHITE; return Image.fromarray(a)

def draw_text(lines, fpath, size, color, x, base, lead, tracking=0, align='left', maxw=None):
    """x,base = origin of first baseline (Photoshop transform). Returns RGBA layer."""
    size=size*SCALE
    f=font(fpath,size)
    def w_of(t,f,tr): return sum(f.getlength(c) for c in t)+tr*max(len(t)-1,0) if tr else f.getlength(t)
    tr=tracking*size
    if maxw:
        while max(w_of(t,f,tr) for t in lines)>maxw and size>20:
            size*=0.97; f=font(fpath,size); tr=tracking*size
    im=blank(); d=ImageDraw.Draw(im)
    for i,t in enumerate(lines):
        y=base+i*lead; tw=w_of(t,f,tr)
        xx = x - tw/2 if align=='center' else (x - tw if align=='right' else x)
        if tr:
            for c in t:
                d.text((xx,y),c,font=f,fill=color,anchor='ls'); xx+=f.getlength(c)+tr
        else:
            d.text((xx,y),t,font=f,fill=color,anchor='ls')
    return im, size

SKIP_PIX=('FORGE wordmark','Marker highlight','Result 1 text','Result 2 text','Result 3 text')
desc3={}
for top in psd:
    for l in ([top] if not top.is_group() else list(top.descendants())):
        if l.is_group() or not l.visible: continue
        n=l.name
        if n=='Background pool blue':
            layers.append((top.name,'Background (white)',Image.new('RGBA',(W,H),WHITE+(255,)))); continue
        if l.kind=='pixel':
            if n.startswith(SKIP_PIX): continue
            im=l.topil().convert('RGBA'); im=recolor_blue(im)
            if n.startswith('Dungeon floor plan texture'):
                a=np.array(im); a[...,3]=(a[...,3]*0.06).astype(np.uint8); im=Image.fromarray(a)  # very faint on white
            full=blank(); full.paste(im,(l.left,l.top),im)
            layers.append((top.name,n,full)); continue
        if l.kind!='type': continue
        if n.startswith('Descriptor line 3'):
            desc3[n]=l; continue
        ed=l.engine_dict; ss=ed['StyleRun']['RunArray'][0]['StyleSheet']['StyleSheetData']
        fname=l.resource_dict['FontSet'][ss.get('Font',0)]['Name']
        size=float(ss['FontSize']); lead=float(ss.get('Leading',size*1.2))
        col=tuple(int(round(float(v)*255)) for v in ss['FillColor']['Values'][1:])
        if col==BLUE: col=WHITE
        j=ed['ParagraphRun']['RunArray'][0]['ParagraphSheet']['Properties'].get('Justification',0)
        align={0:'left',1:'right',2:'center'}[j]
        x,base=l.transform[4],l.transform[5]
        lines=l.text.split('\r')
        tracking=0.12 if fname=='Silkscreen-Bold' else 0
        maxw=(l.bbox[2]-l.bbox[0])+40
        if n=='Title': fpath=F+'InterDisplay-ExtraBold.otf'
        else: fpath=FONTS[fname]
        im,_=draw_text(lines,fpath,size,col,x,base,lead,tracking,align,maxw=None if align!='left' else maxw*1.05)
        layers.append((top.name,n,im))
        if n=='Loop label':
            bb=layers[-1][2][1]; ln=blank(); ImageDraw.Draw(ln).rectangle([bb[2]+30,2990,2620,2999],fill=COCOA+(255,))
            layers.append((top.name,'Loop arrow 2c (cocoa, joins label)',ln))
        # Results 1-3 (were rasterised in v6): add after Result 4 to keep same styling
        if n=='Result 4 label':
            R=[('0.288 ms',['policy','inference'],348),('4,000',['layouts all','solvable'],1107),('0.112',['Judge MAE,','unseen players'],1866)]
            for i,(fig,lab,rx) in enumerate(R,1):
                im,_=draw_text([fig],FONTS['PixelifySans-Bold'],100,COCOA,rx,1732,120)
                layers.append((top.name,f'Result {i} figure',im))
                im,_=draw_text(lab,FONTS['PixelifySans-Regular'],86,COCOA,rx,1828,98.9,maxw=600)
                layers.append((top.name,f'Result {i} label',im))
        if n=='University line 3':
            # FORGE wordmark in the new font, same box (540..1700, 370..650)
            f=font(F+'InterDisplay-Black.otf',300)
            w=f.getlength('FORGE'); bb=f.getbbox('FORGE',anchor='ls')
            s=300*1160/w; capH=-(bb[1])*s/300
            s=min(s, 300*280/(-bb[1]))
            f=font(F+'InterDisplay-Black.otf',s); bb=f.getbbox('FORGE',anchor='ls')
            im=blank(); d=ImageDraw.Draw(im)
            d.text((540-bb[0],650),'FORGE',font=f,fill=COCOA,anchor='ls')
            layers.append((top.name,'FORGE wordmark (Inter Display Black)',im))

# Descriptor line 3: keyword highlights laid out to fit the new font
fr=font(FONTS['PixelifySans-Regular'],86*SCALE)
x=205; base=1459; im=blank(); hl=blank(); d=ImageDraw.Draw(im); dh=ImageDraw.Draw(hl)
sp=fr.getlength(' ')
def put(t): 
    global x; d.text((x,base),t,font=fr,fill=COCOA,anchor='ls'); x+=fr.getlength(t)
def mark(t):
    global x; w=fr.getlength(t); dh.rectangle([x-18,base-66,x+w+18,base+22],fill=(255,211,61,255)); put(t); x+=18
mark('reinforcement learning'); x+=sp-18; put('on'); x+=sp+18; mark('player telemetry'); x-=14; put('.')
# insert highlights before text in Header group
idx=max(i for i,L in enumerate(layers) if L[0]=='Header')
layers.insert(idx+1,('Header','Marker highlights',hl)); layers.insert(idx+2,('Header','Descriptor line 3',im))

comp=Image.new('RGBA',(W,H),WHITE+(255,))
for g,n,(im,b) in layers:
    if b: comp.alpha_composite(im,(b[0],b[1]))
comp.convert('RGB').save(OUT+'.png')
# layered PSD
out=PSDImage.new('RGB',(W,H))
groups={}
for g,n,(crop,bbox) in layers:
    if not bbox: continue
    if g not in groups: groups[g]=out.create_group(name=g) if hasattr(out,'create_group') else out
    lay=out.create_pixel_layer(crop.convert('RGBA'),name=n,top=bbox[1],left=bbox[0])
    try:
        out.remove(lay) if lay in list(out) else None
        groups[g].append(lay)
    except Exception as e: print('grp',e)
out.save(OUT+'.psd')
print('ok',len(layers))
