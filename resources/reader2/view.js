// The shell owns persistence. Each open owns its frames, navigation generation
// and resource URLs. EPUB CFIs address the original section's body tree.
import {CFI} from './vendor/core.js'
import {bindGestures} from './gestures.js'

const clamp=(n,max)=>Math.max(0,Math.min(n,max))
const event=(target,name,detail)=>target.dispatchEvent(new CustomEvent(name,{detail}))
const nodes=doc=>{
    const walker=doc.createTreeWalker(doc.body,NodeFilter.SHOW_TEXT)
    const list=[]
    for(let n; (n=walker.nextNode());)
        if(n.data.trim() && !n.parentElement.closest('style,script,[hidden]')) list.push(n)
    return list
}
function span(node,start,end) {
    const r=node.ownerDocument.createRange()
    r.setStart(node,start)
    r.setEnd(node,end)
    return r
}

// CSS Highlights keep the text tree intact for selection, CFIs and canonical audio offsets.
export class Overlayer {
    static highlight='highlight'
    static underline='underline'
    static squiggly='squiggly'
    static strikethrough='strikethrough'
    constructor(doc) {
        this.doc=doc
        this.element=doc.createElement('span')
        this.element.hidden=true
        this.items=new Map()
    }
    add(key,range,kind,{color}) {
        this.remove(key)
        const doc=this.doc, w=doc.defaultView
        if(!w) return
        const marks=[]
        const name='mark'+(++Overlayer.serial)
        const style=doc.createElement('style')
        const rule=style.style
        if(kind==='highlight') rule.backgroundColor=color
        else rule.textDecoration=(kind==='strikethrough'?'line-through':kind==='squiggly'?'underline wavy':'underline')+' '+color
        doc.head.append(style)
        style.sheet.insertRule('::highlight('+name+'){'+rule.cssText+'}')
        if(w.CSS.highlights) w.CSS.highlights.set(name,new w.Highlight(range))
        else {
            for(const box of range.getClientRects()) {
                const mark=doc.createElement('div')
                mark.style.cssText='position:absolute;pointer-events:none;left:'+(box.left+w.scrollX)+'px;top:'+(box.top+w.scrollY)+'px;width:'+box.width+'px;height:'+box.height+'px'
                mark.style.backgroundColor=color
                marks.push(mark)
                this.element.append(mark)
                this.element.hidden=false
            }
        }
        this.items.set(key,{style,name,range,marks})
    }
    static serial=0
    remove(key) {
        const old=this.items.get(key)
        if(!old) return
        this.doc.defaultView?.CSS.highlights?.delete(old.name)
        old.marks.forEach(mark=>mark.remove())
        old.style.remove()
        this.items.delete(key)
    }
}

