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
            rows.push({ id: id[1], title, summary: clean(body).slice(0, 1800),
                path: item.url && item.url.match(/\/galgame\/(?:resource\/)?\d+\/?$/)[0],
                cover: item.image })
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
    // The web search returns Next.js HTML. Only accept known file links; no scripts are executed.
    function shinnku(html, query, page) {
        const records = new Map(), seen = new Set()
        const prefix = "/files/shinnku/"
        const needle = key(query)
        function add(path, bytes, updated) {
            if (!/^0\/(win|krkr|ons)\/.+\.(7z|zip|rar)$/i.test(path) ||
                /[\\?#%\x00-\x1f]/.test(path) || path.split("/").some(x => !x || x === "." || x === "..")) return
            const file = path.split("/").pop()
            const name = file.replace(/\.(7z|zip|rar)$/i, "").replace(/^【(?:krkr|ons|win)】/i, "")
                .replace(/[(（](?:官中|心愿屋|城彩修正|汉化版|官方中文)[)）]$/i, "").trim()
            const k = key(name)
            if (!k || (needle && !k.includes(needle))) return
            const link = prefix + path.split("/").map(encodeURIComponent).join("/")
            if (seen.has(link)) return
            seen.add(link)
            const platform = {win:"Windows", krkr:"KiriKiri", ons:"ONScripter"}[path.split("/")[1]]
            const info = [platform,bytes ? (bytes/1073741824).toFixed(2) + " GiB" : ""].filter(Boolean).join(" · ")
            if (!records.has(k)) records.set(k, { id:k,title:name,path:link,editions:[],updated:0 })
            const row = records.get(k)
            row.updated = Math.max(row.updated,Number(updated)||0)
            row.editions.push({id:link,title:file,info})
        }
        const data = html.replace(/\\"/g,'"')
        for (const m of data.matchAll(/"file_path":"(0\/(?:win|krkr|ons)\/[^"]+)","upload_timestamp":(\d+),"file_size":(\d+)/g))
            add(m[1],Number(m[3]),m[2])
        for (const m of html.matchAll(/<a\b[^>]*\bhref=["']\/files\/shinnku\/(0\/[^"']+)["']/gi)) {
            try { add(decodeURIComponent(clean(m[1]))) } catch {}
        }
        if (!records.size && !needle && !html.includes("file_path")) throw Error("真红目录格式变化或正在验证")
        const rows = Array.from(records.values())
        for (const r of rows) {
            r.editions.sort((a,b)=>Number(b.title.includes("官中"))-Number(a.title.includes("官中")))
            r.path=r.editions[0].id
            r.maker="真红小站 · "+r.editions.length+" 个版本"
        }
        if (needle) return toJSON(rows.sort((a,b)=>Number(b.id===needle)-Number(a.id===needle)).slice(0,50))
        const start = Math.max(0, Number(page)-1)*24
        return toJSON(rows.sort((a,b)=>b.updated-a.updated).slice(start,start+24))
    }
    function shinnkuLink(html, detail) {
        if (!detail.startsWith("/files/shinnku/0/")) throw Error("详情路径无效")
        const target = decodeURIComponent(detail.slice("/files/shinnku/".length))
        for (const match of html.matchAll(/<a\b[^>]*\bhref=["']([^"']+)["']/gi)) {
            const href = clean(match[1])
            const parts = href.match(/^(?:https:\/\/zd\.shinnku\.top\/file\/shinnku\/|(?:https:\/\/www\.shinnku\.com)?\/api\/(?:download|r2\/download-url)\/)([^?#]+)(?:\?[^#]*)?$/i)
            if (!parts) continue
            try {
                if (decodeURIComponent(parts[1]) === target)
                    return href.startsWith("/") ? "https://www.shinnku.com"+href : href
            } catch {}
        }
        throw Error("真红详情没有匹配的文件地址，请在原站确认")
    }
    function touchGames(body) {
        const data=JSON.parse(body)
        if (!Array.isArray(data.galgames)) throw Error("TouchGal 搜索响应无效，请完成站点验证")
        return toJSON(data.galgames.filter(item=>Number.isSafeInteger(item.id) && item.id>0 &&
            typeof item.name==="string" && /^[^./\\?#\s]{1,150}$/.test(item.uniqueId||"")).map(item=>({
            id:String(item.id), title:item.name, path:"/"+encodeURIComponent(item.uniqueId),
            cover:/^https:\/\//.test(item.banner||"") ? item.banner : undefined, maker:"TouchGal"
        })))
    }
    function touchResources(body, gameId) {
        const input=JSON.parse(body)
        const rows=Array.isArray(input) ? input : input.resources
        if (!Array.isArray(rows)) throw Error("TouchGal 未返回公开资源")
        const result=[]
        for (const row of rows) {
            if (String(row.gameId)!==String(gameId) || !Array.isArray(row.links)) continue
            for (const link of row.links) {
                const href=String(link.content||"").trim()
                if (!/^https:\/\/pan\.touchgal\.(net|pro)\/s\/[A-Za-z0-9_-]+\/?$/.test(href)) continue
                if (result.some(x=>x.id===href)) continue
                result.push({id:href,title:row.name||"TouchGal 公开文件",
                    info:[...(row.platform||[]),link.size].filter(Boolean).join(" · ")})
            }
        }
        return toJSON(result)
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
    return { key, searchGG, detail, magnetPath, magnet, feed, link, works, workSummary, editions, shinnku, shinnkuLink, touchGames, touchResources, csze }
})()
