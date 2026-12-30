// Unit test the HTML's controller using an in-memory view. No browser or rendering.
import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"
const standalone = process.argv.includes("--standalone")
const html = fs.readFileSync(standalone ? "build/July.html" : "preview/index.html", "utf8")
const element = () => ({
    children: [], textContent: "", append(child) { this.children.push(child) },
    replaceChildren() { this.children.length = 0 }
})
const ids = new Map([...html.matchAll(/ id="([^"]+)"/g)].map(([,id]) => [id, element()]))
const get = id => ids.get(id)
const saved = new Map()
const sandbox = vm.createContext({
    document: {createElement:element, getElementById:get},
    localStorage: { getItem:k => saved.get(k), setItem:(k,v) => saved.set(k,v) }
})
for (const [,src,body] of html.matchAll(/<script(?: src="([^"]+)")?>([\s\S]*?)<\/script>/g)) {
    if (standalone) assert(!src)
    const code = src ? fs.readFileSync("preview/" + src,"utf8") : body
    vm.runInContext(code, sandbox, {timeout:2000})
}
assert.equal(vm.runInContext("july", sandbox),fs.readFileSync("Example/July/story.ink.json","utf8"))
assert.equal(get("stage").hidden,true)
get("start").onclick()
assert.match(get("line").textContent,/渡轮/)
get("next").onclick()
get("next").onclick()
assert.equal(get("choices").children.length,2)
get("save").onclick()
get("choices").children[0].onclick()
get("back").onclick()
assert.equal(get("resume").hidden,false)
get("resume").onclick()
assert.equal(get("choices").children.length,2)
get("choices").children[1].onclick()
for (let i=0; i<10 && get("notice").textContent!=="终"; i++) get("next").onclick()
assert.match(get("line").textContent,/等我/)
if (standalone) {
    const zip = html.match(/data:application\/zip;base64,([^"]+)/)[1]
    assert(Buffer.from(zip,"base64").equals(fs.readFileSync("Assets/July.zip")))
}
console.log("PASS reader controller · " + (standalone ? "packaged with identical ZIP" : "sources"))
