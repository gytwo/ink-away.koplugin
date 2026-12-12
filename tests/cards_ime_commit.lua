-- 输入法提交候选词的完整路径：
--   写拼音 -> 校验光标前是输入码 -> 就地换词 -> initTextBox
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path

local Text = require("ink/text")
-- util.splitToChars 的等价物（测试环境没有 KOReader）
local function splitToChars(s)
    local out = {}
    for c in tostring(s or ""):gmatch("[%z\1-\127\194-\253][\128-\191]*") do out[#out + 1] = c end
    return out
end
local util = { splitToChars = splitToChars }
local TextBox = require("ink/view/textbox")

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

local function viewOf(words)
    local op = Text.new{ x = 0, y = 0, w = 800, h = 200, size = 24, align = "left" }
    op.paras = { { spans = { { t = words } } } }
    return {
        editing_text = op,
        text_cur = { p = 1, o = Text.paraLen(op.paras[1]) },
        text_sel = nil,
        afterTextEdit = function(self) self.edits = (self.edits or 0) + 1 end,
        textMark = function() end,
    }
end

local function textOf(v)
    local t = {}
    for _i, p in ipairs(v.editing_text.paras) do
        local s = {}
        for _k, sp in ipairs(p.spans) do s[#s + 1] = sp.t end
        t[#t + 1] = table.concat(s)
    end
    return table.concat(t, "\n")
end

-- 视图里插一个字符，就像按键走 addChars -> Text.insert
local function typeChar(v, c)
    v.text_cur = Text.insert(v.editing_text, v.text_cur, c, nil)
end

-- 输入法校验光标前的字符是输入码
local function codeAtCursor(inputbox, preedit)
    local pos = inputbox.charpos
    if not pos then return false end
    for i = #preedit, 1, -1 do
        pos = pos - 1
        if inputbox.charlist[pos] ~= preedit[i] then return false end
    end
    return true
end

-- 输入法就地换词：改 charlist，再调 initTextBox
local function rawReplaceBeforeCursor(inputbox, count, chars)
    if inputbox.readonly
            or inputbox.isTextEditable and not inputbox:isTextEditable(true) then
        return false
    end
    local start_pos = inputbox.charpos - count
    if start_pos < 1 then return false end
    for _n = 1, count do table.remove(inputbox.charlist, start_pos) end
    local added = util.splitToChars(chars)
    for i = #added, 1, -1 do table.insert(inputbox.charlist, start_pos, added[i]) end
    inputbox.charpos = start_pos + #added
    inputbox.undo_charlist = nil
    inputbox.is_text_edited = true
    inputbox:initTextBox(nil, true)
    return true
end

-- ── 空文本框里打 erli，选「而立」 ────────────────────
local v = viewOf("")
local box = {}
TextBox.attach(box, v)

-- rawAddChars：每个字母都进文本
for _, c in ipairs({ "e", "r", "l", "i" }) do typeChar(v, c) end
ok(textOf(v) == "erli", "打完拼音文本是 erli，得到 " .. textOf(v))
ok(box.charpos == 5, "charpos 在 erli 之后，得到 " .. tostring(box.charpos))

-- codeAtCursor：光标前正是输入码
ok(codeAtCursor(box, { "e", "r", "l", "i" }), "codeAtCursor 认出 erli 就在光标前")

-- 提交
local done = rawReplaceBeforeCursor(box, 4, "而立")
ok(done, "rawReplaceBeforeCursor 成功")
ok(textOf(v) == "而立", "文本变成「而立」，得到 " .. textOf(v))
ok(box.charpos == 3, "charpos 在「而立」之后，得到 " .. tostring(box.charpos))

-- ── 已有文字后面接着打 ───────────────────────────
local v2 = viewOf("除法的")
local box2 = {}
TextBox.attach(box2, v2)
for _, c in ipairs({ "e", "r", "l", "i" }) do typeChar(v2, c) end
ok(textOf(v2) == "除法的erli", "接在后面，得到 " .. textOf(v2))
ok(codeAtCursor(box2, { "e", "r", "l", "i" }), "codeAtCursor 仍认得出")
rawReplaceBeforeCursor(box2, 4, "而立")
ok(textOf(v2) == "除法的而立", "得到「除法的而立」，实际 " .. textOf(v2))

-- ── 提交后接着打下一段拼音 ───────────────────────
for _, c in ipairs({ "n", "i" }) do typeChar(v2, c) end
ok(textOf(v2) == "除法的而立ni", "继续打，得到 " .. textOf(v2))
ok(codeAtCursor(box2, { "n", "i" }), "新的拼音也认得")
rawReplaceBeforeCursor(box2, 2, "你")
ok(textOf(v2) == "除法的而立你", "提交「你」，得到 " .. textOf(v2))

-- ── 单字母词 ──────────────────────────────────
local v3 = viewOf("")
local box3 = {}
TextBox.attach(box3, v3)
typeChar(v3, "a")
rawReplaceBeforeCursor(box3, 1, "啊")
ok(textOf(v3) == "啊", "单字母提交，得到 " .. textOf(v3))

-- ── 在文本中间输入：光标停在刚输入的词之后 ────────
--    （原来是跳到整个文本框的末尾）
local v5 = viewOf("前面后面")
local box5 = {}
TextBox.attach(box5, v5)
-- 把光标放到「前面」之后
v5.text_cur = { p = 1, o = 2 }
-- 打 fasheng
for _, c in ipairs({ "f", "a", "s", "h", "e", "n", "g" }) do
    v5.text_cur = Text.insert(v5.editing_text, v5.text_cur, c, nil)
end
ok(textOf(v5) == "前面fasheng后面", "中间打拼音，得到 " .. textOf(v5))
ok(codeAtCursor(box5, { "f", "a", "s", "h", "e", "n", "g" }), "中间也能认出输入码")
rawReplaceBeforeCursor(box5, 7, "发生")
ok(textOf(v5) == "前面发生后面", "换成「发生」，得到 " .. textOf(v5))
-- 光标应该在「发生」之后，也就是纯文本位置 5
ok(box5.charpos == 5, "光标在「发生」之后（第 5 位），得到 " .. tostring(box5.charpos))

-- 接着打字，应该插在「发生」后面，不是末尾
for _, c in ipairs({ "l", "e" }) do
    v5.text_cur = Text.insert(v5.editing_text, v5.text_cur, c, nil)
end
ok(textOf(v5) == "前面发生le后面", "接着打的字在「发生」后面，得到 " .. textOf(v5))

-- ── 文本末尾输入：光标仍在末尾 ──────────────────
local v6 = viewOf("开头")
local box6 = {}
TextBox.attach(box6, v6)
for _, c in ipairs({ "n", "i" }) do
    v6.text_cur = Text.insert(v6.editing_text, v6.text_cur, c, nil)
end
rawReplaceBeforeCursor(box6, 2, "你")
ok(textOf(v6) == "开头你", "末尾输入，得到 " .. textOf(v6))
ok(box6.charpos == 4, "末尾时光标在最后，得到 " .. tostring(box6.charpos))

print(string.format("cards_ime_commit: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
