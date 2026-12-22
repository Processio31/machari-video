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
   const r=await call('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true},sessionId)
   if(r.exceptionDetails)throw Error(r.exceptionDetails.exception?.description)
   return r.result.value
  }
  await call('Runtime.enable',{},sessionId)
  await call('Page.navigate',{url:url+'/#'+codes[index]},sessionId)
  await until(()=>run("!!document.querySelector('#operator')"))
  await run("document.querySelector('#operator').value='Test"+index+"';document.querySelector('form button').click()")
  await until(()=>run("document.querySelector('main img')?.naturalWidth===384"))
  return run
 }
 const [control,observer]=await Promise.all([page(0),page(1)])
 assert.equal(await observer("document.querySelectorAll('main img').length"),1)
 assert.equal(await control("document.querySelectorAll('main img').length"),2)
 const press=async name=>{await control("[...document.querySelectorAll('button')].find(x=>x.textContent==="+JSON.stringify(name)+").click()")}
 await press('Plan test')
 await until(()=>control("s.previewName==='Plan test'"))
 await press('CUT')
 await until(()=>observer("s.programName==='Plan test'"))
 await press('MUTE')
 await until(()=>control('s.tracks[0].mix.mute===1'))
 await control("document.querySelector('#graphic-title').value='TEST'")
 await press('Diffuser')
 await until(()=>observer("s.slots[0].text==='TEST'"))
 await control("document.querySelector('details input[type=text]').value='Duo'")
 await press('Créer en Preview')
 await until(()=>control("s.previewName==='Duo'"))
 console.log('OK · deux onglets réels, droits, moniteurs, Preview, CUT, mixage, overlay')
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
