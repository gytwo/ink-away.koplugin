package.path = "./?.lua;./tests/mock/?.lua;" .. package.path
local Text = require("ink/text")
local TextBox = require("ink/view/textbox")

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

-- 1. 编辑已经结束（editing_text 为 nil）：不能崩
local v = { editing_text = nil, text_cur = nil,
    afterTextEdit = function() end, textMark = function() end }
local box = { addChars = function() end }
TextBox.attach(box, v)

local okCall = pcall(function() return box:initTextBox({ "a", "b" }, true) end)
ok(okCall, "editing_text 为 nil 时 initTextBox 不崩")
local okCl = pcall(function() return box.charlist end)
ok(okCl, "editing_text 为 nil 时读 charlist 不崩")
local okCp = pcall(function() return box.charpos end)
ok(okCp, "editing_text 为 nil 时读 charpos 不崩")
ok(box.charpos == 1, "charpos 退化为 1")

-- 2. initTextBox 传 nil / 非表：不崩
local op2 = Text.new{ x = 0, y = 0, w = 400, size = 24 }
op2.paras = { { spans = { { t = "原文" } } } }
local v2 = { editing_text = op2, text_cur = { p = 1, o = 2 },
    afterTextEdit = function() end, textMark = function() end }
local box2 = {}
TextBox.attach(box2, v2)
ok(pcall(function() box2:initTextBox(nil, true) end), "initTextBox(nil) 不崩")
ok(pcall(function() box2:initTextBox(123, true) end), "initTextBox(数字) 不崩")
ok(v2.editing_text.paras[1].spans[1].t == "原文", "传非表时文本不变")

-- 3. 空列表：不崩，文本变空
local op3 = Text.new{ x = 0, y = 0, w = 400, size = 24 }
op3.paras = { { spans = { { t = "有字" } } } }
local v3 = { editing_text = op3, text_cur = { p = 1, o = 2 },
    afterTextEdit = function() end, textMark = function() end }
local box3 = {}
TextBox.attach(box3, v3)
ok(pcall(function() box3:initTextBox({}, true) end), "initTextBox({}) 不崩")

-- 4. 没有 text_cur：不崩
local op4 = Text.new{ x = 0, y = 0, w = 400, size = 24 }
op4.paras = { { spans = { { t = "字" } } } }
local v4 = { editing_text = op4, text_cur = nil,
    afterTextEdit = function() end, textMark = function() end }
local box4 = {}
TextBox.attach(box4, v4)
ok(pcall(function() box4:initTextBox({ "新" }, true) end), "没有 text_cur 时 initTextBox 不崩")

print(string.format("cards_ime_robust: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
