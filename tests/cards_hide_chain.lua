-- 已挖好词的高亮 → 挖空卡（不是普通卡）
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path
local FromNotes = require("ink/cards/fromnotes")
local Make = require("ink/cards/make")

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end

-- annotationsviewer 现在的条目（有挖空词）
local function entry(opts)
    return {
        annotation = {},
        key = "k1",
        passage = opts.passage or "除法的梅花积方法可得结果",
        note = opts.note or "",
        note_text = opts.note or "",
        question = "",
        phrases = opts.phrases,
        hide = opts.phrases ~= nil,
        decided = (opts.note ~= nil and opts.note ~= "") or opts.phrases ~= nil,
        label = "某教材",
        src = { kind = "book", file = "/b/a.epub", title = "某教材", md5 = "aaa",
            pos0 = "/body/p[1]/text().0" },
    }
end

-- 1) 有挖空词：应该是挖空卡
local e = entry({ phrases = { "梅花积方法" }, note = "有笔记也有挖空" })
local sp = FromNotes.spec(e)
ok(sp ~= nil, "有挖空词时能制卡")
ok(sp.front_text and sp.front_text.hide == "front", "正面遮住")
ok(sp.back_text and sp.back_text.hide == "back", "背面显示")
ok(sp.front_text.text == "除法的[梅花积方法]可得结果", "挖空词被方括号标出: " .. tostring(sp.front_text.text))
ok(sp.back_text.text == "除法的[梅花积方法]可得结果", "背面也是同一段")

-- 2) 卡里标了 hid（Ink Away 不再反向问）
--    （由 Make.addCard 设置，这里只看 spec 给了 hide 字段）

-- 3) 没挖空词的普通高亮：不是挖空卡
local plain = entry({ phrases = nil, note = "只有笔记" })
local pp = FromNotes.spec(plain)
ok(pp.front_text.hide == nil, "普通卡正面不遮")
ok(pp.back_text.text == "只有笔记", "普通卡背面是笔记")

-- 4) 多个挖空词
local many = entry({ phrases = { "除法", "结果" } })
local mp = FromNotes.spec(many)
ok(mp.front_text.text == "[除法]的梅花积方法可得[结果]", "多个挖空词: " .. tostring(mp.front_text.text))

-- 5) 挖空词在原文里找不到：不制挖空卡（hasHidden 为假）
local lost = entry({ phrases = { "不存在的词" } })
local lp = FromNotes.spec(lost)
ok(lp == nil, "挖空词找不到时不制卡")

print(string.format("cards_hide_chain: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
