// Search and display use the same PDF.js text nodes. Rasterize only visible pages.
export async function makePDF(file) {
    const api=globalThis.pdfjsLib
    api.GlobalWorkerOptions.workerSrc=new URL('./vendor/pdfjs/pdf.worker.js',import.meta.url).href
    const pdf=await api.getDocument({data:await file.arrayBuffer(),isEvalSupported:false}).promise
    const sections=Array.from({length:pdf.numPages},(_,index)=>({
        id:String(index),
        async createDocument() {
            const doc=document.implementation.createHTMLDocument()
            const page=await pdf.getPage(index+1)
            const viewport=page.getViewport({scale:1})
            const text=await page.getTextContent()
            const style=doc.createElement('style')
            style.textContent='body{margin:0;overflow:hidden}main{position:absolute;transform-origin:0 0;background:white}canvas{position:absolute;inset:0;width:100%;height:100%}span{position:absolute;white-space:pre;color:transparent;line-height:1;transform-origin:left bottom}'
            doc.head.append(style)
            const layer=doc.createElement('main')
            layer.append(doc.createElement('canvas'))
            for(const item of text.items) {
                if(!item.str) continue
                const n=doc.createElement('span')
                const [a,b,,,x,y]=api.Util.transform(viewport.transform,item.transform)
                const size=Math.hypot(a,b)
                n.style.cssText='left:'+x+'px;top:'+(y-size)+'px;font-size:'+size+'px;transform:rotate('+Math.atan2(b,a)+'rad)'
                n.textContent=item.str
                layer.append(n)
            }
            doc.body.append(layer)
            return doc
        },
        async paint(doc) {
            const page=await pdf.getPage(index+1)
            if(!doc.defaultView) return
            const layer=doc.querySelector('main'),canvas=layer.firstChild
            const initial=page.getViewport({scale:1})
            const fit=()=>{
                const w=doc.defaultView
                if(!w) return
                const scale=Math.min(w.innerWidth/initial.width,w.innerHeight/initial.height)
                layer.style.cssText='width:'+initial.width+'px;height:'+initial.height+'px;left:'+
                    (w.innerWidth-initial.width*scale)/2+'px;top:'+(w.innerHeight-initial.height*scale)/2+'px;transform:scale('+scale+')'
                return scale
            }
            const scale=fit()
            doc.defaultView.addEventListener('resize',fit)
            const viewport=page.getViewport({scale:Math.min(scale*devicePixelRatio,Math.sqrt(8000000/(initial.width*initial.height)))})
            canvas.width=viewport.width
            canvas.height=viewport.height
            await page.render({canvasContext:canvas.getContext('2d'),viewport}).promise
        }
    }))
    const toc=[]
    for(const item of await pdf.getOutline()||[]) {
        const dest=typeof item.dest==='string'?await pdf.getDestination(item.dest):item.dest
        if(dest?.length) toc.push({label:item.title,href:String(typeof dest[0]==='number'?dest[0]:await pdf.getPageIndex(dest[0]))})
    }
    return {fixed:true,rendition:{},metadata:{title:(await pdf.getMetadata()).info?.Title||file.name},sections,toc,
        resolveHref:href=>({index:Number(href)}),destroy:()=>pdf.destroy()}
}
