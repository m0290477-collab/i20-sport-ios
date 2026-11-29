import subprocess,numpy as np,json,os
SR=44100
def seg(sid,start,dur,lp=None,hp=80,fi=0.012,fo=None,gain=0.0):
    fo = fo if fo is not None else min(0.25,dur*0.5)
    af=[]
    if hp: af.append(f"highpass=f={hp}")
    if lp: af+= [f"lowpass=f={lp}",f"lowpass=f={lp}"]
    af.append(f"afade=t=in:st=0:d={fi}")
    af.append(f"afade=t=out:st={max(0,dur-fo)}:d={fo}:curve=exp")
    raw=subprocess.run(['ffmpeg','-v','error','-ss',str(start),'-t',str(dur),'-i',f'raw/{sid}.mp3','-af',','.join(af),'-ac','1','-ar',str(SR),'-f','f32le','-'],capture_output=True,check=True).stdout
    x=np.frombuffer(raw,np.float32).astype(np.float64)
    x=x/ (np.abs(x).max()+1e-9) * 10**(gain/20)   # each part peak-normalised, then relative gain
    return x
def mix(parts,total=None):
    end=max(int(o*SR)+len(x) for o,x in parts)
    y=np.zeros(end)
    for o,x in parts: i=int(o*SR); y[i:i+len(x)]+=x
    return y
def fadeout(y,d=0.08):
    n=int(d*SR); y=y.copy(); y[-n:]*=np.exp(np.linspace(0,-6,n)); return y
W='19825'  # mellow referee whistle (Pfiff)
def blast(d): return seg(W,0.06,d,lp=3200,fi=0.015,fo=min(0.08,d*0.4))
S={}
S['i20_kickoff']=mix([(0,blast(0.42))])
S['i20_half']=mix([(0,blast(0.26)),(0.42,blast(0.26))])
S['i20_full']=mix([(0,blast(0.22)),(0.36,blast(0.22)),(0.72,blast(0.5))])
S['i20_var']=mix([(0,blast(0.13)),(0.19,blast(0.13))])
S['i20_red']=mix([(0,blast(0.3)),(0.42,seg('120508',0,0.12,lp=5000,fi=0.004,fo=0.05,gain=-4))])
S['i20_goal']=mix([(0,seg('816988',0.10,0.5,lp=6000,fi=0.005,fo=0.25)),(0.12,seg('494361',0.5,1.25,lp=5000,fi=0.35,fo=0.6,gain=-5))])
S['i20_swish']=mix([(0,seg('716930',0,0.5,lp=7000,fi=0.01,fo=0.2))])
S['i20_buzzer']=mix([(0,seg('828060',0.1,0.6,lp=1500,hp=120,fi=0.02,fo=0.18))])
S['i20_crowd']=mix([(0,seg('182571',0.4,1.35,lp=5000,fi=0.3,fo=0.6))])
S['i20_kick']=mix([(0,seg('555042',0.0,0.35,lp=3000,fi=0.004,fo=0.2))])
S['i20_puck']=mix([(0,seg('324246',0.0,0.11,lp=5000,fi=0.003,fo=0.06)),(0.06,seg('585747',0.2,0.3,lp=5000,fi=0.004,fo=0.2,gain=-4)),(0.35,seg('316977',0.6,0.75,lp=700,hp=90,fi=0.12,fo=0.4,gain=-9))])
S['i20_bat']=mix([(0,seg('851452',0.0,0.25,lp=5000,fi=0.003,fo=0.15)),(0.12,seg('113698',1.0,1.2,lp=4500,fi=0.35,fo=0.55,gain=-6))])
S['i20_pop']=mix([(0,seg('710041',0.44,0.4,lp=5000,fi=0.004,fo=0.25))])
S['i20_engine']=mix([(0,seg('377148',0.9,1.3,lp=2500,hp=60,fi=0.3,fo=0.6))])
S['i20_bell']=mix([(0,seg('871008',0.0,1.4,lp=3500,fi=0.01,fo=0.7))])
S['i20_chime']=mix([(0,seg('585747',0.2,0.6,lp=4000,fi=0.012,fo=0.4,gain=-3))])
os.makedirs('out',exist_ok=True)
def lufs(path):
    r=subprocess.run(['ffmpeg','-hide_banner','-nostats','-i',path,'-af','apad=pad_dur=1,ebur128=peak=true','-f','null','-'],capture_output=True,text=True).stderr
    I=float(r.split('Integrated loudness:')[1].split('I:')[1].split('LUFS')[0]); P=float(r.split('True peak:')[1].split('Peak:')[1].split('dBFS')[0]); return I,P
def write(name,y,path):
    y=np.clip(y,-1,1).astype(np.float32)
    subprocess.run(['ffmpeg','-v','error','-y','-f','f32le','-ar',str(SR),'-ac','1','-i','-','-c:a','pcm_s16le',path],input=y.tobytes(),check=True)
rep={}
for k,y in S.items():
    y=fadeout(y,0.03)
    assert len(y)/SR<=1.5, (k,len(y)/SR)
    y=y/np.abs(y).max()*10**(-18/20)
    # loudness: aim -30 LUFS, never above -18 dBFS sample peak
    tmp=f'out/{k}.tmp.wav'; write(k,y,tmp); I,_=lufs(tmp)
    g=10**((-30-I)/20); y2=y*g
    if np.abs(y2).max()>10**(-18/20): y2=y2/np.abs(y2).max()*10**(-18/20)
    wav=f'out/{k}.wav'; write(k,y2,wav); os.remove(tmp)
    subprocess.run(['ffmpeg','-v','error','-y','-i',wav,'-c:a','pcm_s16le','-ar','44100','-ac','1','-f','caf',f'out/{k}.caf'],check=True)
    I,P=lufs(f'out/{k}.caf')
    vd=subprocess.run(['ffmpeg','-hide_banner','-i',f'out/{k}.caf','-af','volumedetect','-f','null','-'],capture_output=True,text=True).stderr
    mx=float(vd.split('max_volume:')[1].split('dB')[0]); mean=float(vd.split('mean_volume:')[1].split('dB')[0])
    rep[k]=dict(dur=round(len(y2)/SR,2),lufs=I,true_peak=P,max_volume=mx,mean_volume=mean)
    print(k,rep[k])
json.dump(rep,open('loudness.json','w'),indent=1)
