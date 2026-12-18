import {safeDocument} from './epub.js'

export function comic(zip,file) {
    const images=zip.entries.map(e=>e.filename).filter(f=>/\.(png|jpe?g|webp|gif|avif)$/i.test(f))
        .sort((a,b)=>a.localeCompare(b,undefined,{numeric:true}))
    if(!images.length) throw Error('No images in archive')
    const urls=new Map()
    const sections=images.map(id=>({id,async createDocument(render) {
        const doc=document.implementation.createHTMLDocument()
        if(render) {
            if(!urls.has(id)) urls.set(id,URL.createObjectURL(await zip.loadBlob(id)))
            const img=doc.createElement('img')
            img.src=urls.get(id)
            img.style.cssText='position:fixed;inset:0;width:100%;height:100%;object-fit:contain'
            doc.body.append(img)
        }
        return doc
    }}))
    return {fixed:true,metadata:{title:file.name},sections,toc:[],resolveHref:href=>({index:images.indexOf(href)}),
        destroy(){for(const url of urls.values()) URL.revokeObjectURL(url);zip.close()}}
}

export async function fiction(file) {
    const bytes=await file.arrayBuffer()
    const encoding=new TextDecoder().decode(bytes.slice(0,120)).match(/encoding=["']([^"']+)/i)?.[1]
    const xml=new DOMParser().parseFromString(new TextDecoder(encoding).decode(bytes),'application/xml')
    const title=xml.querySelector('book-title')?.textContent||file.name
    const output=document.implementation.createHTMLDocument()
    const tags={title:'h2',subtitle:'h3',section:'section',p:'p',emphasis:'em',strong:'strong',a:'a',poem:'blockquote',v:'p','empty-line':'br',image:'img',cite:'blockquote'}
    function convert(node) {
        if(node.nodeType===3) return output.createTextNode(node.data)
        const el=output.createElement(tags[node.localName]||'div')
        if(node.id) el.id=node.id
        const href=node.getAttributeNS?.('http://www.w3.org/1999/xlink','href')
        if(href?.startsWith('#')) {
            if(el.localName==='img') {
                const binary=xml.getElementById(href.slice(1))
                if(binary) el.src='data:'+binary.getAttribute('content-type')+';base64,'+binary.textContent.trim()
            } else {
                el.href=href
                if(node.getAttribute('type')==='note') el.setAttribute('role','doc-noteref')
            }
        }
        for(const child of node.childNodes) el.append(convert(child))
        return el
    }
    for(const body of xml.querySelectorAll('body')) output.body.append(convert(body))
    if(!output.body.children.length) throw Error('Missing FictionBook text')
    const toc=Array.from(output.querySelectorAll('h2'),(h,i)=>{
        h.id||='fb-'+i
        return {label:h.textContent,href:'#'+h.id}
    })
    return {metadata:{title,author:xml.querySelector('title-info author')?.textContent},toc,
        sections:[{id:'0',createDocument:()=>safeDocument(output.body.innerHTML)}],
        resolveHref:href=>({index:0,anchor:doc=>doc.getElementById(href.slice(1))})}
}

export async function kindle(file) {
    const {initMobiFile,initKf8File}=await import('./vendor/kindle.js')
    const start=new DataView(await file.slice(78,82).arrayBuffer()).getUint32(0)
    const version=new DataView(await file.slice(start+36,start+40).arrayBuffer()).getUint32(0)
    const source=await (version>=8?initKf8File:initMobiFile)(file)
    const sections=source.getSpine().map(({id,size})=>({id,size,createDocument(){
        const {html,css}=source.loadChapter(id)
        const doc=safeDocument(html)
        for(const sheet of css||[]) {
            const link=doc.createElement('link')
            link.rel='stylesheet'
            link.href=sheet.href
            doc.head.append(link)
        }
        return doc
    }}))
    function menu(items){return items?.map(t=>({label:t.label,href:t.href,subitems:menu(t.children)}))}
    return {metadata:source.getMetadata(),sections,toc:menu(source.getToc()),destroy:()=>source.destroy(),
        resolveHref(href) {
            const loc=source.resolveHref(href)
            if(!loc) return null
            return {index:sections.findIndex(s=>s.id===loc.id),anchor:doc=>loc.selector?doc.querySelector(loc.selector):0}
        }}
}
