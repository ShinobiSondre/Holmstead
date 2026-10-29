"""Synthesizes soothing Celtic fantasy tunes: plucked harp, airy flute and a
soft drone, with reverb. Everything is generated here, so it's free to use."""
import sys, numpy as np
from scipy.signal import fftconvolve, butter, lfilter

SR = 44100
rng = np.random.default_rng(7)
NAMES = {'C':0,'D':2,'E':4,'F':5,'G':7,'A':9,'B':11}

def freq(n):
    name = n[:-1]; octv = int(n[-1])
    semi = NAMES[name[0]] + (1 if '#' in name else -1 if name.endswith('b') and len(name)>1 else 0)
    midi = 12*(octv+1) + semi
    return 440.0 * 2**((midi-69)/12)

def harp(f, dur, vel=1.0):
    n = int(SR*min(dur+2.5, 5.0)); t = np.arange(n)/SR
    out = np.zeros(n)
    for h in range(1, 9):
        fh = f*h*(1+0.0004*h*h)
        if fh > 9000: break
        amp = (1/h**1.3) * (0.9 if h % 2 else 0.6)
        decay = 1.1 + 0.9*h + f/400
        out += amp*np.sin(2*np.pi*fh*t + rng.uniform(0, 6.28))*np.exp(-decay*t)
    att = np.minimum(1, t/0.004)
    return out*att*vel*0.55

def flute(f, dur, vel=1.0):
    n = int(SR*(dur+0.25)); t = np.arange(n)/SR
    vib = 1 + 0.006*np.sin(2*np.pi*5.2*t)*np.minimum(1, t/0.6)
    ph = 2*np.pi*np.cumsum(f*vib)/SR
    tone = np.sin(ph) + 0.22*np.sin(2*ph) + 0.08*np.sin(3*ph)
    b, a = butter(2, [min(f*1.5, 8000)/(SR/2), min(f*4, 15000)/(SR/2)], 'band')
    breath = lfilter(b, a, rng.standard_normal(n))*0.12
    env = np.minimum(1, t/0.09) * np.clip((dur+0.2 - t)/0.25, 0, 1)
    return (tone+breath)*env*vel*0.32

def pad(f, dur):
    n = int(SR*(dur+1.5)); t = np.arange(n)/SR
    out = np.zeros(n)
    for h, a in [(1,1),(2,0.35),(3,0.18),(4,0.08)]:
        out += a*np.sin(2*np.pi*f*h*t*(1+0.0015*np.sin(2*np.pi*0.2*t)))
    env = np.minimum(1, t/1.2) * np.clip((dur+1.4 - t)/1.4, 0, 1)
    return out*env*0.07

def add(buf, sig, at, pan):
    i = int(at*SR); j = min(len(buf), i+len(sig))
    if i >= len(buf): return
    s = sig[:j-i]
    buf[i:j, 0] += s*(1-pan)
    buf[i:j, 1] += s*pan

CHORD = {
 'Dm':['D3','A3','D4','F4'], 'C':['C3','G3','C4','E4'], 'Am':['A2','E3','A3','C4'], 'F':['F2','C3','F3','A3'],
 'G':['G2','D3','G3','B3'], 'Em':['E3','B3','E4','G4'], 'D':['D3','A3','D4','F#4'], 'A':['A2','E3','A3','C#4'],
 'Bm':['B2','F#3','B3','D4'],
}

def render(name, bpm, beats_per_bar, unit, chords, melody, form, arp, flute_oct=0, melody_inst='flute'):
    """chords: list per bar; melody: list of bars of (note, len in units); form: list of
    ('intro'|'A'|'B'|'outro') sections; arp: pattern of chord tone indexes per unit."""
    spu = 60/bpm*unit  # seconds per melody unit
    units_per_bar = int(round(beats_per_bar/unit))
    sections = {'A': (chords[:8], melody[:8]), 'B': (chords[8:16], melody[8:16])}
    plan = []
    for s in form:
        if s in ('intro', 'outro'):
            plan += [(c, None) for c in chords[:4]]
        else:
            cs, ms = sections[s]
            plan += list(zip(cs, ms))
    # The tune is exactly this long; whatever rings on past the end (harp
    # decay, reverb) is folded back onto the start, so it loops seamlessly.
    loop = int(round(len(plan)*units_per_bar*spu*SR))
    buf = np.zeros((loop + int(9*SR), 2))
    t0 = 0.0
    for bi, (ch, mel) in enumerate(plan):
        bar_t = t0 + bi*units_per_bar*spu
        tones = CHORD[ch]
        # harp arpeggio
        for k, idx in enumerate(arp):
            if idx is None: continue
            f = freq(tones[idx % 4]) * (2 if idx >= 4 else 1)
            add(buf, harp(f, spu*2, 0.7 if k else 0.95), bar_t + k*spu*(units_per_bar/len(arp)), 0.38)
        add(buf, pad(freq(tones[0]), units_per_bar*spu), bar_t, 0.5)
        if mel:
            t = bar_t
            for note, ln in mel:
                if note != 'r':
                    f = freq(note)*(2**flute_oct)
                    if melody_inst == 'flute':
                        add(buf, flute(f, ln*spu*0.95), t, 0.62)
                    else:
                        add(buf, harp(f, ln*spu, 1.25), t, 0.55)
                t += ln*spu
    # reverb: decaying noise, a little different per side
    ir_n = int(SR*2.6); ti = np.arange(ir_n)/SR
    for ch in range(2):
        ir = rng.standard_normal(ir_n)*np.exp(-2.6*ti)
        ir[0] = 0; ir /= np.sqrt((ir**2).sum())
        wet = fftconvolve(buf[:, ch], ir)[:len(buf)]
        buf[:, ch] = buf[:, ch]*0.75 + wet*0.42
    tail = buf[loop:]
    buf = buf[:loop].copy()
    buf[:len(tail)] += tail[:loop]
    buf /= np.max(np.abs(buf)) * 1.12
    pcm = (buf*32767).astype(np.int16)
    import wave
    with wave.open(name, 'wb') as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
    print(name, round(len(buf)/SR), 's')