class PageFrame extends HTMLElement {
    constructor() {
        super()
        this.attachShadow({mode:'open'})
        this.shadowRoot.innerHTML='<style>:host{display:flex;width:100%;height:100%;overflow:hidden}div{flex:1 1 0;min-width:0}iframe{border:none;height:100%;width:100%}</style>'
        this.contents=[]
        this.page=0
        this.pages=1
        this.generation=0
    }
    get scrolled(){return this.getAttribute('flow')==='scrolled' && !this.host.isFixedLayout}
    get spread(){return this.host.book.rendition?.spread}
    get paired(){return this.host.isFixedLayout && this.spread!=='none' && this.clientWidth>this.clientHeight}
    getSpreadOf(section) {
        const index=this.host.book.sections.indexOf(section)
        const left=(index%2===1)!==(this.host.book.dir==='rtl')
        return {side:left?'left':'right'}
    }
    getContents(){return this.contents}
    setStyles(css) {
        this.css=css
        this.relayout()
    }
    relayout() {
        if(!this.contents.length || this.pendingIndex!=null) return
        if(this.deferred && this.host.isFixedLayout) return this.position(this.deferred.anchor)
        const loc=this.host.lastLocation?.cfi
        if(this.host.isFixedLayout) {
            if(this.wasPaired && !this.paired) {
                for(const item of this.contents) if(item.index!==this.index) item.frame.parentElement.remove()
                this.contents=this.contents.filter(item=>item.index===this.index)
                this.wasPaired=false
            } else if(!this.wasPaired && this.paired) this.goTo({index:this.index})
            return
        }
        this.layout(this.contents[0].doc)
        if(this.deferred) return this.position(this.deferred.anchor)
        this.position(loc?this.host.resolveNavigation(loc)?.anchor:null)
    }
    layout(doc) {
        const w=doc.defaultView
        if(!w.innerWidth || !w.innerHeight) return
        const top=parseInt(this.getAttribute('top-margin'))||0
        const bottom=parseInt(this.getAttribute('bottom-margin'))||0
        let pad=Math.round(w.innerWidth*(parseFloat(this.getAttribute('gap'))||0)/200)
        const columns=Number(this.getAttribute('max-column-count'))||1
        const h=Math.max(1,w.innerHeight-top-bottom)
        const width=this.getAttribute('max-inline-size')||'none'
        if(!this.scrolled && columns===1 && parseInt(width)>0) pad=Math.max(pad,Math.round((w.innerWidth-parseInt(width))/2))
        const style=doc.createElement('style')
        this.sheet?.remove()
        this.sheet=style
        style.textContent=(this.css||'')+'\n'+
            'html{overflow:'+(this.scrolled?'auto':'hidden')+'!important;margin:0!important;padding:0!important;scrollbar-width:none}'+
            'body{box-sizing:border-box!important;margin:'+top+'px auto '+bottom+'px!important;padding:0 '+pad+'px!important;'+
            (this.scrolled?'max-width:'+width+'!important;':'width:100%!important;height:'+h+'px!important;column-count:'+columns+'!important;column-gap:'+pad*2+'px!important;column-fill:auto!important;')+
            '}img,svg{max-width:100%;max-height:'+h+'px;object-fit:contain}'
        doc.head.append(style)
        this.pages=Math.max(1,this.scrolled?Math.ceil(doc.documentElement.scrollHeight/w.innerHeight):
            Math.ceil((doc.documentElement.scrollWidth-1)/w.innerWidth))
    }
    async load(index,gen) {
        const section=this.host.book.sections[index]
        const source=await section.createDocument(true)
        if(gen!==this.generation) return
        const frame=document.createElement('iframe')
        frame.setAttribute('sandbox','allow-same-origin')
        frame.title=this.host.book.metadata?.title||'Page'
        const wrapper=document.createElement('div')
        wrapper.append(frame)
        this.shadowRoot.append(wrapper)
        const doc=frame.contentDocument
        const policy="default-src 'none'; style-src 'unsafe-inline' blob:; img-src data: blob:; font-src data: blob: file: https://appassets.androidplatform.net; base-uri 'none'; form-action 'none'"
        doc.open()
        doc.write('<!doctype html><html><head><meta http-equiv="Content-Security-Policy" content="'+policy+'"></head><body></body></html>')
        doc.close()
        for(const item of source.head.querySelectorAll('style,link[rel=stylesheet]')) doc.head.append(doc.importNode(item,true))
        for(const attr of ['lang','dir','class','id']) if(source.documentElement.hasAttribute(attr)) doc.documentElement.setAttribute(attr,source.documentElement.getAttribute(attr))
        doc.body.replaceWith(doc.importNode(source.body,true))
        if(section.paint) await section.paint(doc)
        if(gen!==this.generation) return
        doc.position=this.getSpreadOf(section).side
        const overlay=new Overlayer(doc)
        doc.body.append(overlay.element)
        doc.addEventListener('click',e=>this.click(e,index,overlay))
        bindGestures(doc,this)
        event(this.host,'load',{doc,index})
        return {doc,index,overlay,frame}
    }
    async click(e,index,overlay) {
        if(e.defaultPrevented) return
        for(const [value,{range}] of overlay.items) {
            if(Array.from(range.getClientRects()).some(b=>e.clientX>=b.left&&e.clientX<=b.right&&e.clientY>=b.top&&e.clientY<=b.bottom)) {
                e.preventDefault()
                event(this.host,'show-annotation',{value,range})
                return
            }
        }
        const link=e.target.closest('a[href]')
        if(!link) return
        e.preventDefault()
        const target=this.host.resolveNavigation(link.getAttribute('href'))
        if(!target || !this.host.book.sections[target.index]) return
        const gen=this.generation
        const doc=index===target.index?link.ownerDocument:await this.host.book.sections[target.index].createDocument()
        if(gen!==this.generation) return
        const node=target.anchor?.(doc)
        if(node && /note|doc-noteref/.test([link.getAttribute('epub:type'),link.getAttribute('role'),node.getAttribute?.('epub:type'),node.getAttribute?.('role')].join(' '))) {
            const range=link.ownerDocument.createRange()
            range.selectNodeContents(link)
            event(this.host,'footnote',{text:node.textContent.trim(),range})
        } else await this.goTo(target)
    }
    async goTo(target) {
        if(this.closed || !target || !this.host.book.sections[target.index]) return
        const {index,anchor}=target
        if(this.pendingIndex===index && !this.contents.length) {
            this.pendingAnchor=anchor
            return this.pending
        }
        this.pendingIndex=index
        this.pendingAnchor=anchor
        const gen=++this.generation
        this.pending=this.display(index,gen)
        try { await this.pending } finally { if(gen===this.generation) this.pendingIndex=null }
        return target
    }
    async display(index,gen) {
        if(this.contents.length!==1 || this.index!==index || this.wasPaired!==this.paired || this.paired) {
            this.clear()
            this.index=index
            this.wasPaired=this.paired
            const indices=[index]
            if(this.paired && index>0) {
                const paired=index%2?index+1:index-1
                if(this.host.book.sections[paired]) indices.push(paired)
                indices.sort((a,b)=>this.host.book.dir==='rtl'?b-a:a-b)
            }
            for(const i of indices) {
                const content=await this.load(i,gen)
                if(!content || gen!==this.generation) return
                this.contents.push(content)
            }
            const doc=this.contents[0].doc
            if(!this.host.isFixedLayout) {
                this.layout(doc)
                await Promise.all([doc.fonts.ready,...Array.from(doc.images,im=>im.decode().catch(()=>{}))])
                if(gen!==this.generation) return
                this.layout(doc)
                doc.addEventListener('scroll',()=>{
                    if(!this.scrolled || !doc.defaultView) return
                    clearTimeout(this.scrollTimer)
                    this.scrollTimer=setTimeout(()=>this.report(),100)
                })
            }
            event(this.host,'create-overlay',{})
        }
        this.position(this.pendingAnchor)
    }
    position(anchor) {
        const doc=this.contents[0]?.doc
        if(!doc) return
        const w=doc.defaultView
        // A minimized window can be 0x0 during a restore. Defer the locator
        // until the frame has measurable geometry instead of saving page zero.
        if(!w.innerWidth || !w.innerHeight) {
            this.deferred={anchor}
            return
        }
        this.deferred=null
        let value=typeof anchor==='function'?anchor(doc):anchor
        if(this.host.isFixedLayout) {
            this.page=this.index
            this.pages=this.host.book.sections.length
        } else if(this.scrolled) {
            const y=value?.getBoundingClientRect ? value.getBoundingClientRect().top+w.scrollY-w.innerHeight*.3 :
                (Number(value)||0)*(doc.documentElement.scrollHeight-w.innerHeight)
            w.scrollTo(0,y)
        } else {
            const n=value?.getBoundingClientRect ? Math.floor((value.getBoundingClientRect().left+w.scrollX)/w.innerWidth)
                :Math.floor((Number(value)||0)*this.pages)
            this.page=clamp(n,this.pages-1)
            w.scrollTo(this.page*w.innerWidth,0)
        }
        this.report()
    }
    scrollToAnchor(range){this.position(range)}
    report() {
        const doc=this.contents[0]?.doc
        if(!doc?.defaultView || this.deferred) return
        const w=doc.defaultView
        const fixed=this.host.isFixedLayout
        const fraction=this.scrolled?w.scrollY/Math.max(1,doc.documentElement.scrollHeight-w.innerHeight):this.page/this.pages
        if(this.scrolled) this.page=Math.floor(w.scrollY/w.innerHeight)
        const cfi=this.host.getCFI(this.index,fixed?null:firstVisible(doc,this.scrolled))
        const {fraction:start,weight}=this.host.fractions[this.index]
        this.host.lastLocation={cfi,section:{current:this.index},fraction:start+weight*(fixed?0:fraction),
            tocItem:this.host.label(this.index),chapterLocation:{current:this.page+1,total:this.pages}}
        event(this.host,'relocate',this.host.lastLocation)
    }
    step(dir) {
        if(!this.contents.length) return
        if(!this.host.isFixedLayout) {
            const doc=this.contents[0].doc,w=doc.defaultView
            if(this.scrolled) {
                if(dir>0?w.scrollY+w.innerHeight<doc.documentElement.scrollHeight-1:w.scrollY>0) {
                    w.scrollBy(0,dir*w.innerHeight*.9)
                    return
                }
            } else if(this.page+dir>=0 && this.page+dir<this.pages) return this.position((this.page+dir+.1)/this.pages)
        }
        const edge=dir>0?Math.max:Math.min
        const index=edge(...this.contents.map(c=>c.index))+dir
        return this.goTo({index,anchor:dir<0?1:0})
    }
    next(){return this.step(1)}
    prev(){return this.step(-1)}
    clear() {
        clearTimeout(this.scrollTimer)
        this.shadowRoot.querySelectorAll('div').forEach(f=>f.remove())
        this.contents=[]
    }
}

