"""Private LAN control plane. Only stdin (the parent application) grants initial access."""
import sys, ssl, threading, time, json, socket, secrets, hashlib, subprocess, shutil
import ipaddress, base64, os, collections
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

roles = {'Administrateur':{'admin','video','audio','graphics','record','youtube','ptz','text','run'},
         'Live Text':{'text'},'Régisseur général':{'run'},
         'Réalisateur':{'video','youtube','ptz'}, 'Habillage':{'graphics'},
         'Son':{'audio'}, 'Enregistrement':{'record'}, 'Observateur':set()}
departments={'Réalisation':'video','Son':'audio','Habillage':'graphics','Live Text':'text','Enregistrement':'record'}
actions = {'text':'textCue','run':'runCue','video':'preview take scene rehearse', 'ptz':'preset nudge', 'youtube':'startLive stopLive',
           'audio':'mix connection', 'graphics':'title clear extend restart pretitle saveTitle newTitle duplicateTitle deleteTitle favorite',
           'record':'program wav wavSettings capture', 'admin':'kick assign lock invite'}
permission = {a:k for k,v in actions.items() for a in v.split()}
def rights(names):
    if not isinstance(names,list) or not names or any(n not in roles for n in names):
        raise ValueError('Profil invalide')
    return set.union(*(roles[n] for n in names))

def emit(**data):
    print(json.dumps(data,ensure_ascii=False),flush=True)

