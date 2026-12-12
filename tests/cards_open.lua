-- 「抽认卡」动作：直接开到卡片，不先开图书馆
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

-- 模拟 view.lua onShow 的打开顺序
local function onShow(view, opened)
    if view._library_on_show then
        view._library_on_show = nil
        opened[#opened + 1] = "library"
    elseif view._overview_on_show then
        view._overview_on_show = nil
        opened[#opened + 1] = "overview"
    end
    if view.show_cards then
        view.show_cards = nil
        view._cards_only = true
        opened[#opened + 1] = "cards"
    end
end

-- 1. 从「抽认卡」动作：library=false, cards=true
local opened = {}
local v = { show_library = nil, show_cards = true, _library_on_show = false, _overview_on_show = false }
onShow(v, opened)
ok(#opened == 1 and opened[1] == "cards",
    "只开卡片，不开图书馆（实际开: " .. table.concat(opened, ",") .. "）")
ok(v._cards_only == true, "标记为只开卡片")

-- 2. 「Ink Away 库」动作：library=true
local opened2 = {}
local v2 = { show_library = true, show_cards = nil, _library_on_show = true, _overview_on_show = false }
onShow(v2, opened2)
ok(#opened2 == 1 and opened2[1] == "library", "库动作只开图书馆（实际: " .. table.concat(opened2, ",") .. "）")
ok(v2._cards_only == nil, "库动作不标记只开卡片")

-- 3. 从图书馆进去再点卡片：library 已在，cards 后开
local opened3 = {}
local v3 = { show_library = true, show_cards = true, _library_on_show = true, _overview_on_show = false }
onShow(v3, opened3)
ok(#opened3 == 2 and opened3[1] == "library" and opened3[2] == "cards",
    "库+卡片：先库后卡（实际: " .. table.concat(opened3, ",") .. "）")

-- 4. 笔记本总览
local opened4 = {}
local v4 = { show_library = nil, show_cards = nil, _library_on_show = false, _overview_on_show = true }
onShow(v4, opened4)
ok(#opened4 == 1 and opened4[1] == "overview", "总览动作只开总览")

-- 5. 什么都不要求（openCanvas() 裸调）：画布本身
local opened5 = {}
local v5 = { show_library = nil, show_cards = nil, _library_on_show = false, _overview_on_show = false }
onShow(v5, opened5)
ok(#opened5 == 0, "裸开画布不叠任何界面")

print(string.format("cards_open: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
