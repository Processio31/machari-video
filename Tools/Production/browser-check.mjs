// Only drives a disposable headless browser and the loopback debug server spawned below.
import {spawn,execFileSync} from 'node:child_process'
import {mkdtempSync,existsSync,readFileSync,writeFileSync,rmSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {setTimeout as wait} from 'node:timers/promises'
import assert from 'node:assert/strict'
const dir=mkdtempSync(join(tmpdir(),'machari-check-'))
const app=spawn('.build/debug/CueVideo',[],{env:{...process.env,MACHARI_TEST_ROOM:dir},stdio:'inherit'})
let chrome
async function until(test){
 for(let i=0;i<100;i++){if(await test())return;await wait(150)}
 throw Error('Timeout: '+test)
}
try{
 await until(()=>existsSync(join(dir,'test.json')))
 const {url,cert,codes}=JSON.parse(readFileSync(join(dir,'test.json')))
 assert.equal(new URL(url).hostname,'127.0.0.1')
 const pub=execFileSync('openssl',['x509','-pubkey','-noout','-in',cert])
 const der=execFileSync('openssl',['pkey','-pubin','-outform','der'],{input:pub})
 const pin=(await import('node:crypto')).createHash('sha256').update(der).digest('base64')
 chrome=spawn('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',['--headless=new','--disable-background-networking','--no-first-run','--user-data-dir='+join(dir,'profile'),'--ignore-certificate-errors-spki-list='+pin,'--remote-debugging-pipe','about:blank'],{stdio:['ignore','ignore','ignore','pipe','pipe']})
 let seq=0,buf=''
 const requests=new Map()
 chrome.stdio[4].setEncoding('utf8')
 chrome.stdio[4].on('data',data=>{
  buf+=data;let i
  while((i=buf.indexOf('\0'))>=0){
   const msg=JSON.parse(buf.slice(0,i));buf=buf.slice(i+1)
   if(requests.has(msg.id)){requests.get(msg.id)(msg);requests.delete(msg.id)}
   if(msg.method==='Runtime.exceptionThrown')console.log(msg.params.exceptionDetails.exception?.description)
  }
 })
 function call(method,params={},sessionId){
  return new Promise((resolve,reject)=>{
   const id=++seq,timer=setTimeout(()=>reject(Error(method)),8000)
   requests.set(id,m=>{clearTimeout(timer);if(m.error)reject(Error(m.error.message));else resolve(m.result)})
   chrome.stdio[3].write(JSON.stringify({id,method,params,sessionId})+'\0')
  })
 }
 async function page(index){
  const {targetId}=await call('Target.createTarget',{url:'about:blank'})
  const {sessionId}=await call('Target.attachToTarget',{targetId,flatten:true})
  const run=async expression=>{
   const r=await call('Runtime.evaluate',{expression,userGesture:true,returnByValue:true,awaitPromise:true},sessionId)
   if(r.exceptionDetails)throw Error(r.exceptionDetails.exception?.description)
   return r.result.value
  }
  run.front=()=>call('Page.bringToFront',{},sessionId)
  run.mouse=(type,x,y)=>call('Input.dispatchMouseEvent',{type,x,y,button:'left',buttons:type==='mouseReleased'?0:1,clickCount:1},sessionId)
  run.capture=async(width,height,file)=>{
   await call('Emulation.setDeviceMetricsOverride',{width,height,mobile:false,deviceScaleFactor:1},sessionId)
   await wait(300)
   const {data}=await call('Page.captureScreenshot',{format:'png'},sessionId)
   writeFileSync(file,Buffer.from(data,'base64'))
  }
  await call('Runtime.enable',{},sessionId)
  await call('Page.navigate',{url:url+'/#'+codes[index]},sessionId)
  await until(()=>run("!!document.querySelector('#operator')"))
  await run("document.querySelector('#operator').value='Test"+index+"';document.querySelector('form button').click()")
  await until(()=>run("document.querySelector('main img')?.naturalWidth===384"))
  return run
 }
 const [control,observer,graphics,director,sound,recorder,text,manager]=await Promise.all([0,1,2,3,4,5,6,7].map(page))
 for(const [client,count] of [[director,2],[sound,1],[recorder,1],[observer,1]]){
  assert.equal(await client("document.querySelectorAll('figure').length"),count)
  assert.equal(await client("document.querySelectorAll('#library').length"),0)
 }
 assert.equal(await observer("!!s.capture||!!s.sources||!!s.tracks||!!s.titles"),false)
 assert.equal(await recorder("!!s.tracks||!!s.sources||!!s.titles"),false)
 assert.equal(await sound("!!s.capture||!!s.sources||!!s.titles"),false)
 assert.equal(await director("!!s.tracks||!!s.capture||!!s.titles"),false)
 assert.equal(await sound("document.querySelectorAll('.strip').length===s.tracks.length"),true)
 assert.equal(await text("s.textDesk.chapters.length"),114)
 assert.equal(await manager("!!s.textDesk"),false)
 assert.equal(await observer("api('cmd',{op:'textCue',task:'send',version:0}).then(()=>false,()=>true)"),true)
 assert.equal(await text("api('cmd',{op:'readyCue',department:'Son',task:'Prêt',id:s.rundown.rows[0].id,version:s.rundown.version}).then(()=>false,()=>true)"),true)
 await text("api('cmd',{op:'textCue',version:s.textDesk.version,task:'passage',chapter:2,start:3,end:6})")
 await until(()=>text("s.textDesk.index===3"))
 await text("api('cmd',{op:'textCue',version:s.textDesk.version,task:'send',follow:true})")
 await until(()=>text("s.textDesk.active"))
 await text("api('cmd',{op:'textCue',version:s.textDesk.version,task:'next'})")
 await until(()=>control("s.textDesk.index===4 && s.textDesk.lines[0]===s.textDesk.air[0]"))
 await text("api('cmd',{op:'readyCue',department:'Live Text',task:'Prêt',id:s.rundown.rows[0].id,version:s.rundown.version})")
 await until(()=>manager("s.rundown.rows[0].ready['Live Text']==='Prêt'"))
 await manager("api('cmd',{op:'runCue',version:s.rundown.version,id:s.rundown.rows[0].id,task:'Démarrer',override:true})")
 await until(()=>observer("s.rundown.active===s.rundown.rows[0].id"))
 await text("api('cmd',{op:'textCue',version:s.textDesk.version,task:'remove'})")
 await until(()=>control("!s.textDesk.active"))
 console.log('OK · préparation et suivi Live Text, conducteur synchronisé, validation par rôle')
 await director.front()
 await director("window.originalMonitor=document.querySelector('figure.program');window.shelf=document.querySelector('.tiles');workspace.detach('Program')")
 assert.equal(await director("floats.has('Program')"),false)
 const coords=await director("(()=>{const t=document.querySelector('.dockLeaf nav button').getBoundingClientRect(),r=$('modular').getBoundingClientRect();return [t.x+10,t.y+10,r.right-6,r.y+r.height/2]})()")
 await director.mouse('mousePressed',coords[0],coords[1])
 await director.mouse('mouseMoved',coords[2],coords[3])

 await until(()=>director("!$('dockHint').hidden"))
 await director.mouse('mouseReleased',coords[2],coords[3])
 assert.equal(await director("workspace.state().tree.b.names[0]"),'Sources')
 const [sx,sy]=await director("(()=>{const t=[...document.querySelectorAll('.dockLeaf nav button')].find(t=>t.textContent==='Sources').getBoundingClientRect();return [t.x+10,t.y+10]})()")
 await director.mouse('mousePressed',sx,sy)
 await director.mouse('mouseMoved',coords[2]+65,sy)
 await director.mouse('mouseReleased',coords[2]+65,sy)
 await until(()=>director("floats.has('Sources')"))
 assert.equal(await director("floats.get('Sources')?.document.contains(shelf)"),true)
 await director("floats.get('Sources').close()")
 await until(()=>director("document.contains(shelf)"))
 assert.equal(await director("document.querySelector('figure.program')===originalMonitor"),true)
 await director("[...$('displayList').children].find(b=>b.textContent==='Réinitialiser').click()")
 await graphics("workspace.focus('O1')")
 assert.equal(await graphics("workspace.state().tree.b.names[0]"),'O1')
 assert.equal(await director("JSON.stringify(workspace.state().tree).includes('O1')"),false)
 await graphics("document.querySelector('#displayList button:nth-child(3)').click()")
 console.log('OK · fenêtre séparée, déplacement souris, retour des sources et moniteur fixe et disposition par opérateur')
 await recorder("let bits=[...document.querySelectorAll('select')].find(x=>x.value==='24');bits.value='16';bits.dispatchEvent(new Event('change'));[...document.querySelectorAll('button')].find(b=>b.textContent.startsWith('Appliquer aux')).click()")
 await until(()=>control("s.capture.bits===16"))
 await recorder("window.confirm=()=>true;[...document.querySelectorAll('button')].find(b=>b.textContent==='Démarrer Audio WAV').click()")
 await until(()=>observer('s.wav'))
 await recorder("[...document.querySelectorAll('button')].find(b=>b.textContent==='Arrêter Audio WAV').click()")
 await until(()=>control('!s.wav'))
 await sound("const gain=document.querySelector('.processor input');gain.value=-6;gain.dispatchEvent(new Event('change'))")
 await until(()=>control('s.tracks[0].mix.gain===-6'))
 console.log('OK · séparation des huit postes, réglage gain, changement de profondeur et démarrage/arrêt WAV')
 await until(()=>graphics("pictures.size>=2 && document.querySelectorAll('.card').length>=33"))
 assert.equal(await graphics("document.querySelectorAll('.mix,.tiles,.take').length"),0)
 assert.equal(await graphics("document.querySelectorAll('figure').length"),2)
 assert.equal(await graphics("document.querySelectorAll('.channels button').length"),4)
 assert.equal(await observer("!!s.titles || pictures.size>0"),false)
 await graphics("document.querySelector('.card .peek, .card .actions button').click()")
 await until(()=>graphics("s.checking===s.titles[0].id"))
 await graphics("document.querySelector('.card .actions button').click()")
 await until(()=>graphics("!s.checking"))
 assert.equal(await observer("document.querySelectorAll('main img').length"),1)
 assert.equal(await control("document.querySelectorAll('main img').length"),2)
 const press=async (name,client=control)=>{await client("[...document.querySelectorAll('button')].find(x=>x.textContent==="+JSON.stringify(name)+").click()")}
 await press('Plan test',director)
 await until(()=>control("s.previewName==='Plan test'"))
 await until(()=>director("s.previewName==='Plan test'"))
 await director("document.querySelector('#rail input').value=1.5")
 await press('Tester',director)
 await until(()=>director('s.rehearsal'))
 assert.notEqual(await observer("s.programName"),'Plan test')
 await until(()=>director('!s.rehearsal'))
 await press('CUT',director)
 await until(()=>observer("s.programName==='Plan test'"))
 await press('MUTE',sound)
 await until(()=>control('s.tracks[0].mix.mute===1'))
 await control("let titleField=document.querySelector('#graphic-title');titleField.value='TEST';titleField.dispatchEvent(new Event('input'))")
 await press('Diffuser')
 await until(()=>observer("s.slots[0].text==='TEST'"))
 await control("document.querySelector('input[placeholder]').closest('body').querySelector('[placeholder=\"Nom de la scène\"]').value='Duo'")
 await press('Créer en Preview')
 await until(()=>control("s.previewName==='Duo'"))
 await graphics("let fieldTitle=document.querySelector('#graphic-title');fieldTitle.value='Version B';fieldTitle.dispatchEvent(new Event('input'));[...document.querySelectorAll('#editor button')].find(x=>x.textContent==='Enregistrer').click()")
 await until(()=>control("s.titles[0].text==='Version B'"))
 assert.equal(await observer("s.slots[0].text"),'TEST')
 const count=await graphics('s.titles.length')
 await graphics("document.querySelector('.card .star').click()")
 await until(()=>control("s.titles[0].favorite"))
 await graphics("document.querySelectorAll('.channels button')[2].click();document.querySelector('.card .actions .end').click()")
 await until(()=>control("s.slots[2].text==='Version B'"))
 await graphics("document.querySelector('.statusline .red').click()")
 await until(()=>control("s.slots[2].id===''"))
 await graphics("document.querySelectorAll('.channels button')[0].click();document.querySelector('.card .star').click()")
 await until(()=>control("!s.titles[0].favorite"))
 await graphics("[...document.querySelectorAll('.card button')].find(x=>x.textContent==='Dupliquer').click()")
 await until(()=>control("s.titles.length==="+(count+1)))
 await until(()=>graphics("selected===s.titles[0].id&&s.titles[0].name.endsWith('copie')"))
 await graphics("window.confirm=()=>true;[...document.querySelectorAll('#editor button')].find(x=>x.textContent==='Supprimer').click()")
 await until(()=>control("s.titles.length==="+count))
 await graphics("const model=document.querySelector('.tools select');model.value='4';model.dispatchEvent(new Event('change'))")
 await until(()=>control("s.titles.length==="+(count+1)))
 await until(()=>graphics("selected===s.titles[0].id&&s.titles[0].name==='Conférence'"))
 await graphics("[...document.querySelectorAll('#editor button')].find(x=>x.textContent==='Supprimer').click()")
 await until(()=>graphics("s.titles.length==="+count))
 assert.equal(await observer("s.slots[0].text"),'TEST')
 console.log('OK · bibliothèque, favoris, O3, retrait, création, copie, suppression et protection du direct')
 if(process.env.MACHARI_PREVIEWS){
  for(const [client,label] of [[director,'realisation'],[sound,'son'],[recorder,'enregistrement'],[observer,'observation'],[text,'text'],[manager,'rundown']]){
   await client.capture(1440,880,join(process.env.MACHARI_PREVIEWS,label+'.png'))
  }
  await graphics.capture(1500,930,join(process.env.MACHARI_PREVIEWS,'habillage.png'))
  await control.capture(1500,930,join(process.env.MACHARI_PREVIEWS,'studio.png'))
  await graphics.capture(430,860,join(process.env.MACHARI_PREVIEWS,'mobile.png'))
 }
 console.log('OK · huit onglets réels, droits, moniteurs, Preview, CUT, mixage, overlay')
 writeFileSync(join(dir,'finished'),'')
 await until(()=>app.exitCode!==null)
 assert.equal(app.exitCode,0)
 await call('Browser.close')
}finally{
 if(app.exitCode===null)app.kill()
 if(chrome&&chrome.exitCode===null)chrome.kill()
 await wait(400)
 rmSync(dir,{force:true,recursive:true,maxRetries:3})
}
