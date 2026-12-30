// Pure parsers shared with tools/check.mjs. Neither HTML nor downloaded code is evaluated.
var Parse = (() => {
    function clean(html) {
        return String(html || "").replace(/<[^>]+>/g, "").replace(/&nbsp;/gi, " ")
            .replace(/&amp;/gi, "&").replace(/&quot;/gi, '"').replace(/&#39;|&apos;/gi, "'")
            .replace(/&lt;/gi, "<").replace(/&gt;/gi, ">")
            .replace(/&#(x[\da-f]+|\d+);/gi, (_, s) => {
                const n = s[0].toLowerCase() === "x" ? parseInt(s.slice(1), 16) : Number(s)
                return n <= 0x10ffff ? String.fromCodePoint(n) : ""
            }).trim()
    }
    const toJSON = value => JSON.stringify(value)
    function searchGG(html) {
        const rows = [], seen = new Set()
        const anchor = /<a\b[^>]*\bhref=["'][^"']*\/view\.so\?id=(\d+)["'][^>]*>([\s\S]*?)<\/a>/gi
        let m
        while ((m = anchor.exec(html)) && rows.length < 100) {
            const title = clean(m[2])
            if (!title || seen.has(m[1])) continue
            seen.add(m[1])
            rows.push({ id: m[1], title })
        }
        if (!rows.length && !/<title>\s*GGBases/i.test(html)) throw Error("无法识别搜索页面")
        return toJSON(rows)
    }
    function detail(html) {
        const meta = html.match(/<meta\s+name=["']description["']\s+content=["']([^"']*)/i)
        const name = html.match(/<title>([^<]+)/i)
        if (!name || /just a moment|access denied/i.test(name[1])) throw Error("站点暂时不可用")
        return clean(meta && meta[1]) || clean(name[1])
    }
    function magnetPath(html) {
        const match = html.match(/url:\s*["'](\/magnet\.so\?downid=[\w-]+&json=1&id=\d+)["']/)
        return match ? match[1] : ""
    }
    function magnet(text) {
        const match = text.match(/(?:magnet:\?xt=urn:btih:|"hash"\s*:\s*")([a-f0-9]{40}|[a-z2-7]{32})\b/i)
        return match ? "magnet:?xt=urn:btih:" + match[1] : ""
    }
    function link(text) {
        // Restrict HTML matches to public file hosts. Do not grab unrelated nav/advertising links.
        const match = clean(text.replace(/<a\b[^>]*href=["']([^"']+)["'][^>]*>/gi, " $1 "))
            .match(/https:\/\/(?:(?:pan\.quark\.cn|pan\.baidu\.com|drive\.google\.com|cloud\.189\.cn|(?:www\.)?123pan\.com|mega\.nz|pan\.xunlei\.com|pan\.uc\.cn|drive\.uc\.cn|(?:www\.)?aliyundrive\.com)\/[\w\-./?&=#%+~]+|[a-z0-9.-]+\/[\w\-./%+~]+\.zip(?:\?[\w\-&=%+.]+)?)/i)
        return match ? match[0] : ""
    }
    function feed(data, keyword) {
        const items = JSON.parse(data).items
        if (!Array.isArray(items)) throw Error("缺少 Feed 条目")
        const rows = []
        for (const item of items) {
            const title = clean(item.title)
            const id = String(item.url || item.id || "").match(/\/galgame\/(?:resource\/)?(\d+)\/?$/)
            if (!id || !title || !title.normalize("NFKC").toLowerCase().includes(keyword.normalize("NFKC").toLowerCase())) continue
            const body = String(item.content_html || item.content_text || "")
            const zip = (item.attachments || []).find(a => /^https:\/\/[^ ]+\.zip(?:\?|$)/i.test(a.url))
            rows.push({ id: id[1], title, summary: clean(body).slice(0, 1800),
                path: item.url && item.url.match(/\/galgame\/(?:resource\/)?\d+\/?$/)[0],
                cover: item.image, download: zip ? zip.url : "" })
        }
        return toJSON(rows)
    }
    function kunDownload(data) {
        const value = JSON.parse(data)
        const expired = new Set(value.expired_download_urls || [])
        const urls = (value.download_urls || []).filter(url => /^https:\/\/[^/\s]+\/\S+/i.test(url) && !expired.has(url))
        if (!urls.length) throw Error("原站未提供可用地址")
        return toJSON({ url: urls.find(u => /\.zip(?:\?|$)/i.test(u)) || urls[0],
            code: value.extraction_code || "", password: value.archive_password || "" })
    }
    return { searchGG, detail, magnetPath, magnet, feed, link, kunDownload }
})()
