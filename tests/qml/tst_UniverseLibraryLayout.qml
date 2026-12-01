import QtQuick
import QtTest
import "../../qml/UniverseLibraryLayout.js" as Library
import "UniverseLibraryFixture.js" as Fixture

TestCase {
    name: "UniverseLibraryLayout"
    function shape(plan) {
        return plan.bands.map(b => b.comps.map(c => c.rows.map(r => r.books.length)))
    }
    function test_percyAcrossWidths() {
        const cats = Fixture.categories(Fixture.percy)
        const plan = Library.layout(cats, 103)
        compare(plan.bookCount, 57)
        compare(plan.compartmentCount, 12)
        compare(shape(plan), [[[5]], [[2]], [[5]], [[3]], [[3]], [[5]], [[2],[2]],
                             [[4]], [[5,5,4]], [[4,3]], [[5]]])
        verify(Library.layout(cats, 140).bands.length < plan.bands.length)
        compare(plan.bands.reduce((all, b) => all.concat(b.comps.map(c => c.title)), []), cats.map(c => c.title))
    }
    function test_middleEarth() {
        const plan = Library.layout(Fixture.categories(Fixture.middleEarth), 190)
        compare(plan.bookCount, 32)
        compare(shape(plan), [[[5],[4]], [[4],[1],[1]], [[6,6],[3,2]]])
        compare(plan.displayRows.length, 4)
    }
    function test_compartmentsDoNotMixRowHeights() {
        // The tall compartment's widest row plus the single column fits,
        // so simply removing the same-row-count requirement must fail here.
        const plan = Library.layout(Fixture.categories([
            {title:"Series", aspects:[.67,.67,.67,.67,.67,.67]},
            {title:"Oversized", aspects:[1.5,.4]},
            {title:"Single", aspects:[.35]}
        ]), 55)
        for (const band of plan.bands)
            for (const comp of band.comps)
                compare(comp.rows.length, band.rowCount)
        compare(plan.bands.reduce((all, b) => all.concat(b.comps.map(c => c.title)), []), ["Series","Oversized","Single"])
        const small = Library.layout(Fixture.categories([
            {title:"Tall",aspects:[.65,.65,.65,.65,.65]},
            {title:"Short",aspects:[.2]}
        ]), 90)
        compare(small.bands.length, 2)
    }
    function test_dexterAndBalancedSpace() {
        const books = Fixture.categories([{title:"Dexter",aspects:Array(8).fill(.67)}])
        const plan = Library.layout(books, 103)
        compare(shape(plan), [[[4,4]]])
        compare(plan.flatBooks.map(b => b.id), books[0].books.map(b => b.id))
        const pair = Library.layout(Fixture.categories([
            {title:"A",aspects:[.8]}, {title:"B",aspects:[.6]}
        ]), 90).bands[0]
        compare(pair.comps.length, 2)
        compare(pair.comps[0].w - pair.comps[0].naturalWidth,
                pair.comps[1].w - pair.comps[1].naturalWidth)
        fuzzyCompare(pair.comps[0].rows[0].books[0].w, 18.4, 0.0001)
    }
    function test_narrowAndEmpty() {
        compare(Library.layout([], 103).bookCount, 0)
        const plan = Library.layout(Fixture.categories([{title:"A",aspects:[.8,.8]}]), 1)
        compare(shape(plan), [[[1,1]]])
        compare(plan.flatBooks.length,2)
    }
}
