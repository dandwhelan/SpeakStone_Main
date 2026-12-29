# Writes scenes.js: the edit list for each video, plus voice envelopes for the waveforms.
import json,os,subprocess,numpy as np
SP=os.path.dirname(os.path.abspath(__file__))+'/'
CL=dict(kodo='voices/769_description_c1.ogg',hunt='voices/768_description_c2.ogg',elowen='voices/elowen.mp3',grumbar='voices/grumbar.mp3',book='voices/book.mp3',stone='voices/stone.mp3')
def pcm(f,sr=48000): return np.frombuffer(subprocess.run(['ffmpeg','-v','error','-i',SP+f,'-ac','1','-ar',str(sr),'-f','f32le','-'],capture_output=True).stdout,np.float32)
def env(f):
    x=pcm(f);n=1600;m=len(x)//n;e=np.sqrt((x[:m*n].reshape(m,n)**2).mean(1));return [round(float(v),3) for v in np.clip(e/np.percentile(e,97),0,1)]
kodo=dict(type='bar',clip='kodo',img='bar_kodo',vin=6.42,vend=13.84,off=0,len=17.2,prog=[181,218,894,923,28],phr=[
 dict(t=6.4,text='If you are skilled in leatherworking',boxes=[[470,107,458,31]]),
 dict(t=8.04,text='and wish the knowledge',boxes=[[931,107,122,31],[178,138,200,31]]),
 dict(t=9.24,text='to make a Kodo Hide Bag,',boxes=[[383,138,348,31]]),
 dict(t=11.46,text='then bring me supplies',boxes=[[736,138,306,31]]),
 dict(t=12.33,text='for my trade.',boxes=[[178,169,175,30]])])
hunt=dict(type='bar',clip='hunt',img='bar_hunt',vin=6.5,vend=11.45,off=9.52,len=20.9,prog=[172,227,896,917,30],phr=[
 dict(t=6.4,text='If you hunt beasts',boxes=[[168,136,240,31]]),
 dict(t=7.2,text='and bring me their skins,',boxes=[[412,136,328,31]]),
 dict(t=9.25,text='then I will fashion',boxes=[[743,136,236,31]]),
 dict(t=10.02,text='something for you.',boxes=[[168,167,256,31]])])
def words(txt,times): return list(map(list,zip(txt.split('|'),times)))
EL=words('You|came.|My|brother|went|into|the|marsh|three|nights|ago,|*(voice breaking)|and|the|lantern|he|carried|came|back|without|him.',
 [0,.16,2.1,2.25,2.5,2.76,3.4,3.52,3.72,4.18,4.58,5.03,5.73,5.86,5.96,6.24,6.52,6.82,7.08,7.42,7.64])
GR=words('Ha!|A|fresh|face.|The|ridge|is|crawling|with|bandits…',[.1,1.4,1.54,1.76,2.62,2.94,3.12,3.3,3.6,3.84])
BK=words('If|you|find|this,|tell|my|sister|I|was|not|afraid.',[6.54,6.7,6.84,7.06,7.56,7.68,7.84,8.1,8.34,8.46,8.62])
el=dict(type='card',clip='elowen',vat=.7,vin=0,vend=8.1,dur=9.1,name='Elowen',title='Lost in the Mire',words=EL)
gr=dict(type='card',clip='grumbar',vat=.5,vin=0,vend=4.55,dur=5.3,name='Grumbar',title='Smoke on the Ridge',words=GR)
bk=dict(type='card',clip='book',vat=.6,vin=6.5,vend=9.5,dur=4.1,name='Worn Journal',title='The Last Entry',words=BK)
modes=dict(type='shot',img='modes',dur=5.4,head='Customise the<br><b>look and feel</b>',items=[
 dict(t=1.0,box=[69,208,426,89],text='Full narration'),dict(t=1.8,box=[69,307,426,89],text='Blizzard voices first'),
 dict(t=2.6,box=[69,457,644,38],text='Speech bar or subtitles'),dict(t=3.4,box=[69,556,536,39],text='Portrait or moving 3D head')])
ctrl=dict(type='shot',img='controller',dur=5.0,head='New controller<br><b>and sofa support</b>',items=[
 dict(t=1.0,box=[64,210,560,45],text='Xbox and PlayStation'),dict(t=1.9,box=[64,324,576,31],text='Big text for the TV'),dict(t=2.8,box=[64,452,524,31],text='Rumble when a quest queues')])
