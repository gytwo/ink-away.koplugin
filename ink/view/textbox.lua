--[[
The text box as the on-screen keyboards' input methods expect it.

A keyboard's keys only ever call a handful of methods on the box it types into
(see the inputbox in ink/view/textedit.lua): addChars, delChar and the cursor
moves. That is enough for the Latin layouts. A Chinese keyboard's input method
works on the box itself instead: it keeps the pinyin typed so far as characters
in `charlist` with the caret at `charpos`, checks that they are still just
before the caret, then replaces them with the word it settled on and calls
`initTextBox`. Without those the method cannot tell what is being typed from
what is already on the card, gives up on the first letter, and the next key
writes another bare letter -- the pinyin never becomes a word. KOReader's own
zh_CN and stroke layouts work on the box this way, and so does any input method
that puts a candidate bar on them.

So the box gets that shape, over the text this view edits: `charlist` is the
whole text split into characters (paragraphs joined with "\n", as Text.plain
joins them) and `charpos` is the caret's place in it, counted from 1. An input
method may change that list in place and then call `initTextBox`: the list is
written back through this view's own editing, so a word replacing its pinyin
takes the same undo step, redraw and save a typed key does.
]]

local Text = require("ink/text")

local TextBox = {}

-- The characters of a string, one UTF-8 character to an entry (the shape
-- KOReader's util.splitToChars makes; kept here, so the box does not depend on it).
local function charsOf(s)
    local out = {}
    for c in tostring(s or ""):gmatch("[%z\1-\127\194-\253][\128-\191]*") do out[#out + 1] = c end
    return out
end

-- Where `cur` ({ p, o }) sits in the plain text, from 1: every character of the
-- paragraphs above it, the "\n" joining each, then its own offset.
local function plainPos(op, cur)
    local n = 0
    local p = (cur and cur.p) or 1
    for i = 1, p - 1 do
        if op.paras[i] then n = n + Text.paraLen(op.paras[i]) + 1 end
    end
    return n + ((cur and cur.o) or 0) + 1
end

-- The { p, o } of plain-text place `pos` (from 1), in the paragraphs this op has;
-- past the end it is the end of the last one.
local function curAt(op, pos)
    local left = math.max(1, pos or 1) - 1
    local last = math.max(1, #op.paras)
    for p = 1, last do
        local len = op.paras[p] and Text.paraLen(op.paras[p]) or 0
        if left <= len then return { p = p, o = left } end
        left = left - len - 1   -- (the "\n" between paragraphs)
    end
    local p = last
    return { p = p, o = op.paras[p] and Text.paraLen(op.paras[p]) or 0 }
end

-- The view's text again from `chars`, through its own editing: one undo step,
-- one redraw, one save, as a typed key gets (an input method swaps a run of
-- pinyin for a word, so what it leaves is words, not styled text).
local function rewrite(view, chars, at)
    local op = view.editing_text
    if not op then return end
    -- (the caret is the view's; the keyboard may still hand over a last word while
    -- editing is being closed, when there is no caret to read a style from)
    view.text_cur = view.text_cur or { p = 1, o = plainPos(op, { p = 1, o = 0 }) - 1 }
    local style = Text.styleAt(op, view.text_cur) or {}
    local paras, line = {}, {}
    for _i, c in ipairs(chars) do
        if c == "\n" then paras[#paras + 1] = line; line = {}
        else line[#line + 1] = c end
    end
    paras[#paras + 1] = line
    local out = {}
    for _i, cs in ipairs(paras) do
        -- (the style of the text at the caret, without the words it was read from)
        out[#out + 1] = { spans = { { t = table.concat(cs), b = style.b, i = style.i, u = style.u,
            s = style.s, hl = style.hl, c = style.c, sz = style.sz } } }
    end
    view:textMark("type")
    op.paras = out
    -- where the input method put the caret -- after the word it just put in, which
    -- is in the middle of the text when the pinyin was typed there. Only with no
    -- place given does it go to the end.
    view.text_cur = curAt(op, at or (#chars + 1))
    view.text_sel = nil
    view:afterTextEdit()
end

-- Give `inputbox` the shape an input method uses: charlist and charpos over this
-- view's text, and initTextBox to write a list changed in place back into it.
--
-- The list has to be the same table every time, not one built on each read: an
-- input method changes it in place (table.remove the pinyin, table.insert the
-- word) and then calls initTextBox, which is handed nil and so reads the list
-- again. A list built afresh on every read threw those changes away and left the
-- pinyin in the text. So one list is kept, and made again only when it no longer
-- matches the text it was made from (a key typed, an undo, the text replaced).
function TextBox.attach(inputbox, view)
    local list, list_of
    local pos = 1   -- (the method moves the caret itself while it works)

    -- The list as the text is now, and the caret with it: the text changed under
    -- the method when a key was typed or an undo went by, so both are made again.
    local function refresh()
        local op = view.editing_text
        if not op then return nil, 1 end
        local plain = Text.plain(op)
        if list_of ~= plain then
            list, list_of = charsOf(plain), plain
            pos = plainPos(op, view.text_cur)
        end
        return list, pos
    end

    function inputbox:initTextBox(chars_, _)
        local op = view.editing_text
        if not op then return end
        -- what the method means: the list it has, or the one this box keeps
        local changed = (type(chars_) == "table" and chars_) or list
        if type(changed) ~= "table" then return end
        rewrite(view, changed, pos)
        list, list_of = nil, nil   -- (made again from the text as it now is)
        pos = plainPos(op, view.text_cur)
    end

    function inputbox:isTextEditable() return true end

    return setmetatable(inputbox, {
        __index = function(_, k)
            if k == "charlist" then return (refresh()) end
            if k == "charpos" then return select(2, refresh()) end
            return nil
        end,
        __newindex = function(t, k, v)
            if k == "charpos" then
                pos = tonumber(v) or pos
            elseif k == "charlist" then
                -- (set whole, as InputText may: a list written in one go)
                if type(v) == "table" then list, list_of = v, nil; pos = 1 end
            else
                rawset(t, k, v)
            end
        end,
    })
end

return TextBox
