# "Windward Strings": an original slow, flowing piece for Holmstead.
# Nylon guitar arpeggios, ocarina / flute melody, soft strings, harp.
import numpy as np, random, fluidsynth, sys, json
SR=44100; BPM=72; BEAT=60/BPM; BAR=3*BEAT
random.seed(7)
N={'C':0,'C#':1,'Db':1,'D':2,'D#':3,'Eb':3,'E':4,'F':5,'F#':6,'Gb':6,'G':7,'G#':8,'Ab':8,'A':9,'A#':10,'Bb':10,'B':11}
def m(s):
    name=s[:-1]; o=int(s[-1]); return 12*(o+1)+N[name]
# chords: (bass, chord tones for arpeggio, low to high)
CH={
 'D':  ('D3',['A3','D4','F#4','A4']),
 'G/D':('D3',['B3','D4','G4','B4']),
 'Asus':('A2',['E3','A3','D4','E4']),
 'A':  ('A2',['E3','A3','C#4','E4']),
 'A7': ('A2',['E3','G3','C#4','E4']),
 'Bm': ('B2',['F#3','B3','D4','F#4']),
 'G':  ('G2',['D3','G3','B3','D4']),
 'F#m':('F#2',['C#3','F#3','A3','C#4']),
 'Em': ('E2',['B2','E3','G3','B3']),
 'Gm': ('G2',['D3','G3','Bb3','D4']),
}
intro=['D','G/D','D','Asus']
A=['D','Bm','G','A','D','F#m','G','A']
A2=['D','Bm','Em','A','G','Gm','D','A']
B=['Bm','G','D','A','Bm','G','Em','A7']
outro=['G','Gm','D','D']
bars=intro+A+A2+B+outro
mel={ # section start bar -> list of bars of (note, beats); None = rest
 'A':[[('A4',1),('D5',1),('E5',1)],[('F#5',2),('E5',.5),('D5',.5)],[('B4',1.5),('D5',.5),('G5',1)],[('E5',3)],
      [('A4',1),('D5',1),('F#5',1)],[('A5',2),('G5',.5),('F#5',.5)],[('E5',1),('D5',1),('B4',1)],[('C#5',1.5),('B4',.5),('A4',1)]],
 'A2':[[('A4',1),('D5',1),('E5',1)],[('F#5',1.5),('A5',.5),('F#5',1)],[('G5',1.5),('F#5',.5),('E5',1)],[('C#5',2),('A4',1)],
      [('B4',1),('D5',1),('G5',1)],[('Bb5',2),('A5',.5),('G5',.5)],[('F#5',1.5),('E5',.5),('D5',1)],[('E5',3)]],
 'B':[[('F#4',1),('B4',1),('D5',1)],[('D5',2),('C#5',.5),('B4',.5)],[('A4',2),('F#4',1)],[('E4',1.5),('F#4',.5),('A4',1)],
      [('B4',1),('D5',1),('F#5',1)],[('G5',2),('F#5',.5),('E5',.5)],[('E5',1),('G5',1),('B5',1)],[('A5',2),('G5',1)]],
 'O':[[('F#5',1.5),('E5',.5),('D5',1)],[('D5',1.5),('Bb4',.5),('G4',1)],[('A4',3)],[]],
}
ev=[]  # (time, kind, ch, a, b)
def note(t,ch,n,v,dur):
    ev.append((t,'on',ch,n,v)); ev.append((t+dur,'off',ch,n,0))
GUIT,MEL,STR,HARP,BASS,FLUTE,VLN=0,1,2,3,4,5,6
progs={GUIT:(0,24),MEL:(0,79),STR:(0,49),HARP:(0,46),BASS:(0,42),FLUTE:(0,73),VLN:(0,40)}
for ch,(bank,p) in progs.items(): ev.append((0,'prog',ch,p,0))
vol={GUIT:127,MEL:70,STR:70,HARP:80,BASS:72,FLUTE:76,VLN:96}
pan={GUIT:58,MEL:70,STR:64,HARP:40,BASS:60,FLUTE:76,VLN:80}
rev={GUIT:60,MEL:90,STR:110,HARP:100,BASS:50,FLUTE:95,VLN:100}
for ch in progs:
    ev.append((0,'cc',ch,7,vol[ch])); ev.append((0,'cc',ch,10,pan[ch])); ev.append((0,'cc',ch,91,rev[ch])); ev.append((0,'cc',ch,93,25))
