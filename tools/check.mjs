import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"
import path from "node:path"
import { fileURLToPath } from "node:url"
process.chdir(path.resolve(path.dirname(fileURLToPath(import.meta.url)), ".."))
const context = vm.createContext({})
const read = name => fs.readFileSync(name, "utf8")
for (const name of ["ink", "player", "providers"]) {
    vm.runInContext(read("Assets/" + name + ".js"), context, {timeout: 3000})
}
const {Player, Parse} = context
const first = JSON.parse(Player.open(read("TestData/probe.ink.json")))
assert.equal(first.text, "步骤一")
assert.equal(first.bg, "cover.png")
Player.next(-1)
const junction = Player.next(-1)
assert.equal(JSON.parse(junction).choices.length, 2)
const save = Player.snapshot()
function end(index) {
    let result = JSON.parse(Player.next(index))
    for (let n=0; n<20 && !result.ended; n++) result = JSON.parse(Player.next(-1))
    assert(result.ended)
    return result.text
}
assert.equal(end(0), "结束甲")
assert.equal(Player.load(save), junction)
assert.equal(end(1), "结束乙")
assert.throws(() => Player.open("{}"))
const loop = {inkVersion:21,root:[[{"->":"loop"},["done",{"#n":"g-0"}],null],"done",{"loop":[{"->":".^"},null]}],listDefs:{}}
context.endless = JSON.stringify(loop)
assert.throws(() => vm.runInContext("Player.open(endless)",context,{timeout:5000}),/单步运行超时/)
// Force one cold-start yield without relying on how fast a CI machine runs.
let slices = 0
const cold = vm.createContext({ inkjs: { Story: class {
    canContinue = true
    currentChoices = []
    ContinueAsync() {
        if (++slices === 2) {
            this.currentText = "恢复成功"
            this.asyncContinueComplete = true
            this.canContinue = false
        }
    }
} } })
vm.runInContext(read("Assets/player.js"), cold)
assert.equal(JSON.parse(cold.Player.open(read("TestData/probe.ink.json"))).text, "恢复成功")
assert.equal(slices, 2)
console.log("PASS inkjs 2.4.1 · scene, choices, two endings, save/load, invalid story")
assert.equal(JSON.parse(Parse.searchGG('<a href="/view.so?id=17">A<b>B</b>&amp;C</a>'))[0].title, 'AB&C')
assert.throws(() => Parse.searchGG('<title>Just a moment</title>'))
assert.equal(Parse.magnet('{"hash":"123"}'), "")
assert.equal(Parse.magnetPath('url:"//other.invalid/"'), "")
assert.equal(Parse.link("https://example.org/banner"), "")
assert.equal(Parse.link("下载 https://pan.quark.cn/s/abc 。"), "https://pan.quark.cn/s/abc")
assert.equal(JSON.parse(Parse.feed('{"items":[{"id":"https://test/galgame/1","title":"测试","content_text":"工具 https://test.com/a.zip"}]}','测'))[0].download, undefined)
const {sources:catalog, titleGroups} = JSON.parse(read("sources.json"))
const expected = [["千恋万花","15"],["魔女的夜宴","53"]]
assert.equal(Parse.key("千 恋＊万花"), Parse.key("千恋万花"))
assert.equal(Parse.key("千恋*万花"), Parse.key("千恋万花"))
const groupFor = title => titleGroups.find(group =>
    [group.title, ...group.aliases].some(alias => Parse.key(alias) === Parse.key(title)))
