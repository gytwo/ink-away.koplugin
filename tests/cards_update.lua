-- 已存在且有笔记的重复项：直接更新卡片背面，不进确认列表
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path

local Notebook = require("ink/notebook")
local Project = require("ink/project")
local Make = require("ink/cards/make")
local Deck = require("ink/cards/deck")
local FromNotes = require("ink/cards/fromnotes")

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end

local function src(n)
    return { kind = "book", file = "/b/a.epub", title = "A", md5 = "aaa",
        pos0 = "/body/p[" .. n .. "]/text().0" }
end

-- 一张卡的一部分测试
local tmp = os.tmpname()
os.remove(tmp)
local nb = Notebook.new(tmp)
nb.w, nb.h = 1200, 1600
nb.template = { style = "flashcards" }
nb.pages = { nb:newPage() }
nb.pages[1].paper = "flashcards"
Make.addCard(nb, { front_text = { text = "第一段原文" }, back_text = { text = "旧笔记" }, src = src(1) })
ok(Project.saveNotebook(nb, tmp, {}, {}), "牌组已保存")

-- 读回来
local doc = FromNotes.open(tmp)
ok(doc ~= nil, "能读回牌组")

-- 找那张卡
local page, index
for i, p in ipairs(doc.nb.pages) do
    if type(p.card) == "table" then page, index = p, i; break end
end
ok(page ~= nil, "找到卡片")

-- 记下原来的卡片状态（模拟记忆）
local before_s = page.card.s
page.card.s = { f = { st = "rev", due = 1234567 } }
local remembered = page.card.s

-- 更新背面
Make.updateBack(doc.nb, page, "新的笔记内容")
ok(page.card.s == remembered, "更新后卡片记忆还在（同一个表）")
ok(page.card.s.f.due == 1234567, "due 日期没变")

-- 正面的文字还在
local function textOf(p)
    local out = {}
    for _i, op in ipairs(p.ops or {}) do
        if op.kind == "text" then
            local t = {}
            for _i2, para in ipairs(op.paras or {}) do
                for _i3, sp in ipairs(para.spans or {}) do t[#t + 1] = sp.t end
            end
            out[#out + 1] = { y = op.y, t = table.concat(t) }
        end
    end
    return out
end

local texts = textOf(page)
local _front, back = Deck.faces(doc.nb.w, doc.nb.h)
local front_text, back_text = "", ""
for _i, t in ipairs(texts) do
    if t.y >= back.y then back_text = back_text .. t.t else front_text = front_text .. t.t end
end
ok(front_text:find("第一段原文", 1, true) ~= nil, "正面还是原文，得到 " .. front_text)
ok(back_text:find("新的笔记内容", 1, true) ~= nil, "背面是新笔记，得到 " .. back_text)
ok(not back_text:find("旧笔记", 1, true), "旧笔记没了")

-- 有笔记的重复项不算「要问的」
local entries = {
    { key = "k1", passage = "第一段原文", note = "新的笔记内容", src = src(1) },
    { key = "k2", passage = "另一段", note = "", src = src(2) },
}
local found = FromNotes.findExisting({ { path = tmp } }, entries)
ok(#found == 1, "只有一条重复，得到 " .. #found)

-- 分类：有笔记 → 更新；没笔记 → 询问
local to_update, asked = {}, {}
for _i, d in ipairs(found) do
    local e = d.entry
    if type(e.note) == "string" and e.note ~= "" and not e.hide and tostring(e.question or "") == "" then
        to_update[#to_update + 1] = d
    else
        asked[#asked + 1] = d
    end
end
ok(#to_update == 1, "有笔记的那条进更新，得到 " .. #to_update)
ok(#asked == 0, "没有要问的")

os.remove(tmp)
print(string.format("cards_update: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
