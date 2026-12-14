-- 跨卡组查重 + 新流程（查重 → 裸高亮 → 选卡组 → 制卡）
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path
local Make = require("ink/cards/make")
local Notebook = require("ink/notebook")
local Project = require("ink/project")
local FromNotes = require("ink/cards/fromnotes")

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end

local function newDeck(n_cards)
    local path = os.tmpname()
    os.remove(path)
    local nb = Notebook.new(path)
    nb.w, nb.h = 1200, 1600
    nb.template = { style = "flashcards" }
    nb.pages = {}
    for i = 1, 2 do nb.pages[i] = nb:newPage() end
    nb.pages[1].paper = "flashcards"
    for n = 1, (n_cards or 0) do
        Make.addCard(nb, { front_text = { text = "第" .. n .. "段" }, src = {
            kind = "book", file = "/b/a.epub", title = "A", md5 = "aaa",
            pos0 = "/body/p[" .. n .. "]/text().0" } })
    end
    Project.saveNotebook(nb, path, {}, {})
    return path
end

local function src(n)
    return { kind = "book", file = "/b/a.epub", title = "A", md5 = "aaa",
        pos0 = "/body/p[" .. n .. "]/text().0" }
end

-- replace goes through the card screens (cardsDoc + cardsDeletePages), which is what
-- the real view is: a small host of the real implementations, with the trash off so
-- nothing is written to a trash folder a test cannot make here
local CardsPart = require("ink/view/cards")
local TrashPart = require("ink/view/trash")
local Project2 = require("ink/project")
local function hostFor()
    local h = { _docs = {} }
    function h:cardsDoc(p)
        if not self._docs[p] then
            local data = Project2.load(p)
            self._docs[p] = { nb = require("ink/notebook").fromData(data), path = p, data = data, cache = {}, open = false }
        end
        return self._docs[p]
    end
    h.cardsDeletePages = CardsPart.cardsDeletePages
    h.pagesToTrash = TrashPart.pagesToTrash
    h.trashOn = function() return false end   -- (deleted for good: no trash folder needed)
    h.afterTrash = function() end
    h.cardsSave = function(self, doc, pages, drawn)
        return Project2.saveNotebook(doc.nb, doc.path, {}, {})
    end
    return h
end

local function cardCount(path)
    local doc = FromNotes.open(path)
    local n = 0
    for _i, p in ipairs(doc and doc.nb.pages or {}) do
        if type(p.card) == "table" then n = n + 1 end
    end
    return n
end

-- 两个卡组：A 有第 1 段，B 有第 2 段
local deckA = newDeck(1)
local deckB = newDeck(0)
do
    local nb = Notebook.new(deckB)
    nb.w, nb.h = 1200, 1600
    nb.template = { style = "flashcards" }
    nb.pages = { nb:newPage(), nb:newPage() }
    nb.pages[1].paper = "flashcards"
    Make.addCard(nb, { front_text = { text = "第2段" }, src = src(2) })
    Project.saveNotebook(nb, deckB, {}, {})
end

local decks = { { path = deckA }, { path = deckB } }

-- 1) 跨卡组查重：两条都在不同卡组里
local found = FromNotes.findExisting(decks, {
    { passage = "第1段", src = src(1) },
    { passage = "第2段", src = src(2) },
    { passage = "第3段", src = src(3) },
})
ok(#found == 2, "two found across two decks, got " .. #found)
local by_pos = {}
for _i, d in ipairs(found) do
    by_pos[tostring(d.entry.src.pos0)] = d
    ok(d.path ~= nil, "each knows its deck")
    ok(tonumber(d.index) ~= nil, "and its page")
end
ok(by_pos[src(1).pos0] and by_pos[src(1).pos0].path == deckA, "the first from deck A")
ok(by_pos[src(2).pos0] and by_pos[src(2).pos0].path == deckB, "the second from deck B")

-- 2) 跨卡组替换：各自的卡组都要少一张
ok(FromNotes.replace(found, hostFor()), "replace across decks")
ok(cardCount(deckA) == 0, "deck A is empty now, got " .. cardCount(deckA))
ok(cardCount(deckB) == 0, "deck B is empty now, got " .. cardCount(deckB))

-- 3) 制卡仍正常
ok(select(1, FromNotes.write(deckA, { { passage = "第1段", src = src(1) } })) == 1, "a card can be made")
ok(cardCount(deckA) == 1, "and lands in the deck")

-- 4) 空卡组列表：什么都不报错
ok(#FromNotes.findExisting({}, { { passage = "x", src = src(1) } }) == 0, "no decks, nothing found")
ok(#FromNotes.findExisting(nil, { { passage = "x", src = src(1) } }) == 0, "nil decks too")

os.remove(deckA)
os.remove(deckB)
print(string.format("cards_dupes: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