assert.equal(groupFor("Ｓａｎｏｂａ Witch").title, "魔女的夜宴")
const fixtures = {items:[
    {id:12, is_nsfw:false, display_name:"サノバウィッチ", localized:{"zh-Hans":{value:"魔女的夜宴"}},
        cover_sfw:{url:"https://test/safe"}, cover:{url:"https://test/unclassified"}},
    {id:13, is_nsfw:true, display_name:"Restricted"}, {id:14, display_name:"Unclassified"}
]}
const safe = JSON.parse(Parse.works(JSON.stringify(fixtures),"false"))
assert.equal(safe.length, 1)
assert.equal(safe[0].cover, "https://test/safe")
assert.equal(safe[0].browseSafe, false)
fixtures.items[0].cover_sfw.sexual = "suggestive"
assert.equal(JSON.parse(Parse.works(JSON.stringify(fixtures),"false"))[0].browseSafe, false)
fixtures.items[0].cover_sfw.sexual = "safe"
assert.equal(JSON.parse(Parse.works(JSON.stringify(fixtures),"false"))[0].browseSafe, true)
assert.equal(safe[0].title, "魔女的夜宴")
assert.equal(safe[0].original, "サノバウィッチ")
assert.throws(() => Parse.works("{}", "false"))
const versions = JSON.parse(Parse.editions(JSON.stringify({items:[
    {id:99,state:"valid",work:{id:12}}, {id:33,state:"valid",work:{id:15}}, {id:28,state:"invalid",work:{id:12}}
]}),"12"))
assert.deepEqual(versions.map(x => x.id),["99"])
const filePath="/files/shinnku/0/win/"+encodeURIComponent("千恋万花.7z")
const index='<a href="'+filePath+'">title</a><a href="/files/shinnku/0/win/%2E%2E/x.zip">invalid</a>'
const records=JSON.parse(Parse.shinnku(index,"千恋＊万花","1"))
assert.equal(records[0].editions[0].title,"千恋万花.7z")
assert.equal(JSON.parse(Parse.shinnku(index,"","1")).length,1)
const direct="https://zd.shinnku.top/file/shinnku/0/win/"+encodeURIComponent("千恋万花.7z")
assert.equal(Parse.shinnkuLink('<a href="'+direct+'">get</a>',filePath),direct)
assert.throws(()=>Parse.shinnkuLink('<a href="https://bad.invalid/file.7z">get</a>',filePath))
assert.throws(()=>Parse.shinnkuLink('<a href="'+direct+'x">get</a>',filePath))
assert.throws(()=>Parse.touchGames("<html>Just a moment...</html>"))
const game=JSON.parse(Parse.touchGames(JSON.stringify({galgames:[{id:17,name:"样例",uniqueId:"test"}]})))
assert.equal(game[0].path,"/test")
const official="https://pan.touchgal.net/s/Example"
const resources=JSON.parse(Parse.touchResources(JSON.stringify([
    {gameId:17,links:[{content:official},{content:"https://pan.touchgal.pro.evil.invalid/s/x"}]},
    {gameId:18,links:[{content:"https://pan.touchgal.pro/s/other"}]}
]),"17"))
assert.deepEqual(resources.map(r=>r.id),[official])
assert.equal(JSON.parse(Parse.csze('<a href="display.php?id=10">Entry</a>'))[0].id,"10")
console.log("PASS source fixtures · HTML, JSON Feed, title aliases, safe covers, valid editions, fallback paths")