class Room:
    def __init__(self,config):
        self.cv=threading.Condition()
        self.users={}
        self.codes={}
        self.locks={}
        self.state={}
        self.revision=0
        self.pending={}
        self.events=collections.deque(maxlen=50)
        self.voice=collections.deque(maxlen=24)
        self.serial=0
        self.config=config
        self.frames={}
        self.catalog=None
        self.catalogID=None
        self.pictures={}
        self.tiles={}
        self.plan={}
        self.worker=None
        self.traffic=0
        self.attempts={}
        self.log=Path(config['folder'])/'Journaux'/'actions.jsonl'
        for name,base in config.get('profiles',{}).items():
            if name not in roles: roles[name]=rights(base)
    def event(self,who,text):
        item=dict(time=time.strftime('%H:%M:%S'),who=who,text=text)
        self.events.append(item)
        try:
            with self.log.open('a',encoding='utf8') as f: f.write(json.dumps(item)+'\n')
        except OSError: emit(error='Journal inaccessible')
        self.cv.notify_all()
    def invite(self,names):
        rights(names)
        now=time.monotonic()
        self.codes={k:v for k,v in self.codes.items() if v[0]>now}
        code=secrets.token_hex(6)
        self.codes[code]=(now+300,names)
        return code
    def login(self,d,ip):
        now=time.monotonic()
        attempts=self.attempts.setdefault(ip,collections.deque())
        while attempts and attempts[0]<now-60: attempts.popleft()
        if len(attempts)>=10: raise ValueError('Trop de tentatives')
        name=d.get('name','').strip()[:40]
        if any(u['name'].casefold()==name.casefold() for u in self.users.values()):raise ValueError('Nom déjà utilisé')
        if not name or len(self.users)>=64: raise ValueError('Nom absent ou session pleine')
        attempts.append(now)
        expiry,names=self.codes.pop(d['code'].strip().lower(),(0,[]))
        if now>=expiry: raise ValueError('Invitation invalide ou expirée')
        token=secrets.token_urlsafe(32)
        self.users[token]=dict(id=secrets.token_hex(8),name=name,ip=ip,roles=names,last=now,ms=0,rate=[],kind='web')
        emit(used=d['code'].strip().lower())
        self.event(name,'Connexion')
        return dict(token=token)
    def roster(self):
        return [dict(id=u['id'],name=u['name'],ip=u['ip'],roles=u['roles'],ms=u['ms'],
                     online=time.monotonic()-u['last']<8,text='text' in rights(u['roles']),audio='audio' in rights(u['roles']),video='video' in rights(u['roles']),graphics='graphics' in rights(u['roles']),preview=bool(rights(u['roles']) & {'graphics','video'}),kind=u['kind']) for u in self.users.values()]
    def admin(self,d,who):
        op=d['op']
        if op=='invite':
            return dict(code=self.invite(d['roles']))
        if op=='lock':
            key=d['key']
            if key not in actions or key=='admin': raise ValueError('Commande inconnue')
            if d['id'] and not any(u['id']==d['id'] and key in rights(u['roles']) for u in self.users.values()):raise ValueError('Poste ou droit absent')
            if d['id']: self.locks[key]=d['id']
            else: self.locks.pop(key,None)
        else:
            token=next((k for k,u in self.users.items() if u['id']==d['id']),None)
            if not token: raise ValueError('Poste déconnecté')
            u=self.users[token]
            if op=='kick':
                self.users.pop(token)
                if self.worker and self.worker['id']==d['id']:
                    self.worker=None; self.plan={}
                self.locks={k:v for k,v in self.locks.items() if v!=u['id']}
            elif op=='assign':
                rights(d['roles'])
                if self.worker and self.worker['id']==d['id'] and 'record' not in rights(d['roles']):
                    self.worker=None; self.plan={}
                u['roles']=d['roles']
            else: raise ValueError('Commande inconnue')
        self.event(who,op+' · '+d['id'])
        return {}
    def parent(self,d):
        with self.cv:
            if 'pictures' in d:
                self.pictures.update(d['pictures'])
            elif 'state' in d:
                self.state=d['state']
                self.frames=d.get('frames',{})
                self.tiles=d.get('tiles',{})
                catalog={k:self.state[k] for k in ('titles','styles','motions','modes','logos') if k in self.state}
                if catalog!=self.catalog:
                    self.catalog=catalog
                    self.catalogID=secrets.token_hex(8)
                if 'titles' in self.state:
                    keys={t.get('version') for t in self.state['titles'] if isinstance(t,dict)}
                    self.pictures={k:v for k,v in self.pictures.items() if k in keys}
                self.revision+=1
                self.cv.notify_all()
            elif 'ack' in d:
                p=self.pending.pop(d['ack'],None)
                if p:
                    p['error']=d.get('error','')
                    self.event(p['name'],p['op']+' '+p['error'])
                    p['done']=True
                    self.cv.notify_all()
            else:
                result=self.admin(d,'Régie')
                if result: emit(**result)
    def media(self,key,data,source):
        if not isinstance(data,str) or len(data)>90000: raise ValueError('Bloc audio invalide')
        base64.b64decode(data,validate=True)
        self.serial+=1
        self.voice.append((self.serial,key,data,source,time.monotonic()))
    def request(self,path,d,token,ip):
        with self.cv:
            if path=='/join': return self.login(d,ip)
            u=self.users.get(token)
            now=time.monotonic()
            if not u or now-u['last']>3600: raise PermissionError()
            u['last']=now
            u['rate']=[v for v in u['rate'] if now-v<1]+[now]
            if len(u['rate'])>40: raise ValueError('Trop de requêtes')
            uid=u['id']
            who=u['name']
            if path=='/sync':
                u['ms']=max(0,min(60000,int(d.get('ms',0))))
                self.cv.wait_for(lambda:self.revision!=d.get('rev') or token not in self.users,timeout=1)
                if token not in self.users: raise PermissionError()
                caps=rights(u['roles'])
                state=self.state.copy()
                if 'text' not in caps:state.pop('textDesk',None)
                if 'rundown' in state:
                    allowed=list(departments) if 'run' in caps else [k for k,v in departments.items() if v in caps]
                    rows=[]
                    for row in state['rundown']['rows']:
                        item=dict(row,instructions={k:v for k,v in row['instructions'].items() if k in allowed})
                        if 'run' not in caps:item.pop('refs',None)
                        rows.append(item)
                    state['rundown']=dict(state['rundown'],rows=rows,departments=allowed)
                for key,cap in [('capture','record'),('titles','graphics'),('tracks','audio'),('sources','video'),('event','youtube')]:
                    if cap not in caps: state.pop(key,None)
                frames={k:v for k,v in self.frames.items() if k=='program' or caps & {'graphics','video'}}
                pictures={}
                if 'graphics' in caps:
                    if self.catalogID and d.get('catalogID')==self.catalogID:
                        for k in self.catalog:state.pop(k,None)
                    known=set(d.get('seen',[]))
                    pictures={k:v for k,v in self.pictures.items() if k not in known}
                else:
                    for k in ('logos','styles','motions','modes','checking','checkedText'):state.pop(k,None)
                if 'youtube' not in caps:state.pop('visibility',None)
                if not caps & {'video','graphics'}:
                    state.pop('previewName',None);state.pop('preview',None)
                return dict(rev=self.revision,catalogID=self.catalogID if 'graphics' in caps else None,pictures=pictures,uid=uid,tiles=self.tiles if 'video' in caps and d.get('images',True) else {},caps=sorted(caps),roles=u['roles'],state=state,
                            users=self.roster() if 'admin' in caps else [],profiles=list(roles) if 'admin' in caps else [],
                            locks=self.locks,events=list(self.events) if caps else [],frames=frames if d.get('images',True) else {},
                            name=self.config['name'],worker=self.workerStatus() if 'record' in caps else dict(on=self.plan.get('on',False)),server=time.time())
            caps=rights(u['roles'])
            if not caps and path in ('/chat','/voice'):raise PermissionError()
            if path=='/voice':
                if d.get('data'): self.media('ptt',d['data'],uid)
                return dict(serial=self.serial,blocks=[[key,data] for i,key,data,src,t in self.voice
                    if i>d.get('serial',self.serial) and src!=uid and now-t<0.7 and (key=='ptt' or 'audio' in caps and d.get('monitor'))])
            if path=='/ping': return dict(time=time.time())
            if path=='/leave':
                self.admin(dict(op='kick',id=uid),who);return {}
            if path=='/chat':
                msg=d['text'].strip()[:300]
                if msg:self.event(who,msg)
                return {}
            if path=='/worker':
                if 'record' not in caps: raise PermissionError()
                if self.worker and self.worker['id']!=uid and (self.plan.get('on') or now-self.worker['last']<8):
                    raise ValueError('Enregistreur déjà connecté')
                sources=d['sources']
                if not isinstance(sources,list) or len(sources)>64 or not all(isinstance(s,str) and len(s)<90 for s in sources): raise ValueError()
                u['kind']='ISO'
                self.worker=dict(id=uid,last=now,program=d.get('program') is True,sources=sources,status=str(d['status'])[:500],
                                 free=int(d['free']),rate=int(d['rate']))
                return dict(plan=self.plan,time=time.time())
            if path!='/cmd': raise ValueError('Requête inconnue')
            op=d['op']
            cap=permission.get(op)
            if op=='readyCue':cap=departments.get(d.get('department'))
            if cap not in caps: raise PermissionError()
            if cap=='admin':return self.admin(d,who)
            if self.locks.get(cap,uid)!=uid: raise ValueError('Commande verrouillée')
            if op=='capture':
                if not self.worker or now-self.worker['last']>8: raise ValueError('Poste ISO hors ligne')
                if self.plan.get('on',False)==d['on'] or type(d['on'])!=bool:raise ValueError('État modifié')
                if d['on']:
                    if not isinstance(d['ids'],list) or not d['ids'] or len(d['ids'])!=len(set(d['ids'])) or not set(d['ids'])<=set(self.worker['sources']):raise ValueError('Sélectionner les sources ISO')
                    self.plan=dict(on=True,ids=d['ids'],at=time.time()+2,name=self.config['name'],id=secrets.token_hex(6))
                else:self.plan=dict(on=False)
                self.event(who,'ISO · '+str(d['on']))
                return {}
            if any(p['cap']==cap for p in self.pending.values()):raise ValueError('Commande en cours')
            ticket=secrets.token_hex(8)
            p=dict(name=who,cap=cap,op=op,done=False)
            self.pending[ticket]=p
            d['operatorID']=uid
            emit(ticket=ticket,command=d,until=time.time()+2)
            if not self.cv.wait_for(lambda:p['done'],timeout=3):
                self.pending.pop(ticket,None)
                raise ValueError('Délai dépassé, vérifier l’état')
            if p['error']: raise ValueError(p['error'])
            return {}
    def workerStatus(self):
        if not self.worker:return {}
        return dict(self.worker,ids=self.plan.get('ids',[]),at=self.plan.get('at'),online=time.monotonic()-self.worker['last']<8,on=self.plan.get('on',False))

