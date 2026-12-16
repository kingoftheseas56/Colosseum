// Read Along motion. Host supplies live DOM ranges and the media clock.
// Overlay lives in the section document. Never split a text node or rewrite the EPUB.
function createProseMotion(doc, layer, anime) {
  const win=doc.defaultView, registry=win.CSS.highlights
  const reduced=win.matchMedia('(prefers-reduced-motion: reduce)')
  const style=doc.createElementNS('http://www.w3.org/1999/xhtml','style')
  style.textContent='::highlight(ra-hidden){color:transparent} ::highlight(ra-focus){color:var(--ink)} ::highlight(ra-rest){color:var(--dim)}'
  doc.head.append(style)
  let key=null, timeline=null, lastLine=null, draw=null
  function clear(){
    timeline?.cancel(); timeline=null; draw=null;key=null
    for(const n of ['ra-hidden','ra-focus','ra-rest'])registry.delete(n)
    layer.replaceChildren()
  }
  function mark(name,ranges){registry.set(name,new win.Highlight(...ranges))}
  function label(r){
    const box=r.getBoundingClientRect(),origin=layer.getBoundingClientRect(),s=win.getComputedStyle(r.startContainer.parentElement)
    const el=doc.createElementNS('http://www.w3.org/1999/xhtml','span')
    el.textContent=r.toString()
    Object.assign(el.style,{position:'absolute',whiteSpace:'pre',left:box.left-origin.left+'px',top:box.top-origin.top+'px',fontFamily:s.fontFamily,fontSize:s.fontSize,fontWeight:s.fontWeight,fontStyle:s.fontStyle,letterSpacing:s.letterSpacing,lineHeight:box.height+'px',color:'var(--ink)',transformOrigin:'50% 62%'})
    layer.append(el);return el
  }
  function paint(o){
    const {id,effect,word,neighbours,sentence,body,progress,jump}=o
    if(key!==id){
      clear();key=id
      const x={p:0,pulse:0,slide:0}
      timeline=anime.animate(x,{p:{to:1,ease:'linear'},slide:{to:1,ease:'out(3)'},pulse:[{to:1,duration:320,ease:'out(3)'},{to:0,duration:680,ease:'inOut(2)'}],duration:1000,autoplay:false})
      const range=word.getBoundingClientRect(),origin=layer.getBoundingClientRect()
      if(effect==='Underline'){
        const next={x:range.x-origin.x,y:range.bottom-origin.y+2,w:range.width}
        const prev=(!jump&&lastLine&&Math.abs(lastLine.y-next.y)<4)?lastLine:next
        lastLine=next
        const line=doc.createElementNS('http://www.w3.org/1999/xhtml','div')
        Object.assign(line.style,{position:'absolute',top:next.y+'px',left:0,height:'2px',borderRadius:'2px',background:'var(--ink)'})
        layer.append(line)
        draw=()=>{const t=Math.min(1,x.slide*1.24);line.style.width=(prev.w+(next.w-prev.w)*t)+'px';line.style.transform='translateX('+(prev.x+(next.x-prev.x)*t)+'px)'}
      }else if(effect==='Focus'){
        const before=doc.createRange(),after=doc.createRange()
        before.selectNodeContents(body);before.setEnd(sentence.startContainer,sentence.startOffset)
        after.selectNodeContents(body);after.setStart(sentence.endContainer,sentence.endOffset)
        mark('ra-rest',[before,after]);mark('ra-focus',[sentence])
        const el=label(word);mark('ra-hidden',[word]);registry.get('ra-hidden').priority=2
        draw=()=>{el.style.textShadow='0 0 '+(1+5*x.pulse)+'px var(--glow)';el.style.webkitTextStroke='.025em var(--ink)'}
      }else{
        const entries=effect==='Ripple'?neighbours:[{range:word,offset:0}]
        mark('ra-hidden',entries.map(v=>v.range))
        const els=entries.map(v=>({el:label(v.range),offset:v.offset}))
        const el=els.find(v=>v.offset===0).el
        if(effect==='Ink'){
          el.style.padding='0 .09em';el.style.marginLeft='-.09em';el.style.borderRadius='.12em'
          const base=el.cloneNode(true);base.style.background='var(--wash)';el.before(base)
          el.style.background='var(--ink)';el.style.color='var(--paper)'
          draw=()=>{el.style.clipPath='inset(0 '+(100-100*x.p)+'% 0 0)'}
        }else if(effect==='Typewriter'){
          const letters=Array.from(el.textContent);el.textContent=''
          const chars=letters.map(c=>{const ch=doc.createElementNS('http://www.w3.org/1999/xhtml','span');ch.textContent=c;el.append(ch);return ch})
          draw=()=>chars.forEach((ch,i)=>{const active=Math.min(chars.length-1,Math.floor(x.p*chars.length));ch.style.opacity=i>active?.28:1;ch.style.textDecoration=i===active?'underline':'none'})
        }else if(effect==='Ripple'){
          draw=()=>els.forEach(({el,offset})=>{
            const wave=Math.max(0,1-Math.abs(offset-x.p)/1.85)
            el.style.transform='translateY('+(-.19*wave*wave)+'em)'
            el.style.opacity=.7+.3*wave
          })
        }else if(effect==='Breathe'){
          const max=Math.min(.21,12/Math.max(range.width,1))
          draw=()=>el.style.transform='scale('+(1+max*(.32+.68*x.pulse))+')'
        }else{
          draw=()=>{el.style.transform='translateY('+(-.19-.12*x.pulse)+'em)';el.style.textShadow='0 .22em .28em var(--glow)'}
        }
      }
    }
    timeline.seek(reduced.matches?400:Math.max(0,Math.min(999,progress*1000)));draw?.()
  }
  return {paint,clear,dispose(){clear();style.remove()}}
}

