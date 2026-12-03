.pragma library

// Same WEB_REMIX songs filter as desktop ytmusicapi.search(filter="songs").
function requestBody(query) {
    const date = new Date().toISOString().slice(0, 10).replace(/-/g, "")
    return JSON.stringify({
        context: { client: { clientName: "WEB_REMIX", clientVersion: "1." + date + ".01.00", hl: "en" } },
        params: "EgWKAQIIAWoMEA4QChADEAQQCRAF",
        query: query
    })
}

function songs(response) {
    const tabs = response.contents?.tabbedSearchResultsRenderer?.tabs
    if (!Array.isArray(tabs))
        throw new Error("Missing search results")
    const tracks = []
    const seen = new Set()
    for (const tab of tabs) {
        const sections = tab.tabRenderer?.content?.sectionListRenderer?.contents || []
        for (const section of sections) {
            for (const item of section.musicShelfRenderer?.contents || []) {
                const row = item.musicResponsiveListItemRenderer
                const columns = row?.flexColumns || []
                const titleRun = columns[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs?.[0]
                const id = row?.playlistItemData?.videoId || titleRun?.navigationEndpoint?.watchEndpoint?.videoId
                if (!titleRun?.text || !id || seen.has(id)) continue
                seen.add(id)
                const credits = columns[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs || []
                const artists = []
                let seconds = 0
                for (const run of credits) {
                    const browse = run.navigationEndpoint?.browseEndpoint
                    if (browse?.browseId?.startsWith("UC"))
                        artists.push(run.text)
                    if (/^\d+(?::\d{2}){1,2}$/.test(run.text))
                        seconds = run.text.split(":").reduce((sum, part) => sum * 60 + Number(part), 0)
                }
                tracks.push({ title: titleRun.text, videoId: id, artists: artists, seconds: seconds })
            }
        }
    }
    return tracks
}