class Handler(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(self,*args):pass
    def reply(self,value,status=200):
        html=isinstance(value,bytes)
        data=value if html else json.dumps(value,ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header('Content-Type',('text/html' if html else 'application/json')+'; charset=utf-8')
        self.send_header('Cache-Control','no-store')
        self.send_header('Referrer-Policy','no-referrer')
        self.send_header('Content-Security-Policy',"default-src 'self'; img-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'")
        self.send_header('Content-Length',str(len(data)))
        self.end_headers()
        self.wfile.write(data)
        with room.cv:room.traffic+=len(data)
    def do_GET(self):
        if self.path=='/':self.reply(Path(__file__).with_name('desk.html').read_bytes())
        else:self.reply({},404)
    def do_POST(self):
        try:
            size=int(self.headers.get('Content-Length','0'))
            if not 0<size<=100000 or self.headers.get('Content-Type')!='application/json':raise ValueError()
            if self.headers.get('Origin',origin)!=origin: raise PermissionError()
            data=json.loads(self.rfile.read(size),parse_constant=lambda _:None)
            if not isinstance(data,dict):raise ValueError()
            json.dumps(data,allow_nan=False).encode('utf-8')
            json.dumps(data,ensure_ascii=False).encode('utf-8')
            result=room.request(self.path,data,self.headers.get('Authorization',''),self.client_address[0])
        except PermissionError:return self.reply({'error':'Session ou permission refusée'},403)
        except (ValueError,TypeError,KeyError,AttributeError,OverflowError,RecursionError) as e:
            return self.reply({'error':str(e)[:100] if type(e)==ValueError else 'Requête incorrecte'},400)
        self.reply(result)

class Server(ThreadingHTTPServer):
    def get_request(self):
        conn,addr=super().get_request()
        conn.settimeout(8)
        return self.context.wrap_socket(conn,server_side=True,do_handshake_on_connect=False),addr
    def handle_error(self,*args):pass

def main():
    global room,origin
    cfg=json.loads(sys.stdin.readline())
    host=cfg['host']
    if not ipaddress.IPv4Address(host).is_private or host=='0.0.0.0':raise ValueError('Adresse LAN requise')
    os.umask(0o077)
    folder=Path(cfg['folder'])
    for name in ['Caméras ISO','Audio multipiste','Program','Graphismes','Journaux']:
        (folder/name).mkdir(parents=True,exist_ok=True)
    room=Room(cfg)
    private=Path.home()/'Library/Application Support/Machari Broadcast/TLS'
    private.mkdir(parents=True,exist_ok=True)
    cert=private/(host+'.crt')
    key=private/(host+'.key')
    if not cert.exists() or not key.exists() or time.time()-cert.stat().st_mtime>80*86400:
        subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','90','-subj','/CN='+host,
            '-addext','subjectAltName=IP:'+host,'-keyout',str(key),'-out',str(cert)],check=True,stderr=subprocess.DEVNULL)
    srv=Server((host,cfg.get('port',8765)),Handler)
    srv.context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    srv.context.minimum_version=ssl.TLSVersion.TLSv1_2
    srv.context.load_cert_chain(cert,key)
    origin='https://%s:%s'%srv.server_address
    emit(url=origin,fingerprint=hashlib.sha256(ssl.PEM_cert_to_DER_cert(cert.read_text())).hexdigest(),cert=str(cert))
    threading.Thread(target=srv.serve_forever,daemon=True).start()
    def heartbeat():
        while True:
            time.sleep(1)
            with room.cv:
                for u in list(room.users.values()):
                    if time.monotonic()-u['last']>3600:room.admin(dict(op='kick',id=u['id']),'Système')
                users=room.roster()
                emit(users=users,bytes=room.traffic,worker=room.workerStatus(),free=shutil.disk_usage(folder).free,
                     events=list(room.events)[-10:])
                room.traffic=0
    threading.Thread(target=heartbeat,daemon=True).start()
    for line in sys.stdin:
        d=json.loads(line)
        if 'pcm' in d:
            with room.cv:room.media('monitor',d['pcm'],'master')
        else:
            try: room.parent(d)
            except ValueError as exc: emit(error=str(exc))
if __name__=='__main__':main()
