-- 有问题+有笔记：卡型确定，直接更新原卡片（两面都重写）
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
    return { kind = "book", file = "/b/a.epub", title = "A", md5 = "aaa", pos0 = "/body/p[" .. n .. "]" }
end

local tmp = os.tmpname()
os.remove(tmp)
local nb = Notebook.new(tmp)
nb.w, nb.h = 1200, 1600
nb.template = { style = "flashcards" }
nb.pages = { nb:newPage() }
nb.pages[1].paper = "flashcards"
-- 造一张：正面原文，背面笔记
Make.addCard(nb, { front_text = { text = "原文内容" }, back_text = { text = "旧笔记" }, src = src(1) })
Project.saveNotebook(nb, tmp, {}, {})

local doc = FromNotes.open(tmp)
local page
for _i, p in ipairs(doc.nb.pages) do if type(p.card) == "table" then page = p; break end end
ok(page ~= nil, "找到卡片")

-- 模拟记忆
page.card.s = { f = { st = "rev", due = 999 } }
local remembered = page.card.s

-- 有问题+有笔记：重新写两面
local spec = FromNotes.spec{ passage = "原文内容", question = "问什么？", note = "我的笔记", src = src(1) }
Make.updateSides(doc.nb, page, { front = spec.front_text, back = spec.back_text })

ok(page.card.s == remembered, "记忆还在")
ok(page.card.s.f.due == 999, "due 没变")

-- 检查两面的文字
local _front, back = Deck.faces(doc.nb.w, doc.nb.h)
local ft, bt = {}, {}
for _i, op in ipairs(page.ops) do
    if op.kind == "text" then
        local t = {}
        for _j, para in ipairs(op.paras or {}) do
            for _k, sp in ipairs(para.spans or {}) do t[#t + 1] = sp.t end
        end
        local s = table.concat(t)
        if op.y >= back.y then bt[#bt + 1] = s else ft[#ft + 1] = s end
    end
end
local function join(x) return table.concat(x, "") end
local F, B = join(ft), join(bt)
ok(F:find("问什么？", 1, true) ~= nil, "正面是问题，得到 " .. F)
ok(not F:find("原文内容", 1, true), "正面没有原文了")
ok(B:find("原文内容", 1, true) ~= nil, "背面有原文，得到 " .. B)
ok(B:find("我的笔记", 1, true) ~= nil, "背面有笔记")
ok(not B:find("旧笔记", 1, true), "旧笔记没了")

-- 只有笔记：正面应回到原文
local spec2 = FromNotes.spec{ passage = "原文内容", note = "新笔记", src = src(1) }
Make.updateSides(doc.nb, page, { front = spec2.front_text, back = spec2.back_text })
local ft2, bt2 = {}, {}
for _i, op in ipairs(page.ops) do
    if op.kind == "text" then
        local t = {}
        for _j, para in ipairs(op.paras or {}) do
            for _k, sp in ipairs(para.spans or {}) do t[#t + 1] = sp.t end
        end
        local s = table.concat(t)
        if op.y >= back.y then bt2[#bt2 + 1] = s else ft2[#ft2 + 1] = s end
    end
end
local F2, B2 = join(ft2), join(bt2)
ok(F2:find("原文内容", 1, true) ~= nil, "只有笔记时正面是原文，得到 " .. F2)
ok(B2:find("新笔记", 1, true) ~= nil, "背面是新笔记，得到 " .. B2)
ok(page.card.s.f.due == 999, "记忆还在")

os.remove(tmp)
print(string.format("cards_update_sides: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
