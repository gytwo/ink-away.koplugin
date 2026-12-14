package.path = "./?.lua;./tests/mock/?.lua;" .. package.path
local FromNotes = require("ink/cards/fromnotes")
local Make = require("ink/cards/make")

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end
local function strip(t) return (t:gsub("%[([^%[%]]*)%]", "%1")) end

local cases = {
    { "除法的梅花积方法可得结果", { "梅花积方法" }, "除法的[梅花积方法]可得结果" },
    { "除法的梅花积方法可得结果", { "除法", "结果" }, "[除法]的梅花积方法可得[结果]" },
    { "线粒体是细胞的能量工厂", { "线粒体" }, "[线粒体]是细胞的能量工厂" },
    { "The division method gives", { "division" }, "The [division] method gives" },
    -- 出现两次：两处都要遮
    { "重复的词重复的词", { "重复" }, "[重复]的词[重复]的词" },
    { "abc abc abc", { "abc" }, "[abc] [abc] [abc]" },
    -- 两个短语相邻
    { "甲乙丙丁", { "甲", "乙" }, "[甲乙]丙丁" },
    -- 找不到的不管
    { "找不到的词", { "不存在" }, "找不到的词" },
    -- 原文有方括号：不影响
    { "含 [方括号] 的原文", { "方括号" }, "含 [[方括号]] 的原文" },
}

for _i, c in ipairs(cases) do
    local passage, phrases, want = c[1], c[2], c[3]
    local got = FromNotes.markHidden(passage, phrases)
    ok(got == want, string.format("%s + %s -> %s (got %s)", passage, table.concat(phrases, ","), want, got))
    -- 去掉方括号要还原
    ok(strip(got) == passage or passage:find("[", 1, true),
        "去掉方括号能还原: " .. passage)
    -- 有遮时 Make.hasHidden 认可（原文有方括号的除外，那里方括号不是遮）
    local found = false
    for _k, ph in ipairs(phrases) do
        if ph ~= "" and passage:find(ph, 1, true) then found = true end
    end
    if found then ok(Make.hasHidden(got), "hasHidden 认同: " .. got) end
end

-- 空短语、nil 短语不崩
ok(FromNotes.markHidden("原文", {}) == "原文", "没有短语时原样返回")
ok(FromNotes.markHidden("原文", {}) == "原文", "空表原样返回")
ok(FromNotes.markHidden("", { "x" }) == "", "空原文返回空")
ok(FromNotes.markHidden("原文", nil) == "原文", "nil 短语原样返回")

print(string.format("cards_hide: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
