"""Loopback-only protocol, role, concurrency, audio separation and ISO checks."""
from pathlib import Path
import tempfile,subprocess,sys,json,time,os,threading,concurrent.futures,queue,shutil
from recorder import Client,Capture

def check(root):
    server=subprocess.Popen([sys.executable,'-I','-u',str(Path(__file__).with_name('server.py'))],
        stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True,env=dict(os.environ,HOME=str(root)))
    def send(**d):
        server.stdin.write(json.dumps(d)+'\n');server.stdin.flush()
    messages=queue.Queue()
    def read():
        for line in server.stdout:
            m=json.loads(line)
            if 'users' not in m and 'used' not in m:messages.put(m)
    threading.Thread(target=read,daemon=True).start()
    try:
        send(name='Test',folder=str(root),host='127.0.0.1',port=0,profiles={'Plateau':['Son','Réalisateur']})
        init=messages.get(timeout=8)
        def new():return Client(init['url'],init['fingerprint'])
        def invite(role):
            send(op='invite',roles=[role])
            return messages.get(timeout=3)['code']
        def connect(pair):
            name,code=pair;c=new()
            c.token=c.post('join',dict(name=name,code=code))['token']
            return c
        def refused(fn):
            try:fn()
            except ValueError:return
            raise AssertionError('Accès inattendu')
        roles=['Administrateur','Observateur','Habillage','Plateau','Enregistrement']
        pairs=[(role,invite(role)) for role in roles]
        with concurrent.futures.ThreadPoolExecutor(8) as pool:
            admin,viewer,title,desk,iso=pool.map(connect,pairs)
            refused(lambda:connect(pairs[1]))
            send(state=dict(sources=[1],tracks=[2],titles=[3],live='a'),frames=dict(program='p',preview='q'))
            time.sleep(.15)
            states=list(pool.map(lambda c:c.post('sync',{}),[admin,viewer,title,desk,iso]))
            assert states[1]['frames']=={'program':'p'} and 'tracks' not in states[1]['state']
            assert 'video' in states[3]['caps'] and 'audio' in states[3]['caps']
            refused(lambda:viewer.post('cmd',dict(op='take')))
            refused(lambda:title.post('cmd',dict(op='mix')))
            admin.post('cmd',dict(op='lock',key='video',id=states[0]['uid']))
            refused(lambda:desk.post('cmd',dict(op='take')))
            admin.post('cmd',dict(op='lock',key='video',id=''))
            result=pool.submit(desk.post,'cmd',dict(op='take'))
            ticket=messages.get(timeout=3)['ticket']
            refused(lambda:admin.post('cmd',dict(op='preview')))
            send(ack=ticket)
            assert result.result()=={}
            refused(lambda:viewer.post('chat',dict(text='Signal')))
            desk.post('chat',dict(text='Signal'))
            title.post('voice',dict(data='AAAAAA=='))
            send(pcm='AQIDBA==')
            time.sleep(.08)
            assert iso.post('voice',dict(serial=0,monitor=True))['blocks']==[['ptt','AAAAAA==']]
            assert len(desk.post('voice',dict(serial=0,monitor=True))['blocks'])==2
            admin.post('cmd',dict(op='kick',id=states[2]['uid']))
            refused(lambda:title.post('sync',{}))
            assert desk.post('sync',{})['state']['live']=='a'
            print('OK · cinq sessions HTTPS, invitation unique, droits, verrou, conflit, intercom, révocation')
            cfg=dict(folder=str(root),sources={})
            for i in range(2):
                path=root/('camera%d.mp4'%i)
                subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-f','lavfi','-i','testsrc2=s=320x180:r=25',
                    '-f','lavfi','-i','sine=frequency='+str(440+i*220),'-t','9','-c:v','libx264','-preset','ultrafast','-g','25','-c:a','aac',str(path)],check=True)
                cfg['sources']['cam'+str(i)]=dict(input=str(path),copyAudio=True)
            cfg['sources']['micro']=dict(input=str(path),format='wav')
            cfg['sources']['double']=dict(input=str(path),codec='libx264',height=360,fps=30,kbps=700,audio=['original','cam0'],format='mp4')
            names=list(cfg['sources'])
            def worker():return iso.post('worker',dict(sources=names,free=99999,rate=0,status='Prêt'))['plan']
            worker()
            admin.post('cmd',dict(op='capture',on=True,ids=names))
            plan=worker()
            cap=Capture(cfg,plan,0)
            try:
                time.sleep(4.6)
                cap.status()
                assert viewer.post('sync',{})['worker']['on']
                admin.post('cmd',dict(op='capture',on=False))
                assert not worker()['on']
            finally:cap.stop()
            for row in cap.rows:
                file=cap.root/row['path']
                assert row['exit']==0,row
                meta=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-of','json',str(file)]))
                kinds=[s['codec_type'] for s in meta['streams']]
                assert kinds.count('audio')==(2 if file.suffix=='.mp4' else 1)
                if file.suffix=='.mkv':
                    def digest(p):
                        return subprocess.check_output(['ffmpeg','-v','error','-i',str(p),'-map','0:v','-frames:v','10','-f','hash','-'])
                    assert digest(file)==digest(cfg['sources'][row['name']]['input'])
                print('OK',row['name'],kinds,row['progress'].get('out_time_us'))
            assert cap.report.exists()
            assert all('metadata' in row for row in cap.rows)
            addr='rtmp://127.0.0.1:19350/machari/program'
            relay=dict(folder=str(root),sources={'Program':dict(input=addr,listenProgram=True,program=True,copyAudio=True)})
            receiver=Capture(relay,dict(name='Program',at=time.time(),id='relay',ids=['Program']),0)
            try:
                time.sleep(.6)
                subprocess.run(['ffmpeg','-nostdin','-v','error','-i',str(root/'camera0.mp4'),'-t','2',
                                '-c','copy','-f','flv',addr],check=True,timeout=10)
                time.sleep(.6)
            finally:receiver.stop()
            row=receiver.rows[0]
            assert len(row['metadata']['streams'])==2,row
            print('OK · réception Program sur le poste ISO')
    finally:
        server.stdin.close();server.wait(timeout=5)

if __name__=='__main__':
    with tempfile.TemporaryDirectory() as tmp:check(Path(tmp))
