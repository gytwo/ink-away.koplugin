-- 有问题又有笔记：答案是「原文 + 笔记」，笔记不丢
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path

local FromNotes = require("ink/cards/fromnotes")

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end

-- 问题优先：问题作为问题，原文+笔记作为答案
local spec = FromNotes.spec{
    passage = "原文内容", question = "这是什么？", note = "我的笔记", src = { pos0 = "x" },
}
ok(spec ~= nil, "生成了 spec")
ok(spec.front_text.text == "这是什么？", "正面是问题，得到 " .. spec.front_text.text)
ok(spec.back_text.text == "原文内容\n我的笔记", "背面是原文+笔记，得到 " .. tostring(spec.back_text.text))

-- 没有笔记时，背面只有原文
local spec2 = FromNotes.spec{ passage = "原文", question = "问？", src = { pos0 = "y" } }
ok(spec2.back_text.text == "原文", "无笔记时只有原文，得到 " .. spec2.back_text.text)

-- 只有笔记：原文为问题，笔记为答案
local spec3 = FromNotes.spec{ passage = "原文", note = "笔记", src = { pos0 = "z" } }
ok(spec3.front_text.text == "原文", "正面是原文")
ok(spec3.back_text.text == "笔记", "背面是笔记")

-- 挖空最高：仍然遮挡
local spec4 = FromNotes.spec{ passage = "原文 [遮盖] 内容", hide = true, question = "问？", note = "笔记",
    src = { pos0 = "w" } }
ok(spec4.front_text.hide == "front", "有挖空时走挖空，问题笔记都不参与")

-- answerPassage 本身
ok(FromNotes.answerPassage("a", "") == "a", "无笔记")
ok(FromNotes.answerPassage("a", "b") == "a\nb", "有笔记换行")
ok(FromNotes.answerPassage("a", nil) == "a", "nil 笔记")

print(string.format("cards_answer_note: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
