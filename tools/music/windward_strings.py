# "Windward Strings" v2: an original slow, flowing loop for Holmstead.
# Starts straight on the ocarina theme; ends on a dominant chord whose last
# melody notes lead back into the first, and the reverb tail is folded onto the
# start, so it loops with no seam.
import numpy as np, random, fluidsynth, sys
SR=44100; BPM=72; BEAT=60/BPM; BAR=3*BEAT
random.seed(11)
N={'C':0,'C#':1,'D':2,'D#':3,'E':4,'F':5,'F#':6,'G':7,'G#':8,'A':9,'Bb':10,'B':11}
def m(s): return 12*(int(s[-1])+1)+N[s[:-1]]
SCALE=[2,4,6,7,9,11,1]  # D major
def third_up(n):  # diatonic third above, in D major (Bb treated as G minor colour)
    pc=n%12
    if pc==10: return n+4  # Bb -> D
    i=SCALE.index(pc); up=SCALE[(i+2)%7]; d=(up-pc)%12; return n+d
CH={
 'D':  ('D3','A2',['A3','D4','F#4','A4']),
 'Bm': ('B2','F#2',['F#3','B3','D4','F#4']),
 'G':  ('G2','D3',['D3','G3','B3','D4']),
 'A':  ('A2','E2',['E3','A3','C#4','E4']),
 'A7': ('A2','E2',['E3','G3','C#4','E4']),
 'F#m':('F#2','C#3',['C#3','F#3','A3','C#4']),
 'Em': ('E2','B2',['B2','E3','G3','B3']),
 'Gm': ('G2','D3',['D3','G3','Bb3','D4']),
}
A =['D','Bm','G','A','D','F#m','G','A']
A2=['D','Bm','Em','A','G','Gm','D','A']
B =['Bm','G','D','A','Bm','G','Em','A7']
A3=['D','Bm','G','A','G','Gm','D','A7']
bars=A+A2+B+A3
MA=[[('A4',1),('D5',1),('E5',1)],[('F#5',2),('E5',.5),('D5',.5)],[('B4',1.5),('D5',.5),('G5',1)],[('E5',3)],
    [('A4',1),('D5',1),('F#5',1)],[('A5',2),('G5',.5),('F#5',.5)],[('E5',1),('D5',1),('B4',1)],[('C#5',1.5),('B4',.5),('A4',1)]]
MA2=[[('A4',1),('D5',1),('E5',1)],[('F#5',1.5),('A5',.5),('F#5',1)],[('G5',1.5),('F#5',.5),('E5',1)],[('C#5',2),('A4',1)],
     [('B4',1),('D5',1),('G5',1)],[('Bb5',2),('A5',.5),('G5',.5)],[('F#5',1.5),('E5',.5),('D5',1)],[('E5',3)]]
MB=[[('F#4',1),('B4',1),('D5',1)],[('D5',2),('C#5',.5),('B4',.5)],[('A4',2),('F#4',1)],[('E4',1.5),('F#4',.5),('A4',1)],
    [('B4',1),('D5',1),('F#5',1)],[('G5',2),('F#5',.5),('E5',.5)],[('E5',1),('G5',1),('B5',1)],[('A5',2),('G5',1)]]
MA3=[[('A4',1),('D5',1),('E5',1)],[('F#5',2),('E5',.5),('D5',.5)],[('B4',1.5),('D5',.5),('G5',1)],[('E5',3)],
     [('B4',1),('D5',1),('G5',1)],[('Bb5',2),('A5',.5),('G5',.5)],[('F#5',1.5),('E5',.5),('D5',1)],[('C#5',1.5),('B4',.5),('A4',1)]]
ev=[]
LUTE=[]
def note(t,ch,n,v,dur):
    v=max(1,min(127,int(v)))
    if ch in (0,1): LUTE.append((t,ch,n,v,dur)); return
    ev.append((t,'on',ch,n,v)); ev.append((t+dur,'off',ch,n,0))
