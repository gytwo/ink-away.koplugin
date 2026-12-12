-- 开了掌压拒绝（手指只导航）时，手指点已有的文本框也能打开它
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

-- 模拟 view.lua:618-635 的决策顺序（去掉与本问题无关的部分）
-- 返回 "text_tool" / "nav" / "other_tool"
local function decide(view, pos)
    if view.editing_text and view.tool == "text" then return "text_tool" end
    if view.tool == "text" and view:hitTestText(pos.x, pos.y) then return "text_tool" end
    local fmode = view:fingerOnPage()
    if fmode then return "nav" end
    if view.tool == "text" then return "text_tool" end
    return "other_tool"
end

-- ── 1. 掌压开、没在编辑、手指点到框上 ──────────────
local view = {
    tool = "text",
    editing_text = nil,
    palm_reject = true,
    _pen_feeding = false,
    finger_mode = "navigate",
    text_at = { x = 100, y = 100 },
}
function view:fingerOnPage()
    if self._pen_feeding or not self.palm_reject then return nil end
    return self.finger_mode == "nothing" and "nothing" or "navigate"
end
function view:hitTestText(x, y)
    local t = self.text_at
    if t and math.abs(x - t.x) <= 50 and math.abs(y - t.y) <= 20 then return { op = {}, idx = 1 } end
end

ok(decide(view, { x = 100, y = 100 }) == "text_tool",
    "手指点中框 → 交给文字工具（打开它）")
ok(decide(view, { x = 500, y = 500 }) == "nav",
    "手指点空白 → 仍然导航")

-- ── 2. 笔：不受影响 ────────────────────────────
view._pen_feeding = true
ok(decide(view, { x = 500, y = 500 }) == "text_tool",
    "笔点空白 → 文字工具（新建框）")
ok(decide(view, { x = 100, y = 100 }) == "text_tool",
    "笔点中框 → 文字工具")
view._pen_feeding = false

-- ── 3. 没开掌压拒绝：手指本来就能用 ──────────────
view.palm_reject = false
ok(decide(view, { x = 100, y = 100 }) == "text_tool", "没开掌压 → 手指点框可用")
ok(decide(view, { x = 500, y = 500 }) == "text_tool", "没开掌压 → 手指点空白新建")
view.palm_reject = true

-- ── 4. 别的工具下手指点框：仍是导航 ──────────────
view.tool = "pen"
ok(decide(view, { x = 100, y = 100 }) == "nav", "笔工具下手指点框 → 导航")

-- ── 5. 正在编辑时：都交给文字工具 ───────────────
view.tool = "text"
view.editing_text = {}
ok(decide(view, { x = 500, y = 500 }) == "text_tool", "编辑中点空白 → 文字工具（决定关框）")

-- ── 6. 编辑中点另一个框：textToolTouch 里先找框再关 ──
--    模拟 textedit.lua:699-710
local function tapAway(view, pos)
    local other = view:hitTestText(pos.x, pos.y)
    local finished = true        -- finishTextEdit(true)
    if not other then return "closed_only" end
    return finished and "opened_other" or "?"
end
ok(tapAway(view, { x = 100, y = 100 }) == "opened_other", "点另一个框 → 打开它（手指也一样）")
ok(tapAway(view, { x = 500, y = 500 }) == "closed_only", "点空白 → 只关框")

print(string.format("text_touch: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