function firstVisible(doc,vertical) {
    const list=nodes(doc)
    const visible=range=>Array.from(range.getClientRects()).some(r=>vertical?r.bottom>0:r.right>0)
    let lo=0,hi=list.length
    while(lo<hi) {
        const mid=(lo+hi)>>1
        if(visible(span(list[mid],0,list[mid].length))) hi=mid
        else lo=mid+1
    }
    const node=list[lo]
    if(!node) return null
    lo=0;hi=node.length
    while(lo<hi) {
        const mid=(lo+hi)>>1
        if(visible(span(node,0,mid+1))) hi=mid
        else lo=mid+1
    }
    return span(node,lo,lo)
}

class PublicationView extends HTMLElement {
    open(book) {
        this.book=book
        this.isFixedLayout=!!book.fixed
        const sizes=book.sections.map(s=>s.size||1)
        const sum=sizes.reduce((a,b)=>a+b,0)
        let offset=0
        this.fractions=sizes.map(size=>{
            const item={fraction:offset/sum,weight:size/sum}
            offset+=size
            return item
        })
        this.chapters=[]
        const walk=items=>items?.forEach(item=>{
            const loc=book.resolveHref(item.href)
            if(loc) this.chapters.push({index:loc.index,item})
            walk(item.subitems)
        })
        walk(book.toc)
        this.renderer=document.createElement('publication-pages')
        this.renderer.host=this
        this.append(this.renderer)
        this.observer=new ResizeObserver(()=>this.renderer.relayout())
        this.observer.observe(this.renderer)
    }
    label(index){return this.chapters.filter(c=>c.index<=index).at(-1)?.item}
    getSectionFractions(){return this.fractions}
    getCFI(index,range) {
        const root='/6/'+(2*index+2)
        return range?new CFI(range,root).toString():'epubcfi('+root+'!/4)'
    }
    resolveNavigation(href) {
        if(typeof href==='number') return {index:href}
        if(!href?.startsWith('epubcfi(')) return this.book.resolveHref(href)
        try {
            const parsed=new CFI(href)
            return {index:parsed.spinePos,anchor:doc=>{
                try {return parsed.toRange(doc)} catch {return 0}
            }}
        } catch {return null}
    }
    init({lastLocation}={}) {
        const loc=this.resolveNavigation(lastLocation||0)
        return this.renderer.goTo(this.book.sections[loc?.index]?loc:{index:0})
    }
    goTo(href){return this.renderer.goTo(this.resolveNavigation(href))}
    goToFraction(f) {
        let index=this.fractions.length-1
        while(index>0 && this.fractions[index].fraction>f) index--
        const {fraction,weight}=this.fractions[index]
        return this.renderer.goTo({index,anchor:(f-fraction)/weight})
    }
    prev(){return this.renderer.prev()}
    next(){return this.renderer.next()}
    deselect(){for(const {doc} of this.renderer.contents) doc.getSelection()?.removeAllRanges()}
    addAnnotation(ann) {
        const loc=this.resolveNavigation(ann.value)
        const item=this.renderer.contents.find(c=>c.index===loc?.index)
        if(!item) return
        const range=loc.anchor?.(item.doc)
        if(range?.getClientRects) item.overlay.add(ann.value,range,ann.type,ann)
    }
    deleteAnnotation(ann){for(const item of this.renderer.contents) item.overlay.remove(ann.value)}
    clearSearch(){this.queryId=(this.queryId||0)+1}
    async *search({query,index}) {
        this.clearSearch()
        const token=this.queryId
        if(!query) return
        const pattern=new RegExp(query.replace(/[.*+?^$()|[\]\\]/g,'\\$&'),'giu')
        for(let i=index??0;i<(index==null?this.book.sections.length:index+1);i++) {
            const doc=await this.book.sections[i].createDocument()
            if(token!==this.queryId) return
            const hits=[]
            for(const n of nodes(doc)) {
                for(const match of n.data.matchAll(pattern)) {
                    const a=match.index,b=a+match[0].length
                    const cfi=this.getCFI(i,span(n,a,b))
                    const hit={cfi,excerpt:{pre:n.data.slice(Math.max(0,a-45),a),match:match[0],post:n.data.slice(b,b+45)}}
                    if(index!=null) yield hit
                    else hits.push(hit)
                }
            }
            if(hits.length) yield {label:this.label(i)?.label,subitems:hits}
        }
    }
    close() {
        this.clearSearch()
        this.observer.disconnect()
        this.renderer.closed=true
        ++this.renderer.generation
        this.renderer.clear()
        this.book.destroy?.()
    }
}
customElements.define('publication-pages',PageFrame)
customElements.define('publication-view',PublicationView)
