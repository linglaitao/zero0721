// All input is data passed through JSValue. Never evaluate a script from a game.
var Player = (() => {
    let story, frame
    function snapshot() {
        return JSON.stringify({ state: story.state.ToJson(), frame })
    }
    function next(choice) {
        if (choice >= 0) {
            if (!story.currentChoices[choice]) throw Error("选择已失效")
            story.ChooseChoiceIndex(choice)
        }
        let text = "", speaker = "", bg = frame && frame.bg
        let remaining = 300
        const deadline = Date.now() + 3000
        while (story.canContinue && !text && --remaining) {
            // A time slice expiring is a yield. Resume the same line without replaying its effects.
            let slices = 0
            do {
                if (++slices > 9 || Date.now() >= deadline) throw Error("剧本单步运行超时")
                story.ContinueAsync(Math.max(1, Math.min(350, deadline - Date.now())))
            } while (!story.asyncContinueComplete)
            text = (story.currentText || "").trim()
            for (const t of story.currentTags || []) {
                if (t.startsWith("bg:")) bg = t.slice(3).trim()
                if (t.startsWith("who:")) speaker = t.slice(4).trim()
            }
        }
        if (!remaining) throw Error("脚本连续输出了过多空行")
        const choices = story.currentChoices.map(c => c.text)
        frame = { text, speaker, bg: bg || "", choices, ended: !story.canContinue && !choices.length }
        return JSON.stringify(frame)
    }
    function load(save) {
        const restored = JSON.parse(save)
        story.state.LoadJson(restored.state)
        frame = restored.frame
        return JSON.stringify(frame)
    }
    function open(data) {
        const json = JSON.parse(data.replace(/^\uFEFF/, ""))
        if (!Number.isInteger(json.inkVersion) || !Array.isArray(json.root)) throw Error("需要已编译的 Ink JSON")
        story = new inkjs.Story(json)
        story.onError = (msg, type) => { if (type === 2) throw Error(msg) }
        frame = null
        return next(-1)
    }
    return { open, next, snapshot, load }
})()
