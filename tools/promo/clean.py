# Clean the caption overlays off the screenshots and split speech-bar text into plain/highlighted layers.
import cv2,numpy as np,os,shutil,glob
HERE=os.path.dirname(os.path.abspath(__file__))
R=HERE+'/../../docs/screenshots/'; O=HERE+'/assets/'; os.makedirs(O,exist_ok=True)
rd=lambda n:cv2.imread(R+n).astype(np.float32)
src=rd('04_dialogue_ui.png')[488:552,90:900]
hp=src-cv2.GaussianBlur(src,(0,0),9)
def patch(im,x0,y0,x1,y1):
    h,w=y1-y0,x1-x0
    reg=im[y0-6:y1+6,x0-6:x1+6].copy()
    b=cv2.blur(reg,(7,3)); lo=b.copy()
    inner=np.zeros(reg.shape[:2],bool); inner[6:-6,6:-6]=1
    ring=~inner; lo[inner]=np.median(b[ring],axis=0)
    for _ in range(1500):
        n=cv2.blur(lo,(5,5)); lo[inner]=n[inner]
    ty=int(np.ceil(h/hp.shape[0]))+1; tx=int(np.ceil(w/hp.shape[1]))+1
    row=np.concatenate([hp if i%2==0 else hp[:,::-1] for i in range(tx)],1)
    tex=np.concatenate([row if i%2==0 else row[::-1] for i in range(ty)],0)[:h,:w]
    im[y0:y1,x0:x1]=lo[6:-6,6:-6]+tex
def save(n,im,s=2):
    im=np.clip(im,0,255).astype(np.uint8)
    im=cv2.resize(im,None,fx=s,fy=s,interpolation=cv2.INTER_LANCZOS4)
    bl=cv2.GaussianBlur(im,(0,0),1.6); im=cv2.addWeighted(im,1.35,bl,-.35,0)
    cv2.imwrite(O+n+'.png',im)
for n,f,bs in [('controller','02_controller_and_tv.png',[(112,560,845,612)]),
  ('modes','03_choose_how_it_reads.png',[(198,634,815,682)]),
  ('play','04_dialogue_ui.png',[(200,558,805,602)]),
  ('guide','08_guide.png',[(560,312,1012,545)]),
  ('fonts','09_reading_fonts.png',[(226,590,706,668)])]:
    im=rd(f)
    for b in bs: patch(im,*b)
    save(n,im)
def bar(n,f,boxes,text,prog,timer,row_fix):
    im=rd(f)
    for b in boxes: patch(im,*b)
    if n=='bar_hunt':
        t=im[236:270,60:216].copy(); r=np.concatenate([t[:,::-1],t]*4,1)[:,:1087-216]; im[236:270,216:1087]=r
    patch(im,*prog); patch(im,*timer)
    x0,y0,x1,y1=text
    reg=im[y0:y1,x0:x1]
    g=reg[:,:,1]; bg=cv2.GaussianBlur(cv2.morphologyEx(reg,cv2.MORPH_CLOSE,np.ones((25,25))),(0,0),6)
    rmask=(reg[:,:,2]-reg[:,:,1]>75)
    ink=np.where(cv2.dilate(rmask.astype(np.uint8),np.ones((5,5)))>0,28.,34.)
    a=np.clip((bg[:,:,1]*.97-g)/(bg[:,:,1]*.97-ink),0,1)[...,None]
    for nm,c in (('',(12,26,48)),('_hot',(18,18,176))):
        old=np.where((cv2.dilate(rmask.astype(np.uint8),np.ones((5,5)))>0)[...,None],np.array((20,20,180),np.float32),np.array((14,34,58),np.float32))
        aa=np.where(a>.12,a,0); o=im.copy(); o[y0:y1,x0:x1]=reg+aa*(np.array(c,np.float32)-old); save(n+nm,o)
    # word boxes
    m=(a[...,0]>.35)
    rows=row_fix
    for (r0,r1) in rows:
        col=m[r0-y0:r1-y0].any(0); xs=np.where(col)[0]; 
        ws=[];s=xs[0];p=xs[0]
        for x in xs[1:]:
            if x-p>6: ws.append((int(s+x0),int(p+x0)));s=x
            p=x
        ws.append((int(s+x0),int(p+x0))); print(n,(r0,r1),len(ws),ws)
bar('bar_kodo','07_read_along.png',[(402,174,1032,206)],(176,107,1060,198),(178,212,1080,227),(918,24,1010,46),[(107,137),(138,168),(169,197)])
bar('bar_hunt','06_walk_away_keep_listening.png',[(765,58,1085,136)],(168,136,985,198),(168,222,1075,237),(912,27,1002,49),[(136,166),(168,197)])
im=rd('15_lend_your_voice.png'); im[22:70,424:862]=im[22:70,880:881]; save('lend',im[92:680,8:502])
im=rd('12_website.png'); save('hero',im[0:343,150:856]); save('scribe',im[660:882,96:506])
for f in glob.glob(HERE+'/fonts/*')+[HERE+'/icon.png',HERE+'/../../Fonts/Andika-Regular.ttf',HERE+'/../../Fonts/Lexend-Regular.ttf',HERE+'/../../Fonts/OpenDyslexic-Regular.otf']: shutil.copy(f,O)
