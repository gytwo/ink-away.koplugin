-- How a paragraph wraps: only spaces make break points, so a style change does not
-- break a line (dc9d903). Chinese has no spaces, so it fills each line and breaks
-- between characters; English breaks at its spaces, and a word wider than the line
-- is cut by characters.
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path

local Text = require("ink/text")

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

-- A measuring context: 10px a character (counted as characters, not bytes, as the
-- fonts on the reader are), plain lines with no ruling.
local function ctx()
    return {
        measure = function(t, _)
            local n = 0
            for _c in tostring(t):gmatch("[%z\1-\127\194-\253][\128-\191]*") do n = n + 1 end
            return n * 10
        end,
        ascent = function(_) return 8 end,
        lineHeight = function(_) return 12 end,
        bold = function(_) return nil end,
        color = function(_) return 0x000000 end,
        highlight = function(_) return nil end,
        mark = function() end,
        lineWidth = function() return 1 end,
        gridStep = 0, gridPhase = 0,
        face = function(_) return nil end,
        ink = function() end,
        done = function() end,
    }
end

-- The lines a paragraph of `spans` makes in a box `w` wide, as text.
local function lines(spans, w)
    local op = Text.new{ x = 0, y = 0, w = w, size = 10, align = "left" }
    op.paras = { { spans = spans } }
    local lay = Text.layout(op, ctx())
    local out = {}
    for _i, ln in ipairs(lay.lines or lay) do
        local t = {}
        for _k, sg in ipairs(ln.segs or {}) do t[#t + 1] = sg.t end
        out[#out + 1] = table.concat(t)
    end
    return out
end

-- ---- a paragraph of one style ----

-- Chinese fills each line and breaks between characters (no spaces to break at).
local zh = lines({ { t = "一二三四五六七八" } }, 50)   -- 5 characters a line
ok(#zh == 2, "8 Chinese characters in 5-character lines are 2 lines, got " .. #zh)
ok(zh[1] == "一二三四五", "the first line is full, got " .. tostring(zh[1]))
ok(zh[2] == "六七八", "the rest goes on, got " .. tostring(zh[2]))

-- English breaks at its spaces.
local en = lines({ { t = "aaa bbb ccc" } }, 70)
ok(#en == 2, "three words in a 7-character line are 2 lines, got " .. #en)
ok(en[1]:find("aaa", 1, true) and en[1]:find("bbb", 1, true), "the first line holds two words")

-- ---- a style change is not a place the line may break ----

-- Chinese cut into spans part way through a line wraps as it does whole.
local whole = lines({ { t = "一二三四五六七八" } }, 50)
local cut3 = lines({ { t = "一二三" }, { t = "四五六七八", b = true } }, 50)
ok(#cut3 == #whole, "a span edge mid-line does not add a line, got " .. #cut3)
ok(table.concat(cut3, "|") == table.concat(whole, "|"),
    "cut at the third character wraps as it does whole: " .. table.concat(cut3, "|"))

local cut1 = lines({ { t = "一" }, { t = "二三四五六七八", b = true } }, 50)
ok(#cut1 == #whole, "cut at the first character wraps the same, got " .. #cut1 .. " lines")
ok(table.concat(cut1, "|") == table.concat(whole, "|"),
    "cut at the first character: " .. table.concat(cut1, "|"))

-- Every character its own span: the same lines again.
local per_char = {}
for _i, c in ipairs({ "一", "二", "三", "四", "五", "六", "七", "八" }) do
    per_char[#per_char + 1] = { t = c }
end
local split = lines(per_char, 50)
ok(table.concat(split, "|") == table.concat(whole, "|"),
    "one span a character wraps as one span for all: " .. table.concat(split, "|"))

-- And an English word cut by a style change is not broken at it either.
local word = lines({ { t = "abcdefghij" } }, 50)
local word_cut = lines({ { t = "abc" }, { t = "defghij", b = true } }, 50)
ok(table.concat(word_cut, "|") == table.concat(word, "|"),
    "an English word cut by a style change wraps as it does whole: " .. table.concat(word_cut, "|"))

-- English with spaces is unaffected: the span edge falls inside a word.
local words = lines({ { t = "hello world" } }, 70)
local words_cut = lines({ { t = "he" }, { t = "llo world", b = true } }, 70)
ok(table.concat(words_cut, "|") == table.concat(words, "|"),
    "English words with a span edge in one of them wrap the same: " .. table.concat(words_cut, "|"))

-- ---- a word wider than the line is cut by characters ----

local long = lines({ { t = "abcdefghij" } }, 30)   -- 3 characters a line
ok(#long == 4, "a 10-character word in 3-character lines is 4 lines, got " .. #long)
ok(long[1] == "abc" and long[4] == "j", "cut by characters: " .. table.concat(long, "|"))

print(string.format("text_wrap: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
