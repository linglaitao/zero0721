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
            const tag = m[0].slice(0, m[0].indexOf(">"))
            const image = tag.match(/\sc=["'](https:\/\/[^"' ]+)["']/i)
            rows.push({ id: m[1], title, cover: image ? clean(image[1]) : undefined })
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
    function key(text) {
        return String(text || "").normalize("NFKC").toLowerCase()
            .replace(/[\s*＊·・~!！?？：:—＿_.,，。/()[\]【】\-]+/g, "")
    }
    function localized(item) {
        const names = item.localized || {}
        const cn = names["zh-Hans"] || names["zh-Hant"]
        return clean(cn && cn.value || item.display_name)
    }
    function works(data, adult) {
        const list = JSON.parse(data).items
        if (!Array.isArray(list)) throw Error("缺少作品列表")
        const rows = []
        for (const item of list) {
            if (!item || !/^\d+$/.test(item.id) || item.is_published === false) continue
            if (adult !== "true" && item.is_nsfw !== false) continue
            const title = localized(item)
            if (!title) continue
            const art = item.cover_sfw || (adult === "true" || (item.cover && item.cover.sexual === "safe") ? item.cover : null)
            const maker = item.maker && localized(item.maker)
            const year = String(item.release_date || "").slice(0,4)
            const score = Number(item.rating_score)
            rows.push({id:String(item.id), title, original:clean(item.display_name), work:true,
                path:"/galgame/" + item.id, cover:art && art.url, browseSafe:!!art && art.sexual === "safe",
                maker:maker || undefined,
                year:year || undefined, score:score > 0 ? score.toFixed(1) : undefined})
        }
        return toJSON(rows)
    }
    function workSummary(data) {
        const work = JSON.parse(data)
        if (!work.id) throw Error("没有作品详情")
        const intros = work.intros || []
        const intro = intros.find(i => i.locale === "zh-Hans") || intros.find(i => i.locale === "zh-Hant")
            || intros.find(i => i.locale === "ja") || intros[0]
        return clean(intro && intro.value).slice(0, 3500)
    }
    function editions(data, workID) {
        const list = JSON.parse(data).items
        if (!Array.isArray(list)) throw Error("缺少资源列表")
        const items = list.filter(r => r && r.state === "valid" && /^\d+$/.test(r.id) &&
            (!r.work || String(r.work.id) === String(workID)))
        const names = {win:"Windows",ios:"iOS",and:"Android",mac:"macOS","zh-cn":"简中","zh-tw":"繁中","ja-jp":"日文","en-us":"英文"}
        const rank = r => (r.resource_type === "game" ? 0 : 10) + ((r.resource_languages || []).includes("zh-cn") ? 0 : 1)
        return toJSON(items.sort((a,b) => rank(a)-rank(b)).map(r => ({
            id:String(r.id), title:clean(r.title || r.version_label || "资源 " + r.id),
            info:[...(r.resource_platforms || []), ...(r.resource_languages || []), r.size,
                ...(r.provider_names || [])].filter(Boolean).map(x => names[x] || x).join(" · ")
        })))
    }
    function kunDownload(data) {
        const value = JSON.parse(data)
        const expired = new Set(value.expired_download_urls || [])
        const urls = (value.download_urls || []).filter(url => /^https:\/\/[^/\s]+\/\S+/i.test(url) && !expired.has(url))
        if (!urls.length) throw Error("原站未提供可用地址")
        return toJSON({ url: urls.find(u => /\.zip(?:\?|$)/i.test(u)) || urls[0],
            code: value.extraction_code || "", password: value.archive_password || "" })
    }
    function archive(html) {
        const rows = []
        for (const block of html.split(/<dt\b/i)) {
            const match = block.match(/href="(\/if-archive\/games\/ink\/([^"/?#]+\.zip))">([^<]+)<\/a>/i)
            if (!match || !/^[\w%+.'()~!&-]+$/i.test(match[2])) continue
            const description = block.match(/<dd>\s*<p>([\s\S]*?)<\/p>/i)
            const ifdb = block.match(/https:\/\/ifdb\.org\/viewgame\?id=([a-z0-9]+)/i)
            const date = block.match(/class="Date">\[(.*?)\]/)
            const summary = description ? clean(description[1]) : ""
            const maker = summary.match(/\bby\s+([^.]+)/i)
            rows.push({id:match[2], title:clean(match[3]).replace(/\.zip$/i,"").replace(/_/g," "),
                path:match[1], cover:ifdb ? "https://ifdb.org/coverart?id=" + ifdb[1] : undefined, maker:maker ? maker[1] : "IF Archive", summary, year:date && date[1].slice(-4)})
        }
        if (!rows.length) throw Error("IF Archive 目录格式异常")
        return toJSON(rows)
    }
    function csze(html) {
        const rows = [], seen = new Set()
        const re = /<a\b[^>]*href=["'](?:\.\/)?display\.php\?id=(\d+)["'][^>]*>([\s\S]*?)<\/a>/gi
        for (let m; (m = re.exec(html)); ) {
            const title = clean(m[2])
            if (!title || seen.has(m[1])) continue
            seen.add(m[1])
            rows.push({id:m[1],title,path:"/view.php?id="+m[1]})
        }
        if (!rows.length && !/Torrent List/i.test(html)) throw Error("Csze 目录格式异常")
        return toJSON(rows)
    }
    return { key, searchGG, detail, magnetPath, magnet, feed, link, works, workSummary, editions, kunDownload, archive, csze }
})()
