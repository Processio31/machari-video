"""Standalone Mac/Windows recorder. Only predefined local inputs can be armed over the LAN."""
import argparse, getpass, hashlib, http.client, json, os, re, shutil, ssl, subprocess
import datetime, time, threading, urllib.parse, tempfile, secrets, sys
from pathlib import Path

def safe(text):
    return re.sub(r'[^\w-]','_',text)[:60] or 'source'

def directory(root,name):
    stamp=datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ')
    path=root/(safe(name)+'-'+stamp+'-'+secrets.token_hex(4))
    path.mkdir(parents=True,exist_ok=False)
    for sub in ('Caméras ISO','Audio multipiste','Program','Graphismes','Journaux'):
        (path/sub).mkdir()
    return path,stamp

def source_args(s):
    url=s['input']
    if not isinstance(url,str) or not url or url.startswith('-'):raise ValueError('Entrée incorrecte')
    args=[]
    if s.get('listenProgram'):
        if not re.fullmatch(r'rtmp://[0-9.]+:19350/machari/program',url): raise ValueError('Adresse Program incorrecte')
        args+=['-listen','1','-timeout','45']
    elif url.startswith('rtsp://'):args+=['-rtsp_transport','tcp','-timeout','6000000']
    elif s.get('device') in ('avfoundation','dshow'):args+=['-f',s['device']]
    elif Path(url).is_file() and s.get('realtime',True):args+=['-re']
    if s.get('decode','none')!='none':
        if s['decode'] not in ['auto','videotoolbox','cuda','qsv','d3d11va']: raise ValueError('Décodage inconnu')
        args+=['-hwaccel',s['decode']]
    return args+['-i',url]

def command(cfg,name,file):
    s=cfg[name]
    codec=s.get('codec','copy')
    fmt=s.get('format','mkv')
    if fmt not in ['mkv','mp4','wav']:raise ValueError('Format inconnu')
    args=['ffmpeg','-hide_banner','-loglevel','error','-n','-progress','pipe:1','-nostats']+source_args(s)
    audio=s.get('audio',['original'])
    if not isinstance(audio,list):raise ValueError('audio doit être une liste')
    for item in audio:
        if item!='original':args+=source_args(cfg[item])
    if fmt!='wav':
        args+=['-map','0:v:0']
        if codec not in ['copy','libx264','h264_videotoolbox','h264_nvenc','h264_qsv','h264_amf','hevc_videotoolbox','hevc_nvenc','hevc_qsv','hevc_amf']:
            raise ValueError('Encodeur non pris en charge')
        args+=['-c:v',codec]
        if codec=='copy' and any(s.get(k) for k in ('height','fps','kbps')):
            raise ValueError('Retirer les paramètres de conversion pour copy')
        if codec!='copy':
            if s.get('height'):
                if s['height'] not in [360,480,720,1080,1440,2160]:raise ValueError('Hauteur incorrecte')
                args+=['-vf','scale=-2:'+str(s['height'])]
            if s.get('fps'):
                if s['fps'] not in [24,25,30,50,60]:raise ValueError('Cadence incorrecte')
                args+=['-r',str(s['fps'])]
            args+=['-b:v',str(int(s.get('kbps',10000)))+'k']
        if fmt=='mp4':args+=['-movflags','+frag_keyframe+empty_moov+default_base_moof']
    elif len(audio)!=1:raise ValueError('Une piste par WAV')
    index=1
    for item in audio:
        if item=='original':args+=['-map','0:a:0' if fmt=='wav' else '0:a:0?']
        else:
            args+=['-map',str(index)+':a:0']
            index+=1
    if not audio:args+=['-an']
    elif fmt=='wav':
        bits=int(s.get('bits',24))
        if bits not in (16,24,32):raise ValueError('Profondeur WAV incorrecte')
        args+=['-c:a','pcm_s%dle'%bits,'-ar',str(int(s.get('rate',48000))),'-rf64','auto']
    elif s.get('copyAudio',False):args+=['-c:a','copy']
    else:args+=['-c:a','aac','-b:a','192k','-af','aresample=async=1000:first_pts=0']
    return args+[str(file)]