def hum(t,s=0.012): return t+random.uniform(-s,s)
sec_of=lambda i: 'intro' if i<4 else 'A' if i<12 else 'A2' if i<20 else 'B' if i<28 else 'O'
for i,c in enumerate(bars):
    t0=i*BAR; bass,tones=CH[c]; sec=sec_of(i)
    # guitar: bass on 1, then flowing arpeggio in eighths: 5th, octave, 3rd, octave, 5th  (ring long)
    pat=[m(bass)]+[m(x) for x in (tones[0],tones[1],tones[2],tones[3],tones[2])]
    if i%2==1: pat=[m(bass)]+[m(x) for x in (tones[1],tones[2],tones[3],tones[2],tones[1])]
    for k,n in enumerate(pat):
        v=(80 if k==0 else 64+ (6 if k==3 else 0))+random.randint(-5,5)
        if sec=='intro' or sec=='O': v-=6
        note(hum(t0+k*BEAT/2),GUIT,n,v,BAR*0.95 if k==0 else BEAT*1.6)
    # soft strings pad in A2, B and outro
    if sec in ('A2','B','O'):
        sv=34 if sec!='B' else 42
        for x in tones[1:]: note(t0+0.02,STR,m(x)+12 if m(x)<55 else m(x),sv,BAR*1.02)
        note(t0,BASS,m(bass),48 if sec=='B' else 40,BAR*0.98)
    # harp shimmer at section starts
    if i in (3,11,19,27):
        arp=[m(x)+12 for x in tones]+[m(x)+24 for x in tones]
        for k,n in enumerate(arp): note(t0+BEAT+k*0.11,HARP,n,40+k*3,1.8)
# melodies
starts={'A':4,'A2':12,'B':20,'O':28}
inst={'A':MEL,'A2':FLUTE,'B':VLN,'O':MEL}
for sec,b0 in starts.items():
    for j,barnotes in enumerate(mel[sec]):
        t=(b0+j)*BAR
        for (nn,beats) in barnotes:
            d=beats*BEAT
            if nn: note(hum(t,0.008),inst[sec],m(nn),82 if beats>=1.5 else 72,d*0.97)
            t+=d
# ocarina echoes the violin's phrase ends in B
for j,(nn,off) in enumerate([('A5',2),('F#5',2),('D6',2),('C#6',2)]):
    b=20+j*2+1; note((b*BAR)+off*BEAT,MEL,m(nn),58,BEAT*0.95)
# expression swell for strings in B
for k in range(48):
    tt=20*BAR+k*(8*BAR/48); val=int(70+50*np.sin(np.pi*k/47)); ev.append((tt,'cc',STR,11,val))
ev.sort(key=lambda e:(e[0],0 if e[1] in('prog','cc') else 1 if e[1]=='off' else 2))
total=len(bars)*BAR; tail=4.0
fs=fluidsynth.Synth(samplerate=float(SR),gain=0.5)
sfid=fs.sfload(sys.argv[1])
for ch in progs: fs.program_select(ch,sfid,0,progs[ch][1])
try:
    fs.set_reverb(roomsize=0.75,damping=0.35,width=0.9,level=0.6)
    fs.set_chorus(nr=3,level=1.2,speed=0.3,depth=8.0,type=0)
except Exception as e: print('fx',e)
out=[]; cur=0
def render(upto):
    global cur
    n=int(upto*SR)-cur
    if n>0:
        s=fs.get_samples(n); out.append(np.array(s,dtype=np.int16).reshape(-1,2)); cur+=n
for (t,k,ch,a,b) in ev:
    render(max(t,0))
    if k=='on': fs.noteon(ch,a,b)
    elif k=='off': fs.noteoff(ch,a)
    elif k=='cc': fs.cc(ch,a,b)
    elif k=='prog': fs.program_change(ch,a)
render(total+tail)
x=np.concatenate(out).astype(np.float32)/32768
L=int(total*SR)
loop=x[:L].copy(); t=x[L:]
loop[:len(t)]+=t   # the ringing tail folds back onto the start: a gapless loop
loop/=np.max(np.abs(loop))*1.12
np.save(sys.argv[2],loop); print('seconds',L/SR)
