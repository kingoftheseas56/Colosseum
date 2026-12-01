.pragma library

// Measurements are scene centimetres. Screen scaling belongs to the view.
var measurements = Object.freeze({ bookHeight: 23, gap: 3, padding: 3.5,
    upright: 3, headroom: 12, innerShelf: 1.8, rail: 5.2, plinth: 9 })

function aspect(book) {
    const value = Number(book.aspect)
    return value > 0 && isFinite(value) ? value : 0.67
}
function bookWidth(book) { return measurements.bookHeight * aspect(book) }

function rowWidth(books) {
    return books.reduce((width, book) => width + bookWidth(book), 0)
        + measurements.gap * Math.max(0, books.length - 1) + 2 * measurements.padding
}

function partition(books, width) {
    // Choose the fewest rows. Prefer evenly populated rows but if unusual
    // cover widths make that split impossible, use an order-preserving split.
    const n = books.length
    const limit = width + 0.000001
    const lengths = Array(n + 1).fill(Infinity)
    lengths[n] = 0
    for (let i = n - 1; i >= 0; --i) {
        let w = 2 * measurements.padding
        for (let j = i; j < n; ++j) {
            w += bookWidth(books[j]) + (j === i ? 0 : measurements.gap)
            if (w > limit) break
            lengths[i] = Math.min(lengths[i], 1 + lengths[j + 1])
        }
    }
    const result = []
    for (let i = 0; i < n;) {
        const ideal = Math.ceil((n - i) / lengths[i])
        let size = 0
        let difference = Infinity
        for (let j = i + 1; j <= n; ++j) {
            const count = j - i
            if (rowWidth(books.slice(i, j)) > limit) break
            if (lengths[j] === lengths[i] - 1 && Math.abs(count - ideal) <= difference) {
                size = count
                difference = Math.abs(count - ideal)
            }
        }
        size = Math.max(1, size)
        result.push(books.slice(i, i + size))
        i += size
    }
    return result
}

function layout(categories, requestedWidth) {
    const m = measurements
    const source = Array.isArray(categories) ? categories : []
    let innerW = Math.max(1, Number(requestedWidth) || 1)
    for (const category of source)
        for (const book of category.books || [])
            innerW = Math.max(innerW, rowWidth([book]))

    const bands = []
    let band = null
    let count = 0
    let compartments = 0
    for (const category of source) {
        const books = category.books || []
        if (!books.length) continue
        let rows = partition(books, innerW)
        if (band && band.rowCount > rows.length) {
            const remaining = innerW - band.naturalWidth - m.upright
            // The approved Middle-earth plate fits Illustrated Editions
            // beside the History set as 3/2. Use the remaining width to
            // see whether the category naturally needs that same height.
            if (books.every(book => rowWidth([book]) <= remaining)) {
                const beside = partition(books, remaining)
                if (beside.length === band.rowCount) rows = beside
            }
        }
        const naturalWidth = Math.max(...rows.map(rowWidth))
        if (!band || band.rowCount !== rows.length ||
                band.naturalWidth + m.upright + naturalWidth > innerW + 0.000001) {
            band = { rowCount: rows.length, naturalWidth: 0, comps: [] }
            bands.push(band)
        }
        if (band.comps.length) band.naturalWidth += m.upright
        band.naturalWidth += naturalWidth
        band.comps.push({ title: category.title || "", sourceRows: rows, naturalWidth })
        count += books.length
        ++compartments
    }

    const verticalStep = m.bookHeight + m.headroom
    let floorY = m.plinth + m.rail
    const displayRows = []
    const flatBooks = []
    for (let i = bands.length - 1; i >= 0; --i) {
        const band = bands[i]
        band.floorY = floorY
        band.bandH = band.rowCount * verticalStep + (band.rowCount - 1) * m.innerShelf
        floorY += band.bandH + m.rail
    }
    for (let bi = 0; bi < bands.length; ++bi) {
        const band = bands[bi]
        const extra = Math.max(0, innerW - band.naturalWidth) / band.comps.length
        let x = -innerW / 2
        for (let ci = 0; ci < band.comps.length; ++ci) {
            const c = band.comps[ci]
            c.x0 = x
            c.w = c.naturalWidth + extra
            c.last = ci === band.comps.length - 1
            c.rows = c.sourceRows.map((sourceRow, ri) => {
                const booksW = rowWidth(sourceRow) - 2 * m.padding
                let bx = x + (c.w - booksW) / 2
                const floor = band.floorY + (band.rowCount - 1 - ri) * (verticalStep + m.innerShelf)
                const books = sourceRow.map(book => {
                    const w = bookWidth(book)
                    const cell = { id: book.id, entry: book.entry || book,
                        src: book.cover || book.src || "", x: bx + w / 2, w,
                        floorY: floor, band: bi, row: displayRows.length + ri }
                    bx += w + m.gap
                    return cell
                })
                return { floorY: floor, bottom: ri === c.sourceRows.length - 1, books }
            })
            delete c.sourceRows
            x += c.w + m.upright
        }
        for (let ri = 0; ri < band.rowCount; ++ri) {
            const row = band.comps.reduce((all, c) => all.concat(c.rows[ri]?.books || []), [])
            for (const book of row) {
                book.index = flatBooks.length
                flatBooks.push(book)
            }
            displayRows.push(row)
        }
    }
    return { bands, innerW, topY: floorY, bookCount: count, compartmentCount: compartments,
        displayRows, flatBooks }
}
