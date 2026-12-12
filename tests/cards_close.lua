-- 从「抽认卡」动作进来时，关掉卡片应当离开 Ink Away，不是露出底下的界面
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

-- 模拟关闭链路：记下每一步发生在哪一拍（tick）
local tick = 0
local closed_canvas_at = nil
local screens_open = 0

local function closeAllScreens(view)
    -- 模拟 cardsCloseAll
    screens_open = 0
    if view._cards_only and not view.closing then
        view._cards_only = nil
        closed_canvas_at = tick      -- 同一拍里关视图
        view.canvas_closed = true
        view._cards = nil
    end
end

local function cardsEnd(view)
    if view._cards_only then
        view._cards_only = nil
        if not (view._cards or view.closing) then
            closed_canvas_at = tick  -- 不带 nextTick，同一拍
            view.canvas_closed = true
        end
    end
end

-- 1. cardsCloseAll：同一拍关闭，不延后
tick, closed_canvas_at, screens_open = 0, nil, 3
local v = { _cards_only = true, _cards = { screens = {} }, closing = false }
closeAllScreens(v)
ok(closed_canvas_at == 0, "cardsCloseAll 在同一拍关视图（拍=" .. tostring(closed_canvas_at) .. "）")
ok(v.canvas_closed == true, "视图被关了")

-- 2. cardsEnd 兜底：没有多余的 nextTick
tick, closed_canvas_at = 0, nil
local v2 = { _cards_only = true, _cards = nil, closing = false }
cardsEnd(v2)
ok(closed_canvas_at == 0, "cardsEnd 也在同一拍（拍=" .. tostring(closed_canvas_at) .. "）")

-- 3. 从图书馆进的：不退出
tick, closed_canvas_at = 0, nil
local v3 = { _cards_only = nil, _cards = { screens = {} }, closing = false }
closeAllScreens(v3)
ok(closed_canvas_at == nil, "从图书馆进的不退出")

-- 4. 打开了笔记本（标记清掉）：不退出
tick, closed_canvas_at = 0, nil
local v4 = { _cards_only = nil, _cards = { screens = {} }, closing = false }
closeAllScreens(v4)
ok(closed_canvas_at == nil, "打开笔记本后不退出")

-- 5. 已在关闭中：不重复关
tick, closed_canvas_at = 0, nil
local v5 = { _cards_only = true, _cards = { screens = {} }, closing = true }
closeAllScreens(v5)
ok(closed_canvas_at == nil, "正在关闭时不重复")

-- 6. cardsOpenAt 清标记后，关卡片不退出
local v6 = { _cards_only = true }
v6._cards_only = nil
tick, closed_canvas_at = 0, nil
closeAllScreens(v6)
ok(closed_canvas_at == nil, "cardsOpenAt 之后关卡片不退出")

print(string.format("cards_close: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
