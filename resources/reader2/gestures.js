// A cancelled touch stream (OS takeover, long press or pinch) never turns a page.
export function bindGestures(doc,renderer) {
    let start,hold,suppress=false
    const cancel=()=>{ clearTimeout(hold); start=null }
    doc.addEventListener('touchcancel',cancel,{passive:true})
    doc.addEventListener('touchstart',e=>{
        cancel()
        suppress=false
        if(e.touches.length!==1) return
        start=e.touches[0]
        if(e.target.localName==='img') hold=setTimeout(()=>{
            cancel()
            suppress=true
            renderer.host.dispatchEvent(new CustomEvent('click-image',{detail:e.target.src}))
        },500)
    },{passive:true})
    doc.addEventListener('touchmove',e=>{
        clearTimeout(hold)
        if(e.touches.length!==1) cancel()
    },{passive:true})
    doc.addEventListener('touchend',e=>{
        const from=start
        cancel()
        if(!from || e.touches.length || !doc.getSelection()?.isCollapsed) return
        const to=e.changedTouches[0]
        const dx=to.screenX-from.screenX,dy=to.screenY-from.screenY
        if(renderer.scrolled) {
            const root=doc.documentElement
            if(Math.abs(dy)>65 && Math.abs(dy)>Math.abs(dx) &&
                (dy>0?root.scrollTop<=0:root.scrollTop+root.clientHeight>=root.scrollHeight-1))
                renderer.step(dy>0?-1:1)
        } else if(Math.abs(dx)>45 && Math.abs(dx)>Math.abs(dy)*1.4) {
            suppress=true
            renderer.step((dx<0?1:-1)*(renderer.host.book.dir==='rtl'?-1:1))
        }
    },{passive:true})
    doc.addEventListener('click',e=>{
        if(suppress){suppress=false;e.preventDefault();e.stopImmediatePropagation()}
    },true)
    let last=0
    doc.addEventListener('wheel',e=>{
        if(e.ctrlKey || !e.deltaY) return
        const root=doc.documentElement
        if(renderer.scrolled && (e.deltaY<0?root.scrollTop>0:root.scrollTop+root.clientHeight<root.scrollHeight-1)) return
        e.preventDefault()
        if(performance.now()-last<240) return
        last=performance.now()
        renderer.step(Math.sign(e.deltaY))
    },{passive:false})
}