class Capture:
    def __init__(self,cfg,plan,offset):
        self.root,stamp=directory(Path(cfg['folder']),plan['name'])
        self.rows=[]
        self.jobs=[]
        self.plan=plan
        self.offset=offset
        self.last=time.monotonic()
        self.total=0
        self.stop_event=threading.Event()
        self.gate=threading.Event()
        self.deadline=time.monotonic()+max(0,plan['at']-time.time()-offset)
        self.report=self.root/'Journaux'/'sync.json'
        for i,name in enumerate(plan['ids']):
            s=cfg['sources'][name]
            fmt=s.get('format','mkv')
            group='Audio multipiste' if fmt=='wav' else 'Program' if s.get('program') else 'Caméras ISO'
            file=self.root/group/(str(i)+'-'+safe(name)+'-'+stamp+'.'+fmt)
            args=command(cfg['sources'],name,file)
            row=dict(name=name,path=str(file.relative_to(self.root)),status='attente',progress={})
            self.rows.append(row)
            self.jobs.append(threading.Thread(target=self.run,args=(args,row),daemon=True))
        self.save()
        for job in self.jobs:job.start()
        self.gate.set()
    def run(self,args,row):
        self.gate.wait()
        if self.stop_event.wait(max(0,self.deadline-time.monotonic())):
            row.update(status='annulé');return
        row.update(start=time.time()+self.offset,status='démarrage')
        try:
            proc=subprocess.Popen(args,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True)
        except OSError:
            row.update(status='erreur de lancement');return
        def read():
            for line in proc.stdout:
                k,_,v=line.strip().partition('=')
                if k in ('frame','out_time_us','drop_frames','dup_frames','total_size','fps','speed'):
                    row['progress'][k]=v
                    if k=='out_time_us' and v.isdigit() and int(v)>0:
                        row.setdefault('firstProgress',time.time()+self.offset)
                        row['lastProgress']=time.time()+self.offset
                        row['status']='enregistrement'
        reader=threading.Thread(target=read,daemon=True);reader.start()
        while proc.poll() is None and not self.stop_event.wait(.1):pass
        if proc.poll() is None:
            try:proc.stdin.write('q\n');proc.stdin.flush()
            except (OSError,ValueError):pass
            try:proc.wait(timeout=7)
            except subprocess.TimeoutExpired:proc.kill();proc.wait()
        reader.join(timeout=1)
        proc.stdin.close();proc.stdout.close()
        row.update(end=time.time()+self.offset,exit=proc.returncode,
                   status='erreur FFmpeg' if proc.returncode else 'terminé' if self.stop_event.is_set() else 'source interrompue')
    def save(self):
        data=dict(id=self.plan['id'],scheduledUTC=self.plan['at'],offsetSeconds=self.offset,
                  updatedUTC=time.time()+self.offset,sources=self.rows)
        tmp=self.report.with_suffix('.tmp')
        tmp.write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf8')
        tmp.replace(self.report)
    def status(self):
        total=0
        for row in self.rows:
            file=self.root/row['path']
            if file.exists():total+=file.stat().st_size
            if row['status']=='enregistrement' and time.time()+self.offset-row['lastProgress']>6:row['status']='sans progression'
        now=time.monotonic()
        rate=int((total-self.total)/max(.001,now-self.last))
        self.last=now;self.total=total
        self.save()
        return ' · '.join(r['name']+' '+r['status'] for r in self.rows),rate
    def stop(self):
        self.stop_event.set()
        for job in self.jobs:job.join()
        if shutil.which('ffprobe'):
            for row in self.rows:
                try:
                    details=subprocess.check_output(['ffprobe','-v','error','-show_entries',
                      'stream=index,codec_name,start_time,duration,avg_frame_rate:stream_tags=timecode:format_tags=timecode',
                      '-of','json',str(self.root/row['path'])],stderr=subprocess.DEVNULL,timeout=4)
                    row['metadata']=json.loads(details)
                except (OSError,ValueError,subprocess.SubprocessError):row['probeError']=True
        self.save()