fonts=dict(type='shot',img='fonts',dur=5.2,head='Dyslexia-friendly<br><b>fonts</b>',items=[
 dict(t=1.0,box=[49,144,503,32],text='Three themes'),dict(t=1.9,box=[49,335,118,23],text='Customise all colours'),dict(t=2.8,box=[241,366,311,142],text='Four easy-reading fonts')])
guide=dict(type='shot',img='guide',dur=5.0,head='Listen in game<br><b>on the Guide</b>',items=[
 dict(t=1.0,box=[38,73,276,28],text='All gossip, books, quests'),dict(t=1.9,box=[38,114,420,28],text='Search by name'),dict(t=2.7,box=[319,73,182,28],text='Favourites and recent')])
scribe=dict(type='shot',img='scribe',dur=5.4,head='Upload missing<br><b>dialogue</b>',items=[
 dict(t=1.0,box=[50,143,205,22],text='Export it in game'),dict(t=1.8,box=[50,187,125,22],text='Paste it on the website'),dict(t=2.7,box=[48,58,330,34],text='It ships in a voice pack update')])
lend=dict(type='shot',img='lend',w=780,dur=5.6,head='Lend<br><b>your voice</b>',items=[
 dict(t=1.0,box=[62,173,370,62],text='Sign in with your email'),dict(t=1.9,box=[62,254,370,65],text='Record a couple of minutes'),dict(t=2.8,box=[62,333,370,66],text='A person listens to it')])
stats=dict(type='stats',dur=3.8,head='And it keeps growing',nums=[[139,'k+','voice lines'],[520,'+','hours of speech']])
end=dict(type='end',dur=5.5,clip='stone',vat=.9,vin=0,vend=1.6,sub='Voiced quests, greetings and books for World of Warcraft')
def bar(b,head,sub,vat,subt,tail=.7): 
    d={**b,'head':head,'sub':sub,'vat':vat,'subt':subt};d['dur']=round(vat+b['vend']-b['vin']+tail,2);return d
H=dict
V={
'trailer':H(w=1920,h=1080,scenes=[
  H(type='hook',dur=4.2,lines=[[0,'Every quest tells <b>a story</b>'],[2.0,'What if you could <b>hear it?</b>']]),
  bar(kodo,'Read-along <b>text highlighting</b>','Quests, greetings and books, read aloud',1.0,2.4),
  {**el,'head':'Lines <b>with feeling</b>'},{**gr,'head':'Each character, <b>their own voice</b>'},
  bar(hunt,'Walk-away <b>NPC speech</b>','Speak to another NPC to queue playback',1.0,2.6),
  modes,ctrl,fonts,guide,stats,end]),
'vertical':H(w=1080,h=1920,scenes=[
  H(type='hook',dur=2.6,lines=[[0,'You skip the<br><b>quest text</b>'],[1.4,'Now <b>hear it</b>']]),
  bar(kodo,'Quests, <b>read aloud</b>','Words light up as they are spoken',.7,2.2),
  {**el,'head':'Lines <b>with feeling</b>'},
  {**modes,'dur':4.6},ctrl,{**end,'dur':5}]),
'reading':H(w=1080,h=1920,scenes=[
  H(type='hook',dur=2.6,lines=[[0,'Walls of text<br>are <b>hard work</b>'],[1.4,'So <b>listen</b><br>instead']]),
  bar(hunt,'Follow <b>every word</b>','Read along at the speed of the voice',.7,2.0),
  fonts,{**bk,'head':'Even the <b>books</b> talk'},{**end,'dur':5}]),
'community':H(w=1080,h=1920,scenes=[
  H(type='hook',dur=2.4,lines=[[0,'Be part<br><b>of the game!</b>']]),
  {**gr,'head':'Give the NPCs <b>their voices</b>'},scribe,lend,{**end,'dur':5}])}
if __name__=='__main__':
    open(SP+'scenes.js','w').write('const ENV='+json.dumps({k:env(f) for k,f in CL.items()})+';\nconst VIDEOS='+json.dumps(V)+';')
    for k,v in V.items(): print(k,round(sum(s['dur'] for s in v['scenes']),1))
