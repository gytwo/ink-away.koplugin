--[[
Reviewing: one card at a time, as a ticket on a stack of the cards still to go.

The question side is shown with the answer side face down (the card's back, in
the deck's colour); a tap on it, Show answer or the page forward key turns it
over. Then four answers, each saying when the card would come back: Again, Hard,
Good (the page forward key) and Easy. Write first turns the face-down half into a
pad to write the answer on before looking; shown, the answer sits beside it.

A cover card hides its parts on the question side, the one asked in the deck's
colour; turned over, that part shows, framed. A card asked both ways shows its
answer side as the question the other way. The last answer can be taken back.
When nothing is left, a summary: how many, how many remembered, the time, the
streak.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local _ = require("ink/l10n")
local Accent = require("ink/accent")
local Base = require("ink/cards/ui/base")
local FSRS = require("ink/cards/fsrs")
local Log = require("ink/cards/log")
local Look = require("ink/cards/look")
local Raster = require("ink/raster")
local Deck = require("ink/cards/deck")
local Theme = require("ink/ui/theme")

local S = Look.S
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local Review = Base:extend{
    name = "inkaway_cards_review",
    wants_pan = true,
    no_hold_tap = true,
    session = nil,     -- ink/cards/session.lua
    title = nil,
    flash_open = true,
}

-- When a card would come back, in short: "<1 min", "10 min", "3 h", "4 d", "2 mo".
local function short(secs)
    if secs < 60 then return _("<1 min") end
    if secs < 3600 then return string.format(_("%d min"), floor(secs / 60 + 0.5)) end
    if secs < 86400 then return string.format(_("%d h"), floor(secs / 3600 + 0.5)) end
    if secs < 86400 * 30 then return string.format(_("%d d"), floor(secs / 86400 + 0.5)) end
    if secs < 86400 * 365 then return string.format(_("%d mo"), floor(secs / (86400 * 30) + 0.5)) end
    return string.format(_("%.1f y"), secs / (86400 * 365))
end
Review.short = short

function Review:setup()
    self.state = "front"
    self.undos = {}
    self.started = os.time()
    self.remembered, self.answered = 0, 0
    self:nextCard()
end

-- The next question, or the summary.
function Review:nextCard()
    self:dropPad()
    local now = os.time()
    local guard = 0
    while true do
        guard = guard + 1
        local e, info = self.session:next(now)
        if not e then
            self.item, self.entry = nil, nil
            self.state = "done"
            self.comes_back = info
            return
        end
        local it = self.host:cardsItem(e)
        if it then
            self.entry, self.item = e, it
            self.state = "front"
            self.shown_at = now
            self.kind = info
            return
        end
        -- (the card is gone: its page was deleted or its deck moved) skip it
        self.session:answered(e, { st = "review", due = now + 86400 * 365 }, FSRS.GOOD, now)
        self.session.done = self.session.done - 1
        if guard > 2000 then self.state = "done"; return end
    end
end

------------------------------------------------------------------------------
-- Drawing
------------------------------------------------------------------------------

function Review:draw(bb, x, y, keeps)
    local sw, sh, pad = self.sw, self.sh, self.pad
    local left = self.session:left()
    local sub
    if self.state ~= "done" then
        sub = string.format(_("%d to go"), left.all) .. "  \u{00B7}  " .. string.format(_("%d done"), self.session.done)
    end
    local acts = {}
    if self.state ~= "done" and #self.undos > 0 then
        acts[1] = { nil, function() self:undo() end, icon = "undo" }
    end
    self:topBar(bb, x, y, self.title or _("Review"), acts, function() self:close() end, keeps, sub)
    -- how far along: a bar under the top bar
    local total = self.session.done + left.all
    if total > 0 then
        local fw = floor(sw * self.session.done / total)
        if fw > 0 then
            Accent.paintBar(bb, x, y + self.top_h - 1, fw, S(5))
            if Accent.get().custom then keeps[#keeps + 1] = { x, y + self.top_h - 1, fw, S(5), 0 } end
        end
    end
    if self.state == "done" then return self:drawDone(bb, x, y, keeps) end
    local it = self.item
    local bar_h = S(118)
    local cx, cy = x + pad + S(4), y + self.top_h + S(22)
    local cw = sw - 2 * pad - S(14)
    local ch = sh - self.top_h - S(22) - bar_h - S(36)
    -- the stack: the cards to go peek out under it
    local behind = min(2, max(0, left.all - 1))
    local step = S(7)
    ch = ch - behind * step
    for k = behind, 1, -1 do
        local bx, by = cx + k * floor(step / 2), cy + k * step
        Look.rounded(bb, bx, by + S(4), cw - k * step, ch, S(22), Look.EDGE)
        Look.rounded(bb, bx + S(2), by + S(4), cw - k * step - S(4), ch - S(2), S(20), k == 1 and Look.WHITE or Look.PANEL)
    end
    local c = it.colour
    local band = Look.bandHeight(ch)
    -- "g<group>" asks a group of parts; "m<part>" is a question saved before
    -- groups existed
    local k1 = it.key:sub(1, 1)
    local cover = (k1 == "g" or k1 == "m") and it.group ~= nil
    local tag
    if self.kind == "new" or it.state.st == "new" then tag = _("New")
    elseif it.state.st == "learn" or it.state.st == "relearn" then tag = _("Learning")
    else tag = _("Review") end
    if it.rev then tag = tag .. " \u{21C4}" end
    local src_label = self.host:cardsSourceLabel(it.src)
    local foot = { left = src_label and ("\u{2197} " .. src_label) or nil }
    local face_w = cw - S(24)
    local out
    if cover or it.hid then
        -- The picture holds the card's face the whole time: the pen writes over the
        -- whole screen (see penArea), so no half is set aside for it to be written on.
        -- A cloze card is the same: its question side is the page with the words
        -- hidden (the front half), its answer side the page with them shown (the back
        -- half), shown whole when the answer is asked for.
        local face_h = ch - band - S(26) - S(24)
        local front, back, scale = self.host:cardsFaces(it.doc, it.page, face_w, face_h)
        if it.hid and self.state == "back" then front = back end
        local o = { c = c, title = it.name, tag = tag, front = front, keeps = keeps, bg = Look.WHITE, foot = foot }
        out = Look.card(bb, cx, cy, cw, ch, o)
        if out.front and scale then self:drawMasks(bb, out.front, scale, keeps) end
        -- what was written is drawn over the screen while writing (see paintTo); the
        -- answer is the picture itself, no "Yours" side by side. The pad's ink starts
        -- here (the pen may not be down yet): the view is told the pad is there.
        if self.wpad and self.state == "front" then
            self:padBegin(out.back_box)
            self:drawPadInk(bb)
            self:drawPadButtons(bb, out.back_box or { x = cx, y = cy, w = cw, h = ch }, out.tag)
        end
    else
        local face_h = floor((ch - band - S(26) - S(24)) / 2)
        local front, back = self.host:cardsFaces(it.doc, it.page, face_w, face_h)
        if it.rev then front, back = back, front end
        -- (nothing under the pad or the side by side view: they are drawn there)
        local shown_back = false
        if self.state == "front" then
            if not self.wpad then shown_back = "covered" end
        elseif not self.pad_used then
            shown_back = back
        end
        out = Look.card(bb, cx, cy, cw, ch, { c = c, title = it.name, tag = tag, front = front, back = shown_back,
            letter = Look.initial(it.name), reveal = _("Tap to see the answer"), keeps = keeps, bg = Look.WHITE,
            foot = foot })
        self.back_box = out.back_box
        if self.state == "front" and not self.wpad then
            self:hit(out.back_box, function() self:show() end)
        end
        if self.wpad and self.state == "front" then self:drawPad(bb, out.back_box) end
        if self.state == "back" and self.pad_used then self:drawCompare(bb, out.back_box, back, keeps) end
    end
    if out.foot_left and it.src then
        self:hit(out.foot_left, function() self.host:cardsGoSource(it.src, it.doc.path, self) end)
    end
    self.card_rect = { x = cx, y = cy, w = cw, h = ch }
    -- the bottom bar
    local by = y + sh - bar_h - S(10)
    if self.state == "front" then self:drawFrontBar(bb, x, by, bar_h, keeps)
    else self:drawGrades(bb, x, by, bar_h, keeps) end
end

-- The hidden parts of a cover card on its question side.
--
-- Every part of the group being asked is hidden (or framed, on the answer side)
-- together: the group is one question, not one question per part.
function Review:drawMasks(bb, face, scale, keeps)
    local it = self.item
    local c = it.colour
    local asked_g = it.group and it.group.g
    for _i, m in ipairs(it.masks or {}) do
        local mx, my = face.ox + floor(m.x * scale), face.oy + floor(m.y * scale)
        local mw, mh = max(6, floor(m.w * scale)), max(6, floor(m.h * scale))
        local asked = asked_g ~= nil and tostring(Deck.groupOf(m)) == tostring(asked_g)
        if self.state == "front" then
            if asked then Look.mask(bb, mx, my, mw, mh, true, c, keeps)
            elseif it.mode == "all" then Look.mask(bb, mx, my, mw, mh, false, c) end
        else
            if asked then Look.maskFrame(bb, mx, my, mw, mh, c, keeps)
            elseif it.mode == "all" then Look.mask(bb, mx, my, mw, mh, false, c) end
        end
    end
end

function Review:drawFrontBar(bb, x, y, h, keeps)
    local pad = self.pad
    local bh = S(58)
    local by = y + floor((h - bh) / 2)
    local gap = S(12)
    local w = self.sw - 2 * pad
    local lw = floor(w * 0.36)
    local label = self.wpad and _("Stop writing") or _("Write first")
    self:hit(Look.pill(bb, x + pad, by, lw, bh, label, "outline", nil, 16), function() self:togglePad() end)
    self:hit(Look.pill(bb, x + pad + lw + gap, by, w - lw - gap, bh, _("Show answer"), "accent", nil, 18, keeps),
        function() self:show() end)
end

-- Four answers, each with when the card would come back.
function Review:drawGrades(bb, x, y, h, keeps)
    local pad = self.pad
    local now = os.time()
    local it = self.item
    local due = FSRS.preview(it.state, now, FSRS.fuzzOf(it.doc.path .. "|" .. tostring(it.page.id) .. it.key))
    local labels = { _("Again"), _("Hard"), _("Good"), _("Easy") }
    local gap = S(10)
    local bw = floor((self.sw - 2 * pad - 3 * gap) / 4)
    local bh = S(76)
    local by = y + floor((h - bh) / 2)
    local dots = Look.colourScreen() and { { 0xC6, 0x28, 0x28 }, { 0xD0, 0x8A, 0x00 }, nil, { 0x24, 0x57, 0xD6 } } or {}
    for g = 1, 4 do
        local bx = x + pad + (g - 1) * (bw + gap)
        local r = { x = bx, y = by, w = bw, h = bh }
        Look.rounded(bb, bx, by, bw, bh, S(18), Look.EDGE)
        if g == 3 then
            Accent.paintRounded(bb, bx, by, bw, bh, S(18))
            if Accent.get().custom then keeps[#keeps + 1] = { bx, by, bw, bh, S(18) } end
        else
            Look.rounded(bb, bx + S(2), by + S(2), bw - S(4), bh - S(4), S(16), Look.WHITE)
        end
        local fg = g == 3 and Accent.get().text or Look.BLACK
        Look.text(bb, labels[g], bx + bw / 2, by + bh * 0.38, 17, fg, { align = "center", bold = true, max_w = bw - S(8) })
        Look.text(bb, short((due[g] or now) - now), bx + bw / 2, by + bh * 0.72, 13,
            g == 3 and fg or Look.MUTED, { align = "center", max_w = bw - S(8) })
        local dc = dots[g]
        if dc then
            local col = Blitbuffer.ColorRGB32(dc[1], dc[2], dc[3], 0xFF)
            Look.disc(bb, bx + S(14), by + S(14), S(5), col, true)
            keeps[#keeps + 1] = { bx + S(8), by + S(8), S(12), S(12), 0 }
        end
        self:hit(r, function() self:grade(g) end)
    end
end

------------------------------------------------------------------------------
-- The summary
------------------------------------------------------------------------------

function Review:drawDone(bb, x, y, keeps)
    local sw, sh, pad = self.sw, self.sh, self.pad
    local c = Look.colour(nil)
    local w = floor(min(sw, sh) * 0.46)
    local h = floor(w * 0.72)
    local sx = x + floor((sw - w) / 2)
    local sy = y + self.top_h + floor((sh - self.top_h) * 0.08)
    -- a stack with a tick on its back
    for k = 2, 1, -1 do
        Look.rounded(bb, sx + k * S(8), sy + (2 - k) * S(8), w - 2 * S(8), h - 2 * S(8), S(16), Look.EDGE)
        Look.rounded(bb, sx + k * S(8) + S(2), sy + (2 - k) * S(8) + S(2), w - 2 * S(8) - S(4), h - 2 * S(8) - S(4),
            S(14), Look.WHITE)
    end
    local tx, ty, tw, th = sx, sy + 2 * S(8), w - 2 * S(8), h - 2 * S(8)
    Look.rounded(bb, tx, ty, tw, th, S(16), Look.EDGE)
    Look.rounded(bb, tx + S(2), ty + S(2), tw - S(4), th - S(4), S(14), Look.WHITE)
    Look.cardBack(bb, tx + S(4), ty + S(4), tw - S(8), th - S(8), c, "\u{2713}", nil, keeps)
    local ly = sy + h + S(40)
    local done = self.session.done
    local heading = done > 0 and _("All done for now") or _("Nothing to review")
    Look.text(bb, heading, x + sw / 2, ly, 24, Look.BLACK, { align = "center", bold = true })
    ly = ly + S(44)
    -- the numbers, in three tiles
    if done > 0 then
        local secs = os.time() - self.started
        local kept = done > 0 and floor((done - self.session.again) / done * 100 + 0.5) or 0
        local tiles = {
            { tostring(done), done == 1 and _("card") or _("cards") },
            { kept .. "%", _("remembered") },
            { string.format("%d:%02d", floor(secs / 60), secs % 60), _("minutes") },
        }
        local gap = S(12)
        local tw2 = floor((sw - 2 * pad - 2 * gap) / 3)
        local th2 = S(92)
        for i, t in ipairs(tiles) do
            local bx = x + pad + (i - 1) * (tw2 + gap)
            Look.rounded(bb, bx, ly, tw2, th2, S(16), Look.PANEL)
            Look.text(bb, t[1], bx + tw2 / 2, ly + th2 * 0.42, 28, Look.BLACK, { align = "center", bold = true })
            Look.text(bb, t[2], bx + tw2 / 2, ly + th2 * 0.78, 13, Look.MUTED, { align = "center", max_w = tw2 - S(8) })
        end
        ly = ly + th2 + S(26)
        local streak = Log.streak()
        if streak > 0 then
            Look.text(bb, string.format(streak == 1 and _("%d day in a row") or _("%d days in a row"), streak),
                x + sw / 2, ly, 16, Look.BLACK, { align = "center" })
            ly = ly + S(30)
        end
    end
    if self.comes_back then
        local mins = max(1, floor((self.comes_back - os.time()) / 60 + 0.5))
        Look.text(bb, string.format(_("Cards you are still learning come back in %d min."), mins), x + sw / 2, ly, 15,
            Look.MUTED, { align = "center", max_w = sw - 2 * pad })
    end
    local bw = Look.pillWidth(_("Done"), 18, S(200))
    self:hit(Look.pill(bb, x + floor((sw - bw) / 2), y + sh - S(110), bw, S(56), _("Done"), "accent", nil, 18, keeps),
        function() self:close() end)
end

------------------------------------------------------------------------------
-- Answering
------------------------------------------------------------------------------

function Review:show()
    if self.state ~= "front" then return end
    self.state = "back"
    self.pad_used = self.wpad and self.wpad.strokes > 0 or false
    self:refresh("ui")
end

function Review:grade(g)
    if self.state ~= "back" or not self.item then return end
    local now = os.time()
    local secs = now - (self.shown_at or now)
    local e, it = self.entry, self.item
    local st, undo = self.host:cardsAnswer(it, g, secs, now)
    undo.entry = e
    self.undos[#self.undos + 1] = undo
    if #self.undos > 20 then table.remove(self.undos, 1) end
    self.session:answered(e, st, g, now)
    self:nextCard()
    -- a full flash now and then clears what e-ink leaves behind
    self.turns = (self.turns or 0) + 1
    local flash = not (self.host.colourPanel and self.host:colourPanel()) and self.turns % 8 == 0
    self:refresh(flash and "full" or "ui")
end

function Review:undo()
    local u = table.remove(self.undos)
    if not u then return end
    local now = os.time()
    self.host:cardsUndo(u, now)
    local e = self.session:undo()
    if e then
        local it = self.host:cardsItem(e)
        if it then
            self.entry, self.item = e, it
            self.state, self.shown_at = "front", now
        end
    end
    self:dropPad()
    self:refresh("ui")
end

function Review:onKeyFwd()
    if self.state == "front" then self:show()
    elseif self.state == "back" then self:grade(FSRS.GOOD)
    else self:close() end
end

function Review:onKeyPrev()
    if self.state == "back" then self:grade(FSRS.AGAIN) end
end

function Review:onSwipe(dir)
    if self.state == "front" and (dir == "north" or dir == "west") and not self.wpad then self:show() end
end

------------------------------------------------------------------------------
-- Write first: a pad on the face-down half
------------------------------------------------------------------------------

-- The pen in hand (Ink Away's pen case): its width in canvas px. A pen the pad
-- cannot use leaves the pad drawing as it did before: a small one.
local function penWidth()
    local ok, Penset = pcall(require, "ink/penset")
    if not ok or type(Penset) ~= "table" or type(Penset.load) ~= "function" then return nil end
    local G = rawget(_G, "G_reader_settings")
    local get = function(key) return G and G.readSetting and G:readSetting(key) or nil end
    local dpi = (Device.screen.getDPI and Device.screen:getDPI()) or 300
    local ok_load, case = pcall(Penset.load, get, { pxmm = dpi / 25.4 })
    local p = ok_load and case and case.cur or nil
    if type(p) ~= "table" then return nil end
    return tonumber(p.width) or nil
end

function Review:togglePad()
    if self.wpad then self:dropPad() else
        self.wpad = { strokes = 0, pen_w = penWidth() }
    end
    self:refresh("ui")
end

function Review:dropPad()
    if self.wpad and self.wpad.bb then self.wpad.bb:free() end
    if self.wpad and self.wpad._mask then self.wpad._mask:free() end
    self.wpad, self.pad_used, self._shot = nil, false, nil
    if self.host then self.host._pad_rect, self.host._pad_target = nil, nil end
    if self._shot_bb then self._shot_bb:free(); self._shot_bb = nil end
    if self._pad_base_bb then self._pad_base_bb:free(); self._pad_base_bb = nil end
end

-- The pad's area: faint lines to write on, and a Clear pill.
-- The ink is kept for the whole screen: the pen writes anywhere on the card, not only
-- inside the box (see penArea). The buffer and the hand-over to the view happen here, so
-- a card with no drawn pad of its own (the cover card) writes the same way.
function Review:padBegin(box)
    local p = self.wpad
    if not (p.bb and p.w == self.sw and p.h == self.sh) then
        if p.bb then p.bb:free() end
        if p._mask then p._mask:free(); p._mask = nil end
        p.bb = Blitbuffer.new(self.sw, self.sh, Blitbuffer.TYPE_BB8)
        p.bb:fill(Blitbuffer.COLOR_WHITE)
        p.w, p.h = self.sw, self.sh
        p.strokes = 0
    end
    p.x, p.y = 0, 0
    if box then
        self.pad_rect = { x = box.x, y = box.y, w = box.w, h = box.h }
    elseif not self.pad_rect then
        -- a card with no pad box of its own (the cover card, see above): the whole card
        self.pad_rect = self.card_rect or { x = 0, y = 0, w = self.sw, h = self.sh }
    end
    -- The view draws the pen onto this pad (not the UI): tell it where the pad is,
    -- and that the pen's stroke goes here (see InkAwayView:onPad / addScreenPoint).
    if self.host then
        self.host._pad_rect = self.pad_rect
        self.host._pad_target = self
    end
end

function Review:drawPad(bb, box)
    local p = self.wpad
    self:padBegin(box)
    Look.rounded(bb, box.x, box.y, box.w, box.h, S(12), Look.TILE)
    Look.rounded(bb, box.x + S(2), box.y + S(2), box.w - S(4), box.h - S(4), S(10), Look.WHITE)
    local line = S(44)
    for ly = box.y + line, box.y + box.h - S(10), line do
        bb:paintRect(box.x + S(16), ly, box.w - S(32), 1, Look.LINE)
    end
    -- what was written, over the lines: the whole screen (the pen writes anywhere on the
    -- card, see penArea), not only the box
    self:drawPadInk(bb)
    if p.strokes == 0 then
        Look.text(bb, _("Write your answer here, then show the answer."), box.x + box.w / 2, box.y + S(26), 13,
            Look.SOFT, { align = "center", max_w = box.w - S(40) })
    end
    self:drawPadButtons(bb, box)
end

-- What was written on the pad over the screen, as a whole paint draws it (anywhere on the
-- card, see penArea). Drawn by the pad and, on the cover card (whose own pad is not
-- drawn), by draw over the whole face.
function Review:drawPadInk(bb)
    local p = self.wpad
    if p and p.bb and p.strokes > 0 then
        bb:colorblitFrom(self:padMask(), 0, 0, 0, 0, self.sw, self.sh, Blitbuffer.COLOR_BLACK)
    end
end

-- The pad's controls at the top right: Clear, and the eraser (a toggle). On the card
-- whose own pad is not drawn (the cover card) they are drawn by draw, over the card.
function Review:drawPadButtons(bb, box, anchor)
    local p = self.wpad
    -- `anchor`: the card's tag (when the card's own pad is not drawn, the cover card):
    -- the buttons go to its left, as tall as it (never over the tag or the top bar)
    local ph, py, right
    if anchor then
        ph, py, right = anchor.h, anchor.y, anchor.x - S(8)
    else
        ph, py, right = S(30), box.y + S(10), box.x + box.w - S(10)
    end
    local cw = Look.pillWidth(_("Clear"), 13, S(64))
    right = right - cw
    self:hit(Look.pill(bb, right, py, cw, ph, _("Clear"), "grey", nil, 13), function()
        p.bb:fill(Blitbuffer.COLOR_WHITE)
        if p._mask then p._mask:fill(Blitbuffer.COLOR_BLACK) end
        p.strokes = 0
        self:refresh("ui")
    end)
    -- The eraser: a toggle beside Clear; its stroke takes the ink back to white.
    local ew = Look.pillWidth(_("Erase"), 13, S(64))
    right = right - ew - S(8)
    local etext = p.erasing and _("Pen") or _("Erase")
    self:hit(Look.pill(bb, right, py, ew, ph, etext, p.erasing and "accent" or "grey", nil, 13), function()
        p.erasing = not p.erasing
        self:refresh("ui")
    end)
end

-- Shown: what was written and the answer, side by side.
-- The pad's answer side (`self.pad_rect`, the question card's answer box) cut out of the
-- screen-sized pad ink: what "Yours" shows (the pen wrote anywhere on the card, but the
-- answer side is what is compared).
local function padAnswerBox(self)
    local p = self.wpad
    local pr = self.pad_rect
    if not (p and p.bb and pr) then return nil end
    local x0 = math.max(0, pr.x - p.x)
    local y0 = math.max(0, pr.y - p.y)
    local w = math.min(p.w - x0, pr.w)
    local h = math.min(p.h - y0, pr.h)
    if w <= 0 or h <= 0 then return nil end
    local out = Blitbuffer.new(w, h, p.bb:getType())
    out:fill(Blitbuffer.COLOR_WHITE)
    out:blitFrom(p.bb, 0, 0, x0, y0, w, h)
    return out
end

function Review:drawCompare(bb, box, back, keeps)
    local p = self.wpad
    if not back then
        -- (a cover card: the answer is the picture above)
        Look.text(bb, _("Yours"), box.x + S(8), box.y + S(12), 12, Look.MUTED, { bold = true })
        local top = box.y + S(24)
        local bh = box.h - S(26)
        local answer = padAnswerBox(self)
        if answer then
            local RenderImage = require("ui/renderimage")
            local s = min(box.w / answer:getWidth(), bh / answer:getHeight())
            local w2, h2 = max(1, floor(answer:getWidth() * s)), max(1, floor(answer:getHeight() * s))
            local small = RenderImage:scaleBlitBuffer(answer, w2, h2, false)
            bb:blitFrom(small, box.x + floor((box.w - w2) / 2), top + floor((bh - h2) / 2), 0, 0, w2, h2)
            if small ~= answer then small:free() end
            answer:free()
        end
        return
    end
    local half = floor((box.w - S(12)) / 2)
    Look.text(bb, _("Yours"), box.x + S(8), box.y + S(12), 12, Look.MUTED, { bold = true })
    Look.text(bb, _("Answer"), box.x + half + S(20), box.y + S(12), 12, Look.MUTED, { bold = true })
    local top = box.y + S(24)
    local bh = box.h - S(26)
    bb:paintRect(box.x + half + S(6), top, 1, bh, Look.LINE)
    local answer = padAnswerBox(self)
    if answer then
        local RenderImage = require("ui/renderimage")
        local s = min(half / answer:getWidth(), bh / answer:getHeight())
        local w2, h2 = max(1, floor(answer:getWidth() * s)), max(1, floor(answer:getHeight() * s))
        local small = RenderImage:scaleBlitBuffer(answer, w2, h2, false)
        bb:blitFrom(small, box.x + floor((half - w2) / 2), top + floor((bh - h2) / 2), 0, 0, w2, h2)
        if small ~= answer then small:free() end
        answer:free()
    end
    if back then
        local RenderImage = require("ui/renderimage")
        local s = min(half / back:getWidth(), bh / back:getHeight())
        local w2, h2 = max(1, floor(back:getWidth() * s)), max(1, floor(back:getHeight() * s))
        local small = RenderImage:scaleBlitBuffer(back, w2, h2, false)
        local ax, ay = box.x + half + S(12) + floor((half - w2) / 2), top + floor((bh - h2) / 2)
        bb:blitFrom(small, ax, ay, 0, 0, w2, h2)
        keeps[#keeps + 1] = { ax, ay, w2, h2, 0 }
        if small ~= back then small:free() end
    end
end

-- Is (x, y) paper to write on: the whole screen of the question side while the pad is
-- open, but not the controls on it (self.hits: Write first, Show answer, Clear, Erase,
-- the foot link, the grade buttons). Used by InkAwayView:onPad: a pen there is the
-- pad's, a pen on a control is the UI's. The answer side (state "back") is not paper:
-- it draws the pad's ink as the answer beside the card's (drawCompare).
function Review:penArea(x, y)
    if not (self.wpad and self.state == "front" and x and y) then return false end
    if x < 0 or y < 0 or x >= self.sw or y >= self.sh then return false end
    for _i, h in ipairs(self.hits or {}) do
        local r = h.r
        if r and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then return false end
    end
    return true
end

local function inPad(self, pos)
    return pos and self:penArea(pos.x, pos.y)
end

-- The width the pen or the eraser draws with: the pen in hand's own, or the view's
-- eraser's (the annotation mode's eraser, see InkAwayView:liveWidth).
local function strokeWidth(self, p)
    local host = self.host
    if host and host.tool == "erase" then
        return host.eraser_width or 40
    end
    if p.erasing then return host and host.eraser_width or 40 end
    return p.pen_w or max(2, S(2)) * 2
end

-- Draw the stroke through the pad's points with Ink Away's own pen raster (ink/raster.lua:
-- the same one the annotation mode's pens use), at the pen (or the eraser) in hand's
-- width. `pts` are in screen coordinates; the pad's own buffer starts at (p.x, p.y)
-- and is p.w x p.h.
local function stroke(self, pts)
    local p = self.wpad
    local r = strokeWidth(self, p) / 2
    -- The eraser takes the ink back to the paper (white): the pad's own Erase button, or
    -- the pen's eraser end (which the view holds as its erase tool while it is down).
    local ink = not p.erasing and not (self.host and self.host.tool == "erase")
    local function put(x, y, len)
        -- (to the pad's own pixels, clipped to it)
        x, y = x - p.x, y - p.y
        if y < 0 or y >= p.h then return end
        if x < 0 then len = len + x; x = 0 end
        if x + len > p.w then len = p.w - x end
        if len > 0 then
            p.bb:paintRect(x, y, len, 1, ink and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_WHITE)
            -- (the mask follows the ink as it goes, so it is never made again)
            p._mask:paintRect(x, y, len, 1, ink and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK)
        end
    end
    Raster.path(pts, r, put)
end

-- A line of the pen from the last point to (x, y), drawn on the screen at once.
-- One stroke of the pen on the pad, fed by the view's own pen pipeline (the one the
-- annotation mode draws with: palm rejection, no threshold, the stabilizer):
-- padStart opens it (a dot), padTo adds a point, padEnd lifts.
function Review:padStart(pos)
    local p = self.wpad
    if not p then return end
    p.last = nil
    p.strokes = p.strokes + 1
    self:padTo(pos)
    -- the first stroke: the whole screen once, without the hint under the ink
    if p.strokes == 1 then
        self._pad_full = true
        UIManager:setDirty(self, function() return "ui" end)
    end
end

function Review:padEnd()
    if self.wpad then self.wpad.last = nil end
end

function Review:padTo(pos)
    local p = self.wpad
    self:padMask()   -- (made once; stroke's put keeps it up to date)
    local last = p.last
    p.last = { x = pos.x, y = pos.y }
    if not last then
        -- the first sample of a stroke: a dot of the pen
        last = p.last
        stroke(self, { pos.x, pos.y })
    else
        stroke(self, { last.x, last.y, pos.x, pos.y })
    end
    local dx, dy = pos.x - last.x, pos.y - last.y
    -- (the area the stroke can have touched: the pen's or the eraser's radius on each side)
    local r = max(S(4), floor(strokeWidth(self, p) / 2 + 0.5))
    local x0, y0 = min(last.x, pos.x) - r, min(last.y, pos.y) - r
    local rect = Geom:new{ x = floor(x0), y = floor(y0), w = floor(abs(dx) + 2 * r + 1), h = floor(abs(dy) + 2 * r + 1) }
    -- only this part of the pad is painted again (see paintTo)
    local erased = p.erasing or (self.host and self.host.tool == "erase")
    local d = self._pad_dirty
    if d then
        local x1, y1 = max(d.x + d.w, rect.x + rect.w), max(d.y + d.h, rect.y + rect.h)
        d.x, d.y = min(d.x, rect.x), min(d.y, rect.y)
        d.w, d.h = x1 - d.x, y1 - d.y
        if erased then d.erased = true end
    else
        self._pad_dirty = { x = rect.x, y = rect.y, w = rect.w, h = rect.h, erased = erased }
    end
    UIManager:setDirty(self, function() return "fast", rect end)
end

-- The pen on the pad goes through the view's own pen pipeline (InkAwayView:onStylusSlot
-- -> penDown/penMove -> the stroke handlers, see padStart/padTo/padEnd, and penOnUI
-- lets a pen on the pad through). A finger never writes the pad while palm rejection
-- is on; without it (no pen) the digits are a finger's and are drawn here, the way
-- they were before.
-- A stroke of the finger here starts at the touch and is continued by pans of that
-- same touch (drawing), so no pan of a touch that was not taken is joined to it.
local function fingerDraws(self)
    local host = self.host
    if not (host and type(host.fingerOnPage) == "function") then return true end
    local ok, mode = pcall(host.fingerOnPage, host)
    if ok and mode then return false end      -- palm rejection on: a finger never draws
    if host._pen_ui then return false end     -- the pen on the pad is the pen's stroke
    return true
end

function Review:onCdTouch(_, ges)
    if inPad(self, ges.pos) and self.wpad and fingerDraws(self) then
        self.wpad.last = nil
        self.wpad.drawing = true
        self.wpad.strokes = self.wpad.strokes + 1
        self:padTo(ges.pos)
        -- the first stroke: the whole pad once, without the hint under the ink
        if self.wpad.strokes == 1 then
            self._pad_full = true
            local r = self.pad_rect
            if r then
                local g = Geom:new{ x = r.x, y = r.y, w = r.w, h = r.h }
                UIManager:setDirty(self, function() return "ui", g end)
            end
        end
        return true
    end
end

function Review:onCdPan(_, ges)
    if self.wpad and self.wpad.drawing and self.wpad.last and inPad(self, ges.pos)
            and fingerDraws(self) then
        self:padTo(ges.pos); return true
    end
end
Review.onCdHoldPan = Review.onCdPan

function Review:onCdPanRel()
    if self.wpad then self.wpad.last = nil; self.wpad.drawing = false end
    return true
end
Review.onCdHoldRel = Review.onCdPanRel

-- While writing, only the pad is drawn again: the rest of the screen is kept.
function Review:paintTo(bb, x, y)
    local d = self._pad_dirty
    if d and self._shot_bb and self.wpad and self.wpad.bb and not self._pad_full then
        -- a few pen samples: only the part they touched, the screen kept from the
        -- last whole paint under it and the pad's ink over it. An erased part is the
        -- pad's paper (its ink white), which the picture under cannot give (it has the
        -- old ink): there the pad's own buffer goes down, and the ink over it.
        self._pad_dirty = nil
        local p = self.wpad
        local x0, y0 = max(d.x, p.x), max(d.y, p.y)
        local x1, y1 = min(d.x + d.w, p.x + p.w), min(d.y + d.h, p.y + p.h)
        if x1 > x0 and y1 > y0 then
            if d.erased then
                -- what was under the ink (the card, its lines, the rest of the writing):
                -- the pad's picture with no ink, or the last whole paint when there is none
                local base = self._pad_base_bb or self._shot_bb
                bb:blitFrom(base, x + x0, y + y0, x0, y0, x1 - x0, y1 - y0)
                bb:colorblitFrom(self:padMask(), x + x0, y + y0, x0 - p.x, y0 - p.y, x1 - x0, y1 - y0,
                    Theme.invert() and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK)
            else
                bb:blitFrom(self._shot_bb, x + x0, y + y0, x0, y0, x1 - x0, y1 - y0)
                bb:colorblitFrom(self:padMask(), x + x0, y + y0, x0 - p.x, y0 - p.y, x1 - x0, y1 - y0,
                    Theme.invert() and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK)
            end
        end
        return
    end
    self._pad_dirty, self._pad_full = nil, nil
    Base.paintTo(self, bb, x, y)
    -- kept for the pad's quick redraws
    if self.wpad and self.state == "front" then
        if self._shot_bb and (self._shot_bb:getWidth() ~= self.sw or self._shot_bb:getHeight() ~= self.sh) then
            self._shot_bb:free(); self._shot_bb = nil
        end
        self._shot_bb = self._shot_bb or Blitbuffer.new(self.sw, self.sh, bb:getType())
        self._shot_bb:blitFrom(bb, 0, 0, x, y, self.sw, self.sh)
        -- the picture under the ink, taken while the pad has none yet (the eraser puts it
        -- back -- see stampEraseRestore in the annotation mode)
        if (self.wpad.strokes or 0) == 0 then
            if not self._pad_base_bb then
                self._pad_base_bb = Blitbuffer.new(self.sw, self.sh, bb:getType())
            end
            self._pad_base_bb:blitFrom(bb, 0, 0, x, y, self.sw, self.sh)
        end
    else
        if self._shot_bb then self._shot_bb:free(); self._shot_bb = nil end
        if self._pad_base_bb then self._pad_base_bb:free(); self._pad_base_bb = nil end
    end
end

-- The pad's ink as a mask (ink 0xFF, paper 0) for colorblitFrom.
-- Made from the ink once; the pen's stamps then paint both, so a pen sample
-- never copies the whole pad.
function Review:padMask()
    local p = self.wpad
    if not (p._mask and p._mask:getWidth() == p.w and p._mask:getHeight() == p.h) then
        if p._mask then p._mask:free() end
        p._mask = Blitbuffer.new(p.w, p.h, Blitbuffer.TYPE_BB8)
        p._mask:blitFrom(p.bb, 0, 0, 0, 0, p.w, p.h)
        p._mask:invertRect(0, 0, p.w, p.h)
    end
    return p._mask
end

function Review:cleanup()
    self:dropPad()
    if self.on_done then pcall(self.on_done, self.session.done) end
end

return Review
