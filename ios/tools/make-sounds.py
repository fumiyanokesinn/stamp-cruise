#!/usr/bin/env python3
"""スタンプクルーズの自作音を計算で作る。外部の音源・サービスは使わない。1 回の実行で全部できる。

usage: python3 ios/tools/make-sounds.py [出力ディレクトリ]   （既定: ./synth、32 kHz モノラル 16 bit WAV）
アプリに入れた音は、ここで作った WAV の大きさをそろえ（効果音 -20 LUFS、BGM -24 LUFS）、CAF に変換したもの
（効果音は 44.1 kHz モノラルに再サンプル。長さ・頭の無音は変えない）。手順は ios/StampCruise/Audio/LICENSES.json の modifications。
  アプリに入れた音（E-066-audio・E-067-audio）:
    f1=reportDone f2=reportNotDone f3=allReported f4=arrive f5=foundCommon f6=foundRare f7=foundUltra
    s4b=cave s9=bgmVoyage
  使っていない（残してあるだけ）: s1〜s3b・s1b〜s3・s5〜s7・s8 系・s10
"""
import math,random,struct,wave,sys,array,os
OUT=sys.argv[1] if len(sys.argv)>1 else 'synth'; os.makedirs(OUT,exist_ok=True)
R=32000; random.seed(7)
def buf(d): return [0.0]*int(R*d)
def bell(b,t0,f,d,a,parts=((1,1,1),(2.0,.45,.7),(3.01,.2,.45),(4.2,.1,.3))):
    i0=int(t0*R); n=min(int(d*R),len(b)-i0)
    for m,g,k in parts:
        w=2*math.pi*f*m/R; tau=d*k/5*R
        for i in range(n): b[i0+i]+=a*g*min(1,i/(.004*R))*math.exp(-i/tau)*math.sin(w*i)
def drop(b,t0,f0,f1,d,a):
    i0=int(t0*R); n=min(int(d*R),len(b)-i0); ph=0
    for i in range(n):
        x=i/n; ph+=2*math.pi*(f0*(f1/f0)**x)/R; b[i0+i]+=a*min(1,i/(.003*R))*(1-x)**2*math.sin(ph)
def pad(b,t0,f,d,a,att=.4,vib=.15):
    i0=int(t0*R); n=min(int(d*R),len(b)-i0)
    for det in (-.25,0,.3):
        w=2*math.pi*(f+det)/R
        for i in range(n):
            t=i/R; e=min(1,t/att)*min(1,(d-t)/(d*.45)); b[i0+i]+=a/3*e*(1-vib+vib*math.sin(2*math.pi*.18*t+det*9))*(math.sin(w*i)+.3*math.sin(2*w*i)+.08*math.sin(3*w*i))
def wash(b,t0,d,a,lp0=.004,lp1=.05):
    i0=int(t0*R); n=min(int(d*R),len(b)-i0); y=0
    for i in range(n):
        x=i/n; y+=(lp0+(lp1-lp0)*math.sin(math.pi*x))*(random.uniform(-1,1)-y); b[i0+i]+=a*math.sin(math.pi*x)**1.5*y*3
def verb(b,w=.28):
    for dl,g in ((.061,.5),(.089,.42),(.127,.36),(.173,.3)):
        k=int(dl*R); o=[0.0]*len(b)
        for i in range(k,len(b)): o[i]=b[i-k]*g+o[i-k]*g*.8
        for i in range(len(b)): b[i]+=w*o[i]