// The EPUB keeps its original text nodes and offsets. A shadow layer outside
// the body isolates animated copies from publisher rules and canonical walks.
function createNarrationLayer(doc, anime) {
  const host = doc.createElementNS('http://www.w3.org/1999/xhtml', 'div')
  host.setAttribute('aria-hidden', 'true')
  host.style.cssText = 'position:absolute!important;inset:0!important;pointer-events:none!important;user-select:none;z-index:2147483646'
  doc.documentElement.append(host)
  const layer = doc.createElementNS('http://www.w3.org/1999/xhtml', 'div')
  layer.style.cssText = 'position:absolute;inset:0'
  host.attachShadow({mode:'closed'}).append(layer)
  const motion = createProseMotion(doc, layer, anime)
  let frame, current, elapsed, started

  function neighbours(word) {
    const result = [{range:word, offset:0}]
    const node = word.startContainer
    if (node !== word.endContainer || node.nodeType !== 3) return result
    const start = Math.max(0, word.startOffset - 100)
    const end = word.endOffset + 100
    const nearby = Array.from(node.data.slice(start, end).matchAll(/\S+/gu))
    const i = nearby.findIndex(m => start+m.index <= word.startOffset &&
      start+m.index+m[0].length > word.startOffset)
    if (i < 0) return result
    for (const offset of [-2,-1,1,2]) {
      const m = nearby[i+offset]
      if (!m) continue
      const range = doc.createRange()
      range.setStart(node, start+m.index)
      range.setEnd(node, start+m.index+m[0].length)
      if (range.getClientRects().length === 1) result.push({range,offset})
    }
    return result
  }

  function tick() {
    const time = elapsed + (current.paused ? 0 : performance.now() - started)
    current.progress = Math.min(1, time / current.duration)
    motion.paint(current)
    if (!current.paused && current.progress < 1) frame = requestAnimationFrame(tick)
  }
  function show(next) {
    if (current?.id === next.id && current.paused === next.paused) return
    cancelAnimationFrame(frame)
    const now = performance.now()
    if (current?.id === next.id) {
      if (!current.paused) elapsed += now - started
    } else {
      elapsed = next.paused ? next.duration * .4 : 0
      if (next.effect === 'Ripple') next.neighbours = neighbours(next.word)
    }
    started = now
    current = next
    tick()
  }
  return {doc,show,dispose() {
    cancelAnimationFrame(frame)
    motion.dispose()
    host.remove()
  }}
}
