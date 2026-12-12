-- 中文输入法在文本框上工作：按 InputText 的形状调用 inputbox ——
-- charlist / charpos / initTextBox。
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path

local Text = require("ink/text")
local TextBox = require("ink/view/textbox")

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end

-- 一个最小的“视图”：只放 textbox 用到的那几样
local function viewOf(words)
    local op = Text.new{ x = 0, y = 0, w = 800, h = 200, size = 24, align = "left" }
    op.paras = { { spans = { { t = words } } } }   -- (Text.new starts one empty)
    local v = {
        editing_text = op,
        text_cur = { p = 1, o = Text.paraLen(op.paras[1]) },
        text_sel = nil,
        afterTextEdit = function(self) self.edits = (self.edits or 0) + 1 end,
        textMark = function() end,
    }
    return v
end

local function boxFor(v)
    local box = { addChars = function() end, delChar = function() end }
    TextBox.attach(box, v)
    return box
end

-- ── 1. charlist / charpos 反映当前文本和光标 ──────────
local v = viewOf("除法的")
local box = boxFor(v)
local cl = box.charlist
ok(type(cl) == "table" and #cl == 3, "charlist 是三个字，得到 " .. tostring(cl and #cl))
ok(cl[1] == "除" and cl[2] == "法" and cl[3] == "的", "charlist 是每字一项")
ok(box.charpos == 4, "charpos 在末尾是 4，得到 " .. tostring(box.charpos))

-- ── 2. 输入法校验「光标前就是输入码」：光标前的字符要读得到 ──
local v2 = viewOf("")
local box2 = boxFor(v2)
ok(box2.charpos == 1, "空文本 charpos 是 1，得到 " .. tostring(box2.charpos))
ok(#box2.charlist == 0, "空文本 charlist 为空，得到 " .. tostring(#box2.charlist))

-- ── 3. 输入拼音：模拟 rawAddChars 把字母写进去 ──────
--    （输入法先把字母写进文本框，记进自己的 preedit）
local v3 = viewOf("")
local box3 = boxFor(v3)
-- 一个字母进来：走 addChars（未包装时 inputbox:addChars 的形式）
local function addOne(v3, letter)
    -- 视图自己的插入：直接改 Text
    v3.text_cur = Text.insert(v3.editing_text, v3.text_cur, letter, nil)
end
addOne(v3, "c")
ok(box3.charlist[1] == "c", "第一个字母进 charlist")
ok(box3.charpos == 2, "charpos 跟着走，得到 " .. tostring(box3.charpos))

-- ── 4. 关键：rawReplaceBeforeCursor 的等价操作 ──────
--    输入法直接改 charlist，再调 initTextBox
local v4 = viewOf("前面的n")
local box4 = boxFor(v4)
local list = box4.charlist            -- 前面的n
ok(#list == 4, "四个字，得到 " .. tostring(#list))
-- 把末尾的 "n" 换成 "你"
table.remove(list)
table.insert(list, "你")
box4:initTextBox(list, true)          -- 输入法的写法
ok(v4.editing_text.paras[1].spans[1].t == "前面的你",
    "initTextBox 把替换写回文本，得到 " .. tostring(v4.editing_text.paras[1].spans[1].t))
ok(box4.charpos == 5, "替换后 charpos 在末尾，得到 " .. tostring(box4.charpos))

-- ── 5. 多字词一起替换 ────────────────────────────
local v5 = viewOf("ni")
local box5 = boxFor(v5)
local list5 = box5.charlist
list5[1] = "你"; list5[2] = "呢"
box5:initTextBox(list5)
ok(v5.editing_text.paras[1].spans[1].t == "你呢", "两个字一起换，得到 " .. tostring(v5.editing_text.paras[1].spans[1].t))

-- ── 6. 中文之后继续输入 ──────────────────────────
local v6 = viewOf("你好")
local box6 = boxFor(v6)
ok(box6.charpos == 3, "两个字后 charpos 是 3，得到 " .. tostring(box6.charpos))

-- ── 7. 多段落：charlist 用 \n 连接 ─────────────
local op7 = Text.new{ x = 0, y = 0, w = 800, h = 200, size = 24, align = "left" }
op7.paras = { { spans = { { t = "第一段" } } }, { spans = { { t = "第二段" } } } }
local v7 = { editing_text = op7, text_cur = { p = 2, o = 0 }, afterTextEdit = function() end, textMark = function() end }
local box7 = boxFor(v7)
local cl7 = box7.charlist
ok(#cl7 == 7, "两段共 7 项（3 + \\n + 3），得到 " .. tostring(#cl7))
ok(cl7[4] == "\n", "第四项是换行，得到 " .. tostring(cl7[4]))
ok(box7.charpos == 5, "第二段开头 charpos 是 5，得到 " .. tostring(box7.charpos))

-- ── 8. isTextEditable ───────────────────────────
ok(box.isTextEditable(box) == true, "可编辑")

print(string.format("cards_ime: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