class Client:
    def __init__(self,url,pin):
        u=urllib.parse.urlparse(url)
        if u.scheme!='https' or not re.fullmatch('[a-f0-9]{64}',pin):raise ValueError('HTTPS et empreinte SHA-256 requis')
        self.host=u.hostname;self.port=u.port;self.pin=pin;self.token=''
    def post(self,path,data):
        # Trust only the exact leaf certificate displayed by the main workstation.
        ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        ctx.check_hostname=False;ctx.verify_mode=ssl.CERT_NONE
        c=http.client.HTTPSConnection(self.host,self.port,timeout=5,context=ctx)
        try:
            c.connect()
            if hashlib.sha256(c.sock.getpeercert(binary_form=True)).hexdigest()!=self.pin:
                raise ValueError('Certificat différent du poste principal')
            c.request('POST','/'+path,json.dumps(data),{'Content-Type':'application/json','Authorization':self.token})
            r=c.getresponse()
            result=json.loads(r.read())
            if r.status!=200:raise ValueError(result.get('error','Accès refusé'))
            return result
        finally:c.close()

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('config')
    parser.add_argument('--check',action='store_true')
    parser.add_argument('--local',action='store_true')
    args=parser.parse_args()
    cfg=json.loads(Path(args.config).read_text(encoding='utf8'))
    root=Path(cfg['folder']);root.mkdir(parents=True,exist_ok=True)
    names=[k for k,v in cfg['sources'].items() if v.get('enabled',True)]
    if sum(bool(cfg['sources'][n].get('listenProgram')) for n in names)>1:raise ValueError('Un seul récepteur Program')
    if not names or not shutil.which('ffmpeg'):raise ValueError('Installer FFmpeg et configurer une source')
    for name in names:command(cfg['sources'],name,Path('preflight'))
    if args.check:
        with tempfile.TemporaryDirectory(dir=root) as tmp:
            sample=dict(cfg,folder=tmp)
            cap=Capture(sample,dict(ids=names,id='check',name='Test',at=time.time()),0)
            time.sleep(6);cap.stop()
            for row in cap.rows:
                if row.get('exit')!=0 or not row.get('firstProgress'):raise ValueError('Échec du test · '+row['name'])
                print(row['name'],'OK',row['progress'])
        return
    cap=None
    try:
        if args.local:
            cap=Capture(cfg,dict(ids=names,id=secrets.token_hex(6),name=cfg['name'],at=time.time()+1),0)
            while True:time.sleep(1);print(cap.status())
        client=Client(cfg['url'],cfg['fingerprint'])
        client.token=client.post('join',dict(code=getpass.getpass('Invitation à usage unique : '),name=cfg['name']))['token']
        estimates=collections.deque(maxlen=10)
        previous=''
        while True:
            status,rate=cap.status() if cap else ('Prêt',0)
            before=time.time()
            try:
                reply=client.post('worker',dict(sources=names,program=bool(cap and any(cfg['sources'][n].get('listenProgram') for n in cap.plan['ids'])),free=shutil.disk_usage(root).free,rate=rate,status=status))
            except (OSError,http.client.HTTPException):
                print('Réseau indisponible · enregistrement maintenu');time.sleep(2);continue
            after=time.time()
            estimates.append((after-before,reply['time']-(before+after)/2))
            plan=reply['plan']
            if cap and (not plan.get('on') or cap.plan['id']!=plan['id']):
                cap.stop();cap=None
            if plan.get('on') and plan['id']!=previous and not cap:
                cap=Capture(cfg,plan,min(estimates)[1]);previous=plan['id']
            time.sleep(.5)
    except KeyboardInterrupt:pass
    finally:
        if cap:cap.stop()

if __name__=='__main__':
    import collections
    main()
