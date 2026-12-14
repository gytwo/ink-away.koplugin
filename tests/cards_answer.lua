-- 手稿 → 卡片：答案面拿到的是笔记文字，不是 table 地址
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path
local FromNotes = require("ink/cards/fromnotes")

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end

-- annotationsviewer 现在给出的条目
local function entry(note_text, question)
    return {
        annotation = { datetime = "2026-12-11 10:00:00" },   -- 整个标注对象（以前误放在 note 里）
        key = "k1",
        passage = "除法的梅花积方法可得结果",
        note = note_text or "",
        note_text = note_text or "",
        question = question or "",
        decided = (note_text ~= "" and note_text ~= nil) or (question ~= "" and question ~= nil),
        label = "某本教材",
        src = { kind = "book", file = "/b/a.epub", title = "某本教材", md5 = "aaa",
            pos0 = "/body/p[1]/text().0" },
    }
end

-- 1) 有笔记：正面原文，背面笔记
local sp = FromNotes.spec(entry("这是笔记内容", ""))
ok(sp ~= nil, "spec 有结果")
ok(sp.front_text and sp.front_text.text == "除法的梅花积方法可得结果", "正面是原文")
ok(sp.back_text and sp.back_text.text == "这是笔记内容", "背面是笔记内容，不是地址")
ok(not (sp.back_text.text:find("table:", 1, true)), "背面没有 table: 地址")

-- 2) 有问题：正面问题，背面原文
local sq = FromNotes.spec(entry("", "这道题问什么"))
ok(sq.front_text.text == "这道题问什么", "正面是问题")
ok(sq.back_text.text == "除法的梅花积方法可得结果", "背面是原文")

-- 3) 标签是表：不渲染成地址
local bad = entry("笔记", "")
bad.label = { path = "/x" }
local sb = FromNotes.spec(bad)
ok(sb ~= nil and sb.back_text, "label 是表时仍能制卡")
ok(sb.back_text.text == "笔记", "背面仍是笔记")
ok(sb.back_text.label == nil or type(sb.back_text.label) == "string", "标签不会是表")

-- 4) 裸高亮（side = back）：背面原文
local bare = entry("", "")
bare.side = "back"
local sr = FromNotes.spec(bare)
ok(sr.back_text and sr.back_text.text == "除法的梅花积方法可得结果", "裸高亮选答案：背面是原文")

-- 5) 挖空
local hide = entry("", "")
hide.hide = true
hide.hidden_text = "[除法的]梅花积方法可得结果"
local sh = FromNotes.spec(hide)
ok(sh ~= nil and sh.front_text.hide == "front", "挖空卡正面遮住")

print(string.format("cards_answer: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
