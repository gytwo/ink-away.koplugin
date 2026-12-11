-- 提示文案的占位符：用 T() 的才给 %1，用 string.format 的只能给 %d/%s
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end

-- 照 fromnotes.lua 里的 T
local function T(s, ...)
    if ... == nil then return tostring(s or "") end
    local out = tostring(s or "")
    local n = select("#", ...)
    for i = n, 1, -1 do
        local v = select(i, ...)
        out = out:gsub("%%" .. i, function() return tostring(v) end, 1)
    end
    return out
end

-- 1. T 认 %1 / %2
local s1 = T("Duplicates (%1 of %2)", 1, 2)
ok(s1 == "Duplicates (1 of 2)", "T 认 %1/%2，得到 " .. s1)

local s2 = T("Card kind (%1 of %2)", 3, 30)
ok(s2 == "Card kind (3 of 30)", "T 认 %1/%2，得到 " .. s2)

-- 2. string.format 不认 %1 —— 这就是之前的崩溃
local ok3 = pcall(string.format, "Duplicates (%1 of %2)", 1, 2)
ok(ok3 == false, "string.format 用 %1 会报错（所以标题必须用 T）")

-- 3. 扫源码：标题里用了 %1 的地方必须是 T，不能是 string.format
local f = assert(io.open("ink/cards/fromnotes.lua", "rb"))
local src = f:read("*a")
f:close()

local bad = {}
for line in src:gmatch("[^\n]+") do
    -- string.format 里出现 %1..%9 的（%d %s %. 之类不算）
    local fmt = line:match("string%.format%((.-)%)")
    if fmt and fmt:find("%%%d") then
        bad[#bad + 1] = line:gsub("^%s+", "")
    end
end
ok(#bad == 0, "没有 string.format 用 %1 的地方，找到 " .. #bad ..
    (#bad > 0 and (": " .. bad[1]) or ""))

print(string.format("cards_prompts: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
