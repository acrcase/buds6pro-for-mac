const fs=require('fs')
const vm=require('vm')
const assert=require('assert')
let onPort, fromPlayer, native, listener, remote, updated, received, paused=0, next=0, back=0
const host={onMessage:{addListener(f){remote=f}},onDisconnect:{addListener(){}},postMessage(m){received=m},disconnect(){}}
vm.runInNewContext(fs.readFileSync('YouTube/worker.js','utf8'), {chrome:{runtime:{onConnect:{addListener(f){onPort=f}},connectNative(name){assert.equal(name,'local.buds6proformac.youtube');return host}}}})
const service={name:'youtube',sender:{url:'https://www.youtube.com/watch?v=abcdefghijk',tab:{}},onMessage:{addListener(f){fromPlayer=f}},onDisconnect:{addListener(){}},postMessage(msg){listener(msg)}}
const port={onMessage:{addListener(f){listener=f}},onDisconnect:{addListener(){}},postMessage(m){fromPlayer(m)},disconnect(){}}
const video={paused:false,duration:175,currentTime:0,addEventListener(){},pause(){paused+=1},play(){return Promise.resolve()}}
const root={};root.top=root;root.addEventListener=()=>{}
const doc={addEventListener(){},title:'Demo - YouTube',querySelector(s){
 if(s.includes('video'))return video
 if(s.includes('next-button'))return {click(){next+=1}}
 if(s.includes('previous-button'))return {offsetWidth:25,click(){back+=1}}
 return null
}}
vm.runInNewContext(fs.readFileSync('YouTube/player.js','utf8'),{URL,location:{href:service.sender.url},window:root,document:doc,setInterval(){},clearInterval(){},setTimeout(){},chrome:{runtime:{connect(){onPort(service);return port}}}})
assert.equal(received.title,'Demo')
assert(received.playing)
for(const action of ['PlPs','Next','Prev'])remote({action})
assert.equal(paused,1);assert.equal(next,1);assert.equal(back,1)
console.log('YouTube fixtures OK')
remote({action:"Seek",id:"abcdefghijk",seconds:122.75})
assert.equal(video.currentTime,122.75)
remote({action:"Seek",id:"abcdefghijk",seconds:18})
assert.equal(video.currentTime,18)
for (const [id,seconds] of [["abcdefghijk",-3],["abcdefghijk",175],["wrongvideo1",80],["abcdefghijk",Infinity]]) {
  remote({action:"Seek",id,seconds})
  assert.equal(video.currentTime,18)
}
console.log('Forward, backward and invalid seeks OK')