GUIT,GUIT2,OCA,FLUTE,VLN,STR,BASS,HARP,OCA2=0,1,2,3,4,5,6,7,8
progs={GUIT:24,GUIT2:24,OCA:79,FLUTE:73,VLN:40,STR:49,BASS:42,HARP:46,OCA2:79}
vol={GUIT:120,GUIT2:84,OCA:84,FLUTE:80,VLN:92,STR:72,BASS:76,HARP:76,OCA2:60}
pan={GUIT:44,GUIT2:84,OCA:66,FLUTE:78,VLN:82,STR:64,BASS:60,HARP:36,OCA2:50}
rev={GUIT:55,GUIT2:70,OCA:85,FLUTE:90,VLN:100,STR:115,BASS:45,HARP:100,OCA2:105}
for ch in progs:
    for cc,v in ((7,vol[ch]),(10,pan[ch]),(91,rev[ch]),(93,20 if ch not in (GUIT2,) else 45)): ev.append((0,'cc',ch,cc,v))
def hum(t,s=0.010): return t+random.uniform(-s,s)
sec=lambda i: ['A','A2','B','A3'][i//8]
# ---- guitar: fingerpicked, notes ring into the next bar, alternating bass,
# a soft roll on phrase starts, and a phrase-long swell in loudness
for i,c in enumerate(bars):
    t0=i*BAR; root,alt,tn=CH[c]; s=sec(i); ph=(i%2)
    swell=6*np.sin(np.pi*((i%4)+0.5)/4)
    base=66 if s!='B' else 60
    if i%8==0 or i%8==4:  # rolled chord at phrase starts
        for k,n in enumerate([m(root)]+[m(x) for x in tn]): note(t0+k*0.028,GUIT,n,base+8-k*2,BAR*1.15)
        seq=[None,(1,'t2'),(2,'t3'),(3,'alt'),(4,'t3'),(5,'t2')]
    else:
        seq=[(0,'root'),(1,'t1'),(2,'t3' if ph else 't2'),(3,'alt' if s!='A' or ph else 't2'),(4,'t3'),(5,'t2' if ph else 't1')]
    for item in seq:
        if not item: continue
        k,what=item
        n={'root':m(root),'alt':m(alt),'t1':m(tn[1]),'t2':m(tn[2]),'t3':m(tn[3])}[what]
        acc=8 if k==0 else (5 if k==3 else 0)
        v=base+acc+swell+random.randint(-4,4)
        dur=(BAR-k*BEAT/2)+0.35 if k in (0,3) else BEAT*1.7
        note(hum(t0+k*BEAT/2),GUIT,n,v,dur)
        # double-tracked guitar: a second take, softer, panned the other way
        note(hum(t0+k*BEAT/2+0.014,0.014),GUIT2,n+(12 if k in (2,4) and n<62 else 0),v-14,dur)
# ---- low strings and bass under everything; fuller pad from A2 on
for i,c in enumerate(bars):
    t0=i*BAR; root,alt,tn=CH[c]; s=sec(i)
    pv={'A':30,'A2':38,'B':46,'A3':50}[s]
    for x in tn[1:]: note(t0+0.03,STR,m(x)+12 if m(x)<57 else m(x),pv,BAR*1.04)
    if s!='A' or i%2==0: note(t0,BASS,m(root),{'A':38,'A2':44,'B':50,'A3':52}[s],BAR*0.98)
# expression swells
for k in range(len(bars)*4):
    tt=k*BAR/4; i=k//4
    ev.append((tt,'cc',STR,11,int(78+36*np.sin(np.pi*((i%8)+(k%4)/4)/8))))
# ---- melodies
def play(line,b0,ch,vel,harm=None,hch=None,hvel=0,octave=0):
    for j,barnotes in enumerate(line):
        t=(b0+j)*BAR
        for (nn,beats) in barnotes:
            d=beats*BEAT; n=m(nn)+octave
            v=vel+(6 if beats>=1.5 else 0)+random.randint(-3,3)
            note(hum(t,0.006),ch,n,v,d*0.96)
            if harm: note(hum(t,0.006),hch,harm(n),hvel+random.randint(-3,3),d*0.94)
            t+=d
play(MA,0,OCA,78)
play(MA2,8,FLUTE,80,harm=lambda n: third_up(n)-12 if third_up(n)-12>=m('F#4') else third_up(n),hch=OCA2,hvel=56)
play(MB,16,VLN,82)
play(MA3,24,OCA,84,harm=third_up,hch=FLUTE,hvel=60)
# ocarina answers: short echoes at the ends of phrases (A and B)
for b,nn in ((3,'B5'),(7,'E5'),(17,'F#5'),(19,'C#6'),(21,'D6'),(23,'B5')):
    t=b*BAR+2*BEAT
    note(t,OCA2,m(nn),54,BEAT*0.45); note(t+BEAT*0.5,OCA2,m(nn)-2 if nn[0]!='E' else m(nn)-1,50,BEAT*0.45)
# harp shimmer leading into each section (incl. into the loop start)
for b in (7,15,23,31):
    root,alt,tn=CH[bars[b]]
    arp=[m(x)+12 for x in tn]+[m(x)+24 for x in tn]
    for k,n in enumerate(arp): note(b*BAR+BEAT*1.1+k*0.1,HARP,n,36+k*4,1.6)
ev.sort(key=lambda e:(e[0],0 if e[1]=='cc' else 1 if e[1]=='off' else 2))
total=len(bars)*BAR; tail=5.0
fs=fluidsynth.Synth(samplerate=float(SR),gain=0.45)
sfid=fs.sfload(sys.argv[1])
for ch,p in progs.items(): fs.program_select(ch,sfid,0,p)
try:
    fs.set_reverb(roomsize=0.78,damping=0.32,width=1.0,level=0.65)
    fs.set_chorus(nr=3,level=1.4,speed=0.25,depth=9.0,type=0)
except Exception as e: print('fx',e)
out=[]; cur=0
def render(upto):
    global cur
    n=int(upto*SR)-cur
    if n>0: out.append(np.array(fs.get_samples(n),dtype=np.int16).reshape(-1,2)); cur+=n
for (t,k,ch,a,b) in ev:
    render(max(t,0))
    if k=='on': fs.noteon(ch,a,b)
    elif k=='off': fs.noteoff(ch,a)
    else: fs.cc(ch,a,b)
render(total+tail)
x=np.concatenate(out).astype(np.float32)/32768
sys.path.insert(0, __import__('os').path.dirname(__file__)); import lute
rng=np.random.default_rng(5)
lb=np.zeros((len(x),2))
for (t,ch,n,v,dur) in LUTE:
    # a lute sits an octave-ish higher and brighter than a guitar: lift the low bass a little less
    p=lute.pluck(n+12 if n<50 else n,v,dur,rng)
    i0=int(max(t,0)*SR); i1=min(len(lb),i0+len(p)); p=p[:i1-i0]
    pan=0.35 if ch==0 else 0.68; gain=1.0 if ch==0 else 0.55
    lb[i0:i1,0]+=p*gain*np.cos(pan*np.pi/2); lb[i0:i1,1]+=p*gain*np.sin(pan*np.pi/2)
lb[:,0]=lute.body(lb[:,0]); lb[:,1]=lute.body(lb[:,1])
lb=lute.reverb(lb)
rest=np.sqrt((x**2).mean())
lb*=rest*float(sys.argv[3])/np.sqrt((lb**2).mean())
x=x+lb.astype(np.float32)
L=int(round(total*SR)); loop=x[:L].copy(); t=x[L:]
loop[:len(t)]+=t
loop/=np.max(np.abs(loop))*1.1
np.save(sys.argv[2],loop); print('seconds',L/SR)
