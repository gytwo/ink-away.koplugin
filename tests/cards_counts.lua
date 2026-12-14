-- 提示里的数字：192 条，192 已存在，190 有笔记，2 要问
package.path = "./?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end

-- 照 fromnotes.lua 的 T
local function T(s, ...)
    local args = { ... }
    return (tostring(s):gsub("%%(%d)", function(i) return tostring(args[tonumber(i)]) end))
end

local msg = "Of the %1 annotations, %2 already have a card. %3 of those have a note: the cards are updated, so nothing is asked about them. %4 have no note: ..."

local entries = {}
for i = 1, 192 do entries[i] = { key = "k" .. i } end

local dup, to_update, asked = {}, {}, {}
for i = 1, 192 do dup[i] = { entry = entries[i] } end
for i = 1, 190 do to_update[i] = dup[i] end
for i = 191, 192 do asked[#asked + 1] = dup[i] end

ok(#entries == 192, "#entries = 192")
ok(#dup == 192, "#dup = 192")
ok(#to_update == 190, "#to_update = 190")
ok(#asked == 2, "#asked = 2")

local out = T(msg, #entries, #dup, #to_update, #asked)
print("  ")
print("  " .. out)
print("  ")

ok(out:find("Of the 192 annotations", 1, true) ~= nil, "开头是 192，得到: " .. out:sub(1, 40))
ok(out:find("192 already have a card", 1, true) ~= nil, "已存在 192")
ok(out:find("190 of those have a note", 1, true) ~= nil, "有笔记 190")
ok(out:find("2 have no note", 1, true) ~= nil, "无笔记 2")

-- 标题
local title = T("Duplicates (%1 of %2)", 1, #asked)
ok(title == "Duplicates (1 of 2)", "标题 = " .. title)

print(string.format("cards_counts: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
