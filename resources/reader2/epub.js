// Publication resources stay inside the archive. Only sanitized, inert documents
// cross into the sandboxed page frame. Keep spine paths for narration matching.
import {clean} from './vendor/core.js'

export function safeDocument(markup) {
    const doc = new DOMParser().parseFromString(clean.sanitize(markup, {
        WHOLE_DOCUMENT:true, ADD_ATTR:['epub:type'], ADD_DATA_URI_TAGS:['image'],
        FORBID_TAGS:['script','iframe','object','embed','base','form','meta','audio','video'],
        ALLOWED_URI_REGEXP:/^(?!(?:javascript|https?|file|content|data|ftp):|\/\/)/i,
    }), 'text/html')
    return doc
}

const xml = text => new DOMParser().parseFromString(text,'application/xml')
const elements = (doc,name) => Array.from(doc.getElementsByTagNameNS('*',name))
const text = (doc,name) => elements(doc,name)[0]?.textContent?.trim() || ''
function path(base, href) {
    if (!href || /^(?:\w+:|\/\/)/.test(href)) return ''
    const u = new URL(href, 'https://book.invalid/'+base)
    try { return decodeURIComponent(u.pathname.slice(1))+decodeURIComponent(u.hash) }
    catch { return '' }
}

export class EPUB {
    constructor(loader) {
        this.zip = loader
        this.urls = new Map()
        this.types = new Map()
    }
    async init() {
        const container = xml(await this.zip.loadText('META-INF/container.xml'))
        const root = elements(container,'rootfile')[0]?.getAttribute('full-path')
        if (!root) throw Error('Missing EPUB package')
        const opf = xml(await this.zip.loadText(root))
        const spine = elements(opf,'spine')[0]
        if (!spine) throw Error('Missing EPUB spine')
        this.dir = spine.getAttribute('page-progression-direction') || 'ltr'
        this.metadata = {title:text(opf,'title'),author:elements(opf,'creator').map(n=>n.textContent),language:text(opf,'language')}
        const manifest = new Map()
        let nav, ncx
        for (const item of elements(opf,'item')) {
            const id = path(root,item.getAttribute('href'))
            const type = item.getAttribute('media-type')
            manifest.set(item.id,id)
            this.types.set(id,type)
            if (item.getAttribute('properties')?.split(/\s+/).includes('nav')) nav=id
            if (type==='application/x-dtbncx+xml') ncx=id
        }
        this.sections = elements(spine,'itemref').map(ref=>{
            const id = manifest.get(ref.getAttribute('idref'))
            return {id,size:this.zip.getSize(id),linear:ref.getAttribute('linear'),
                createDocument:assets=>this.document(id, assets)}
        })
        if (!this.sections.length) throw Error('Empty EPUB spine')
        this.fixed = elements(opf,'meta').some(m=>m.getAttribute('property')==='rendition:layout' && m.textContent.trim()==='pre-paginated')
        this.toc = []
        if (nav) {
            const menus = elements(xml(await this.zip.loadText(nav)),'nav')
            const menu = menus.find(n=>n.getAttribute('epub:type')?.includes('toc')) || menus[0]
            if (menu) this.toc = elements(menu,'a').map(a=>({label:a.textContent.trim(),href:path(nav,a.getAttribute('href'))}))
        }
        if (!this.toc.length && ncx) {
            this.toc = elements(xml(await this.zip.loadText(ncx)),'navPoint').map(n=>({
                label:text(n,'text'),href:path(ncx,elements(n,'content')[0]?.getAttribute('src'))}))
        }
        return this
    }
    resolveHref(href) {
        const [name,fragment] = String(href).split('#')
        let index=this.sections.findIndex(s=>s.id===name)
        if(index<0 && name) index=this.sections.findIndex(s=>s.id?.endsWith('/'+name))
        if(index<0) return null
        return {index,anchor:doc=>fragment?doc.getElementById(fragment):0}
    }
    async resource(id) {
        if (!id || this.closed) return ''
        if (!this.urls.has(id)) {
            const blob = await this.zip.loadBlob(id,this.types.get(id))
            if (!blob || this.closed) return ''
            if (!this.urls.has(id)) this.urls.set(id,URL.createObjectURL(blob))
        }
        return this.urls.get(id)
    }
    async css(id,source) {
        const links = [...source.matchAll(/url\(\s*['"]?([^'")]+)['"]?\s*\)/gi)]
        for(const [match,ref] of links)
            source=source.replace(match,'url("'+await this.resource(path(id,ref))+'")')
        return source
    }
    async document(id,assets) {
        const raw=await this.zip.loadText(id)
        if (!raw) throw Error('Missing chapter '+id)
        // Preserve self-closing XHTML elements before parsing as HTML.
        const input=xml(raw)
        const doc=safeDocument(input.documentElement.localName==='html'
            ? new XMLSerializer().serializeToString(input).replace(/<(script|title|a|span|div|p|style)(\s[^<>]*?)?\s*\/>/gi,'<$1$2></$1>') : raw)
        for(const a of doc.querySelectorAll('a[href]')) a.setAttribute('href',path(id,a.getAttribute('href')))
        if (!assets) return doc
        for(const link of elements(input,'link')) {
            if(link.getAttribute('rel')!=='stylesheet') continue
            const file=path(id,link.getAttribute('href'))
            const css=await this.zip.loadText(file)
            if (!css) continue
            const style=doc.createElement('style')
            style.textContent=await this.css(file,css)
            doc.head.append(style)
        }
        for(const image of doc.querySelectorAll('img,image')) {
            const ref=image.getAttribute('src') || image.getAttribute('href') || image.getAttribute('xlink:href')
            const url=await this.resource(path(id,ref))
            if(url) image.setAttribute(image.localName==='img'?'src':'href',url)
        }
        return doc
    }
    destroy() {
        this.closed=true
        for(const url of this.urls.values()) URL.revokeObjectURL(url)
        this.urls.clear()
        this.zip.close?.()
    }
}