def save(n,b,peak=.6,fade=.15,wrap=0):
    if wrap:
        k=int(wrap*R); L=len(b)-k
        for i in range(k): b[i]=b[i]*math.sin(math.pi/2*i/k)+b[L+i]*math.cos(math.pi/2*i/k)
        b=b[:L]
    else:
        k=int(fade*R)
        for i in range(k): b[-1-i]*=i/k
    m=max(map(abs,b)); a=array.array('h',(int(x/m*peak*32767) for x in b))
    with wave.open(f'{OUT}/{n}.wav','wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(R); w.writeframes(a.tobytes())
N=lambda s:440*2**((s-69)/12)
b=buf(1.0);bell(b,0,N(84),.6,.6);bell(b,.07,N(91),.8,.7);verb(b);save('s1',b)
b=buf(.9);drop(b,0,500,1150,.11,.7);bell(b,.06,N(88),.7,.5);verb(b);save('s1b',b)
b=buf(1.0);bell(b,0,N(76),.8,.6,((1,1,1),(2,.15,.6)));bell(b,.11,N(72),.8,.5,((1,1,1),(2,.15,.6)));verb(b);save('s2',b,.45)
b=buf(.6);drop(b,0,420,620,.16,.7);verb(b);save('s2b',b,.4)
b=buf(3.6);wash(b,0,2.2,.8);[pad(b,.5,N(n),2.8,.5,.5) for n in(60,67,72,76)];bell(b,1.1,N(84),1.8,.35);bell(b,1.35,N(88),1.8,.3);verb(b);save('s3',b,fade=.5)
b=buf(3.2);[bell(b,.16*i,N(n),2,.5) for i,n in enumerate((72,76,79,84,88))];pad(b,.5,N(60),2.4,.4);verb(b);save('s3b',b,fade=.5)
b=buf(3.0);pad(b,0,N(50),2.8,.6,.7);pad(b,.2,N(57),2.6,.4,.8);bell(b,1.2,N(81),1.6,.25);verb(b,.5);save('s4',b,.5,.5)
b=buf(2.8);wash(b,0,1.6,.6,.003,.02);bell(b,.5,N(69),2,.45);bell(b,1.1,N(70+6),1.6,.35);verb(b,.5);save('s4b',b,.5,.5)
b=buf(1.8);[bell(b,.1*i,N(n),1.3,.5) for i,n in enumerate((76,79,84))];verb(b);save('s5',b,fade=.3)
b=buf(2.5);[bell(b,.1*i,N(n),1.6,.5) for i,n in enumerate((72,76,79,83,86))];pad(b,.3,N(60),2,.3);verb(b);save('s6',b,fade=.4)
b=buf(4.2);wash(b,0,1.2,.7,.005,.12);[pad(b,.7,N(n),3.3,.4,.15) for n in(60,64,67,71)];[bell(b,.7+.08*i,N(n),2.4,.45) for i,n in enumerate((72,76,79,83,86,91,96))];verb(b,.4);save('s7',b,fade=.6)
b=buf(.25);drop(b,0,700,1300,.07,.7);save('s8',b,.35,.05)
b=buf(.3);bell(b,0,N(93),.16,.5,((1,1,1),(2,.2,.5)));save('s8b',b,.35,.05)
def bgm(n,ch,mel,step,seed,w):
    random.seed(seed); T=step*len(ch); b=buf(T+6)
    for i,c in enumerate(ch): 
        for x in c: pad(b,i*step,N(x),step+4.5 if i*step+step+4.5<T+6 else T+6-i*step,.35,2.2)
    t=1.5
    while t<T+1: bell(b,t,N(random.choice(mel[int(t//step)%len(mel)])),3.5,.16,((1,1,1),(2,.2,.6))); t+=random.choice((1.5,2,2.5,3))
    if w:
        for q in range(0,int(T),7): wash(b,q,6.5,.5,.002,.012)
    verb(b,.35); save(n,b,.45,wrap=6)
bgm('s9',[(48,55,64,71),(45,52,60,67),(53,57,64,72),(43,50,59,66)],[(76,79,83),(72,76,79),(77,81,84),(74,78,79)],8,3,False)
bgm('s10',[(50,57,62,66),(47,54,62,69),(43,50,59,66),(45,52,61,69)],[(74,78,81),(74,78,83),(74,79,83),(76,81,85)],9,5,True)

# --- E-067-audio: 演出に合わせた効果音 f1〜f7（元は fx.py。上の関数を使う。乱数は seed 11 から） ---
random.seed(11)
def low(b,t,f,d,a): pad(b,t,f,d,a,d*.4,.1)
def thump(b,t,f,a): drop(b,t,f*1.6,f,.35,a)
P=((1,1,1.2),(2,.35,.8),(3.01,.12,.5))
b=buf(2.2);bell(b,0,880,1.6,.5,P);bell(b,.14,1318,1.9,.45,P);bell(b,.8,N(88),.7,.13);bell(b,1.0,N(91),.7,.13);verb(b,.4);save('f1',b,.5,.5)
b=buf(2.4);bell(b,0,392,2,.6,((1,1,1.2),(2,.15,.7)));pad(b,.1,196,1.8,.25,.4);bell(b,1.2,N(74),1,.12,P);verb(b,.4);save('f2',b,.38,.6)
b=buf(5.2)
for i,f in enumerate((523,587,659,784,880)): bell(b,1.2+.09*i,f,1.2,.35,P)
for i,f in enumerate((523,659,784)): pad(b,2.2,f/2,2.8,.3,.6)
bell(b,2.6,1047,2.4,.5,P);bell(b,2.74,1319,2.4,.4,P);verb(b,.45);save('f3',b,.5,.8)
b=buf(6.4)
for i,f in enumerate((523,659,784,1047)): bell(b,.9+.11*i,f,1,.4,P)
low(b,1.5,98,1.6,.5);drop(b,1.6,130,520,1.1,.18);wash(b,2.3,1.8,1.5,.004,.03)
for f in (131,196,262,330): pad(b,3.0,f,3.2,.4,.7)
bell(b,3.5,1047,2.6,.45,P);bell(b,3.9,1319,2.4,.25,P);verb(b,.45);save('f4',b,.55,.9)
b=buf(3.2);low(b,0,147,1.4,.4);wash(b,.5,.9,.8,.004,.03);bell(b,.8,659,1.5,.5,P);bell(b,.92,880,1.8,.45,P);verb(b,.4);save('f5',b,.5,.6)
b=buf(4.6);low(b,0,147,2.2,.6);thump(b,.35,110,.4);thump(b,.75,110,.45);wash(b,1.5,.9,.8,.004,.04)
for i,f in enumerate((659,988,1319)): bell(b,1.85+.12*i,f,2.2,.45,P)
for f in (165,247,330): pad(b,1.9,f,2.5,.25,.3)
verb(b,.42);save('f6',b,.55,.8)
b=buf(6.6);low(b,0,98,3.2,.8);low(b,.6,49*2.02,2.6,.4);thump(b,.6,65,.8);thump(b,1.2,65,.9);drop(b,2.0,90,200,1,.15);wash(b,2.5,1.2,1.4,.004,.12)
for i,f in enumerate((523,659,784,1047,1319)): bell(b,3.05+.09*i,f,2.8,.45,P)
for f in (131,196,262,330,392): pad(b,3.05,f,3.3,.3,.15)
for i in range(3): bell(b,3.5+.22*i,(784,988,1319)[i],1.6,.2,P)
verb(b,.45);save('f7',b,.6,1.0)
