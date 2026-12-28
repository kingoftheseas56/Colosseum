import QtQuick
import QtTest
Item {
    id: stage
    width: 650; height: 560
    TestCase {
        name: "Acceptance"; when: windowShown
        function init() { Fixture.switchProfile("isolated-"+name+"-"+testCaseNumber++); stage.Window.window.requestActivate() }
        property int testCaseNumber: 1
        function makeInput(start, override) {
            const c = Qt.createComponent(Qt.resolvedUrl("../../qml/feria/FeriaAddressInput.qml"))
            verify(c.status===Component.Ready,c.errorString())
            const t = {accountStore:FeriaAccount,deck:null,sourceEntry:{descriptor:{privateBrowsing:false},workspace:""},sourceId:"current",currentUrl:"",commands:null,hideAddress:()=>{},cancelAddressEditing:()=>{}}
            const i=createTemporaryObject(c,stage,{toolbar:Object.assign(t, override || {}),start:start,width:520})
            const edit=findChild(i,start?"feriaStartAddress":"feriaBrowserAddress")
            edit.forceActiveFocus()
            tryCompare(edit,"activeFocus",true)
            return [i,edit]
        }
        function seed(count,url) {
            const t=[]
            for(let i=0;i<count-2;i++)t.push({url:"https://other.example/docs.example/"+i,title:"Documentation "+i})
            t.push({url:"https://docs.example.org/",title:"Prefix"},{url:url,title:"Exact"})
            const r=FeriaAccount.bookmarkBrowserTabs(FeriaAccount.browserGeneration,t,"")
            compare(r.added,count)
            const rows=FeriaAccount.searchBrowserBookmarks("docs.example")
            console.log("native results",rows.length,"array",Array.isArray(rows),"last",rows[rows.length-1].url)
            compare(rows.length,count)
        }
        function test_rank_data(){return [{tag:"popup",start:false},{tag:"new",start:true},{tag:"port",start:true,port:true}]}
        function test_rank(d){
            const expected=d.port?"https://docs.example:8443/":"https://docs.example/"
            seed(9,expected)
            const pair=makeInput(d.start)
            pair[1].text="docs.example"
            const r=pair[0].suggestionRows
            compare(r.length,6)
            console.log("first two",r[0].url,r[1].url)
            compare(r[0].url,expected)
            compare(r[1].url,"https://docs.example.org/")
            compare(r[2].url,"https://other.example/docs.example/0")
            pair[1].cursorPosition=pair[1].length
            compare(pair[0].completion,"")
        }
        function test_history(){
            const token=FeriaAccount.beginSessionVisit("t",{pk:"browser"})
            verify(!!token)
            verify(FeriaAccount.recordBrowserVisit("t",token,"https://docs.example/","Exact",1))
            verify(FeriaAccount.recordBrowserVisit("t",token,"https://docs.example.org/","Prefix",2))
            verify(FeriaAccount.recordBrowserVisit("t",token,"https://other.example/docs.example","Other",3))
            const rows=FeriaAccount.searchBrowserHistory("docs.example")
            compare(rows.length,3)
            const pair=makeInput(true)
            pair[1].text="docs.example"
            compare(pair[0].suggestionRows[0].url,"https://docs.example/")
        }
        function test_sourcePriority() {
            seed(9,"https://docs.example/")
            const token=FeriaAccount.beginSessionVisit("history", {pk:"browser"})
            verify(FeriaAccount.recordBrowserVisit("history",token,"https://docs.example/history","History",1))
            const tab = (id,url,workspace,privateBrowsing=false) => ({id,title:"docs.example",target:{url,workspace,privateBrowsing}})
            const tabs=[
                tab("current","https://docs.example/current","work"),
                tab("same1","https://docs.example.org/","work"),
                tab("exact","https://docs.example/","work"),
                tab("same2","https://docs.example.org/","work"),
                tab("credential","https://synthetic:secret@docs.example/","work"),
                tab("wrong-workspace","https://docs.example/other","other"),
                tab("private","https://docs.example/private","work",true)
            ]
            const pair=makeInput(false,{deck:{sessions:{browsers:()=>tabs}},sourceEntry:{descriptor:{privateBrowsing:false},workspace:"work"}})
            pair[1].text="docs.example"
            const r=pair[0].suggestionRows
            compare(r.length,6)
            compare(r[0].tabId,"exact")
            compare(r[1].tabId,"same1")
            compare(r[2].tabId,"same2")
            compare(r[3].source,"Bookmark")
            verify(r.slice(3).every(row=>!row.tabId && row.url.startsWith("https://other.example/")))
            verify(!r.some(row=>row.tabId==="credential"||row.tabId==="private"||row.tabId==="wrong-workspace"))
            verify(FeriaAccount.setBrowserPreference("suggestTabs",false))
            verify(FeriaAccount.setBrowserPreference("suggestBookmarks",false))
            pair[1].text="docs.exampl"
            compare(pair[0].suggestionRows[0].source,"History")
            const privatePair=makeInput(true,{sourceEntry:{descriptor:{privateBrowsing:true},workspace:"work"}})
            privatePair[1].text="docs.example"
            compare(privatePair[0].suggestionRows.length,0)
        }
        function test_speed(){
            seed(10000,"https://docs.example/")
            const pair=makeInput(false)
            const times=[]
            for(let i=0;i<7;i++){
                const old=Date.now()
                pair[1].text=i%2?"doc":"do"
                times.push(Date.now()-old)
            }
            console.log("full synchronous edit ms",JSON.stringify(times))
            compare(pair[0].suggestionRows.length,6)
        }
    }
}
