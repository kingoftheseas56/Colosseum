.pragma library

// A category is only a presentation hint. In particular a remote MIME type
// can never grant permission to launch a downloaded file.
const kinds = ["All", "Video", "Audio", "Books", "Comics", "Images", "Other"]
const suffixes = {
    Video: /^(mp4|webm|mov|m4v|mkv|avi|mpe?g|wmv|flv|ogv|3gp)$/,
    Audio: /^(mp3|flac|ogg|oga|opus|m4a|wav|aac|aiff|wma|alac)$/,
    Books: /^(epub|pdf|mobi|azw3?|fb2|m4b|aax)$/,
    Comics: /^(cbz|cbr|cb7|cbt|cba)$/,
    Images: /^(png|jpe?g|webp|gif|bmp|tiff?|avif|heic|svg)$/
}
function extension(name) {
    const match = /\.([a-zA-Z0-9]{1,12})$/.exec(String(name || ""))
    return match ? match[1].toLowerCase() : ""
}
function category(name, mime) {
    const ext = extension(name)
    for (const kind of Object.keys(suffixes))
        if (suffixes[kind].test(ext)) return kind
    const type = String(mime || "").toLowerCase().split(";")[0]
    if (/^video\//.test(type)) return "Video"
    if (/^audio\//.test(type)) return "Audio"
    if (/^image\//.test(type)) return "Images"
    if (/^application\/(pdf|epub\+zip)$/.test(type)) return "Books"
    if (/^application\/(vnd\.comicbook\+(zip|rar)|x-cbr)$/.test(type)) return "Comics"
    return "Other"
}