if (process.argv.includes("--live")) {
    const pause = () => new Promise(ok => setTimeout(ok, 1050))
    async function get(url, init) {
        for (let attempt=0; ; attempt++) {
            try {
                const result = await fetch(url, {...init, signal: AbortSignal.timeout(16000)})
                assert(result.ok, "HTTP " + result.status)
                return [await result.text(), result.url, result.headers]
            } catch (error) {
                if (attempt || init?.method === "POST" || error.code === "ERR_ASSERTION") throw error
                console.warn("Retrying GET on",new URL(url).hostname)
                await pause()
            }
        }
    }
    async function gg() {
        const {hosts:[base], options:o} = catalog.find(x => x.id==="ggbases")
        const items = JSON.parse(Parse.searchGG((await get(base + o.searchPath + "?title=demo&p=0"))[0]))
        assert(items.length > 0)
        const id = items[0].id
        await pause()
        assert(Parse.detail((await get(base + o.viewPath + "?id=" + id))[0]))
        await pause()
        const [page,url,headers] = await get(base + o.magnetPath + "?id=" + id)
        let value = Parse.magnet(page)
        if (!value) {
            const target = Parse.magnetPath(page)
            assert(target.endsWith("id=" + id))
            await pause()
            const cookies = headers.getSetCookie().map(s => s.split(";")[0]).join("; ")
            value = Parse.magnet((await get(new URL(target,url), {method:"POST", headers: {
                Referer:url, "X-Requested-With":"XMLHttpRequest", Cookie:cookies
            }}))[0])
        }
        assert(value.startsWith("magnet:?xt=urn:btih:"))
        console.log("PASS GGBases · search",items.length,"detail + magnet (metadata only)")
        await pause()
        const browse = JSON.parse(Parse.searchGG((await get(base + o.searchPath + "?title=&p=0"))[0]))
        assert(browse.length > 0)
        console.log("PASS GGBases · browse", browse.length)
        for (const [term] of expected) {
            const group = groupFor(term)
            await pause()
            const hits = JSON.parse(Parse.searchGG((await get(base + o.searchPath + "?title=" + encodeURIComponent(group.ggQuery) + "&p=0"))[0]))
            const hit = hits.find(row => [group.title,...group.aliases].some(x => Parse.key(row.title).includes(Parse.key(x))))
            assert(hit, term)
            await pause()
            assert(Parse.detail((await get(base + o.viewPath + "?id=" + hit.id))[0]))
            console.log("PASS GGBases ·", term, "via",group.ggQuery, hits.length, "rows + original site")
        }
    }
    async function kun() {
        const {hosts:[base], options:o} = catalog.find(x => x.id==="kungal")
        const [body] = await get(base + o.feed)
        const rows = JSON.parse(Parse.feed(body,""))
        const pick = rows[0]
        const matches = JSON.parse(Parse.feed(body,pick.title.slice(0,3)))
        assert(matches.some(x => x.id === pick.id))
        await pause()
        const [info] = await get(base + pick.path)
        assert(Parse.detail(info))
        await pause()
        assert(rows.every(row=>!row.download))
        console.log("PASS Kun · feed",rows.length,"keyword + metadata only")
        for (const sort of ["view_7d_desc","resource_updated_desc","rating_desc"]) {
            await pause()
            const filters = sort === "rating_desc" ? "&tag_ids=84" : ""
            const [data] = await get(base + o.browsePath + "?page=1&limit=24&include_nsfw=false&sort=" + sort + filters)
            const games = JSON.parse(Parse.works(data,"false"))
            assert(games.length > 0 && games.some(x => x.cover?.startsWith("https://")), sort)
            const eligible = games.filter(x => x.browseSafe)
            assert(eligible.length > 0)
            console.log("PASS Kun ·",sort + filters,games.length,"works,",eligible.length,"automatic covers")
        }
        for (const [term,id] of expected) {
            await pause()
            const [results] = await get(base + o.searchPath + "?q=" + encodeURIComponent(groupFor(term).title) + "&limit=30&include_nsfw=false")
            const game = JSON.parse(Parse.works(results,"false")).find(x => Parse.key(x.title) === Parse.key(term))
            assert.equal(game?.id,id)
            assert(game.cover?.startsWith("https://"))
            await pause()
            assert(Parse.workSummary((await get(base + o.viewPath.replace("{id}",id)))[0]))
            await pause()
            const [raw] = await get(base + o.resourcePath.replace("{id}",id) + "?state=valid&limit=50")
            const editions = JSON.parse(Parse.editions(raw,id))
            assert(editions.length && editions[0].id !== id)
            await pause()
            const [page] = await get(base + game.path)
            assert(Parse.detail(page))
            console.log("PASS Kun ·",term,"→ work",id,"→ detail +",editions.length,"editions + original site")
        }
    }
    async function direct() {
        const {hosts:[base],options:o}=catalog.find(s=>s.kind==="shinnku")
        const browse=JSON.parse(Parse.shinnku((await get(base+o.browsePath+"/win"))[0],"","1"))
        assert(browse.length)
        for(const term of ["千恋万花","魔女的夜宴"]) {
            await pause()
            const [html]=await get(base+o.searchPath+"?q="+encodeURIComponent(term))
            const rows=JSON.parse(Parse.shinnku(html,term,"1"))
            const row=rows.find(r=>Parse.key(r.title)===Parse.key(term))
            assert(row?.editions.length)
            await pause()
            const link=Parse.shinnkuLink((await get(base+row.path))[0],row.path)
            const reply=await fetch(link,{headers:{Range:"bytes=0-7"},signal:AbortSignal.timeout(30000)})
            assert(reply.ok && reply.url.startsWith("https://"))
            const reader=reply.body.getReader()
            let prefix=Buffer.alloc(0)
            try {
                while(prefix.length<8) {
                    const {value,done}=await reader.read()
                    if(done)break
                    prefix=Buffer.concat([prefix,Buffer.from(value.slice(0,8))])
                }
            } finally { await reader.cancel() }
            assert.equal(prefix.subarray(0,6).toString("hex"),"377abcaf271c")
            console.log("PASS Shinnku",term,row.editions.length,"editions → detail → HTTP",reply.status,"7z header")
        }
    }
    async function csze() {
        const {hosts:[base],options:o}=catalog.find(s=>s.kind==="csze")
        const items=JSON.parse(Parse.csze((await get(base+o.browsePath+"?BoardID=5&Page=1"))[0]))
        assert(items.length>0)
        await pause()
        const [page]=await get(base+items[0].path)
        assert(Parse.magnet(page).startsWith("magnet:?xt=urn:btih:"))
        console.log("PASS Csze ·",items.length,"list rows → detail → magnet metadata")
    }
    await Promise.all([gg(),kun(),direct(),csze()])
}