out = sys.argv[1]

# 1. Mists of the Glen: D Dorian, 3/4
render(f'{out}/mists_of_the_glen.wav', 72, 3, 0.5,
  ['Dm','C','Dm','Am','F','C','Dm','Dm','F','C','G','Dm','F','C','Am','Dm'],
  [[('D5',4),('E5',2)],[('F5',3),('E5',1),('C5',2)],[('D5',2),('A4',2),('D5',2)],[('E5',6)],
   [('F5',2),('G5',2),('A5',2)],[('G5',3),('F5',1),('E5',2)],[('D5',2),('C5',2),('A4',2)],[('D5',6)],
   [('A5',4),('G5',2)],[('E5',2),('G5',2),('C6',2)],[('B5',3),('A5',1),('G5',2)],[('A5',6)],
   [('F5',2),('A5',2),('G5',2)],[('E5',3),('D5',1),('C5',2)],[('E5',2),('D5',2),('C5',2)],[('D5',6)]],
  ['intro','A','B','A','B','outro'], [0,1,2,3,2,1])

# 2. The Harper's Rest: G Mixolydian, 4/4, harp only
render(f'{out}/the_harpers_rest.wav', 66, 4, 0.5,
  ['G','F','C','G','C','G','F','G','Em','C','F','G','C','F','F','G'],
  [[('B4',2),('D5',2),('G5',4)],[('A5',2),('G5',2),('F5',4)],[('E5',2),('G5',2),('C5',2),('E5',2)],[('D5',8)],
   [('E5',4),('G5',2),('E5',2)],[('D5',4),('B4',4)],[('F5',2),('E5',2),('D5',2),('C5',2)],[('D5',8)],
   [('G5',4),('E5',4)],[('E5',2),('F5',2),('G5',4)],[('A5',4),('F5',4)],[('G5',8)],
   [('E5',4),('C5',4)],[('F5',2),('E5',2),('D5',4)],[('C5',4),('D5',4)],[('G4',8)]],
  ['intro','A','B','A','B','outro'], [0,1,2,3,4,3,2,1], melody_inst='harp')

# 3. Lantern Isle: A Aeolian, 6/8
render(f'{out}/lantern_isle.wav', 150, 6, 1,
  ['Am','G','F','G','Am','Em','F','Am','F','G','Am','Em','F','G','Em','Am'],
  [[('A4',3),('C5',2),('E5',1)],[('D5',3),('B4',3)],[('C5',2),('D5',1),('C5',3)],[('B4',3),('G4',3)],
   [('A4',2),('B4',1),('C5',2),('E5',1)],[('G5',3),('E5',3)],[('F5',2),('E5',1),('D5',2),('C5',1)],[('A4',6)],
   [('C6',3),('A5',3)],[('B5',2),('A5',1),('G5',3)],[('E5',3),('A5',3)],[('G5',2),('E5',1),('B4',3)],
   [('A5',2),('G5',1),('F5',2),('E5',1)],[('D5',3),('G5',3)],[('E5',2),('D5',1),('B4',2),('G4',1)],[('A4',6)]],
  ['intro','A','B','A','B','A','outro'], [0,1,2,3,2,1])

# 4. Hearthfire Lullaby: D pentatonic, 3/4, low whistle
render(f'{out}/hearthfire_lullaby.wav', 60, 3, 0.5,
  ['D','G','D','A','D','G','A','D','Bm','G','D','A','Bm','G','A','D'],
  [[('F#5',4),('A5',2)],[('B5',4),('A5',2)],[('F#5',2),('E5',2),('D5',2)],[('E5',6)],
   [('F#5',4),('A5',2)],[('B5',2),('D6',2),('B5',2)],[('A5',2),('F#5',2),('E5',2)],[('D5',6)],
   [('B4',4),('D5',2)],[('E5',4),('D5',2)],[('F#5',2),('A5',2),('F#5',2)],[('E5',6)],
   [('D5',2),('B4',2),('D5',2)],[('E5',3),('F#5',1),('E5',2)],[('D5',2),('E5',2),('A4',2)],[('D5',6)]],
  ['intro','A','B','A','B','outro'], [0,1,2,1,3,1], flute_oct=-1)
