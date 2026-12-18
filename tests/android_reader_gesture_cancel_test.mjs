import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'

const source=await readFile(new URL('../resources/reader2/gestures.js',import.meta.url),'utf8')
const {bindGestures}=await import('data:text/javascript;base64,'+Buffer.from(source).toString('base64'))
const doc=new EventTarget()
let selected=false, holds=0
doc.getSelection=()=>({isCollapsed:!selected})
doc.documentElement={scrollTop:50,clientHeight:200,scrollHeight:500}
const turns=[]
const renderer={host:new EventTarget(),step:n=>turns.push(n)}
renderer.host.book={dir:'ltr'}
renderer.host.addEventListener('click-image',()=>holds++)
bindGestures(doc,renderer)
function touch(kind,x,y,count=1) {
    const event=new Event('touch'+kind)
    const point={screenX:x,screenY:y}
    Object.assign(event,{touches:['cancel','end'].includes(kind)?[]:Array(count).fill(point),changedTouches:[point]})
    doc.dispatchEvent(event)
}
function swipe() {touch('start',200,20);touch('end',40,20)}
touch('start',200,20)
touch('cancel',60,20)
touch('end',40,20)
touch('start',200,20)
touch('start',200,20,2)
touch('end',40,20)
touch('start',200,20)
touch('end',40,300)
selected=true
swipe()
selected=false
assert.deepEqual(turns,[])
swipe()
assert.deepEqual(turns,[1])
renderer.host.book.dir='rtl'
swipe()
assert.deepEqual(turns,[1,-1])
renderer.scrolled=true
touch('start',30,150)
touch('end',30,20)
assert.equal(turns.length,2)
doc.documentElement.scrollTop=300
touch('start',30,150)
touch('cancel',30,20)
touch('end',30,20)
assert.equal(turns.length,2)
touch('start',30,150)
touch('end',30,20)
assert.equal(turns.length,3)
doc.localName='img'
const wait=()=>new Promise(r=>setTimeout(r,550))
for(const kind of ['cancel','move','end','start']) {
    touch('start',30,10)
    touch(kind,30,10,2)
}
await wait()
assert.equal(holds,0)
touch('start',30,10)
await wait()
assert.equal(holds,1)
const click=new Event('click',{cancelable:true})
doc.dispatchEvent(click)
assert.ok(click.defaultPrevented)
console.log('ANDROID_READER_GESTURE_CANCEL_OK')
