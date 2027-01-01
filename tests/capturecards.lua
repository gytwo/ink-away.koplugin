-- Cards made straight from a screen clip keep the book and place they came from.
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path
local Capture = require("ink/reader/capture")
local Cards = require("ink/view/cards")
local UIManager = require("ui/uimanager")

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end

local function book(pos, file)
    return {
        ui = { document = { file = file or "/books/Physics.epub" } },
        notesInfo = function()
            return { title = "Physics", md5 = "sum-physics", chapter = "Forces",
                toc_path = { "Physics", "Mechanics", "Forces" } }
        end,
        bookSum = function() return "sum-physics" end,
        position = function() return pos end,
        passageLabel = function(_, src)
            local parts = { type(src.pos0) == "table" and "page 42" or "page 12" }
            if src.chapter and src.chapter ~= "" then parts[#parts + 1] = src.chapter end
            return table.concat(parts, "  \u{00B7}  ")
        end,
    }
end

-- A reflowing book: the source is the location's xpointer, with the title, file
-- and checksum a book card needs to show its foot and go back.
local rolling = Capture._cardSource({ book = book("/body/p[12]/text().0") })
ok(rolling.kind == "book" and rolling.title == "Physics" and rolling.file == "/books/Physics.epub",
    "a clip's card source names the open book")
ok(rolling.md5 == "sum-physics" and rolling.pos0 == "/body/p[12]/text().0",
    "a reflowing book's source keeps its checksum and xpointer")
ok(rolling.chapter == "Forces" and rolling.label == "page 12  ·  Forces",
    "the source stores the chapter and carries it in the page label")
ok(#rolling.toc_path == 3 and rolling.toc_path[1] == "Physics" and rolling.toc_path[3] == "Forces",
    "the source stores the full parent-to-current chapter path")
ok(Cards.cardsSourceLabel(nil, rolling) == "Physics · page 12  ·  Forces",
    "the card foot shows the book and the place it came from")

-- A paged book: a page table is what Book:goToPassage sends as GotoPage.
local paged = Capture._cardSource({ book = book(42) })
ok(paged.kind == "book" and paged.page == 42 and type(paged.pos0) == "table"
    and paged.pos0.page == 42, "a paged book's source stores its current page")
ok(paged.title == "Physics" and paged.file == "/books/Physics.epub" and paged.md5 == "sum-physics"
    and paged.chapter == "Forces" and paged.label == "page 42  ·  Forces", "a paged book's source is complete")
ok(#paged.toc_path == 3 and paged.toc_path[2] == "Mechanics", "a paged book's source keeps the chapter path")

-- Missing book helpers must not stop a card being made.
local bare = Capture._cardSource({ book = { ui = { document = { file = "/books/Bare.epub" } } } })
ok(bare.kind == "book" and bare.file == "/books/Bare.epub" and bare.title == nil,
    "a book without metadata still gives a source that names its file")

-- Both card buttons pass the clip and its book source to the temporary host.
for _, entry in ipairs({ "makeCard", "makeCoverCard" }) do
    local part = { sentinel = entry }
    local called
    local host = { cardsFromSelection = function(_, p, s) called = { "card", p, s } end,
        cardsCoverFromSelection = function(_, p, s) called = { "cover", p, s } end }
    local c = setmetatable({
        book = book("/body/p[12]/text().0"),
        page = { free = function() end }, selection = {},
        closeConfirmation = function() end,
        _clipAsPart = function() return part end,
        _cardsHost = function() return host end,
    }, { __index = Capture })
    UIManager:reset()
    Capture[entry](c)
    local expected = entry == "makeCard" and "card" or "cover"
    ok(called and called[1] == expected and called[2] == part, entry .. " passes the clip to the Cards flow")
    ok(called and called[3] and called[3].kind == "book" and called[3].title == "Physics"
        and called[3].pos0 == "/body/p[12]/text().0" and #called[3].toc_path == 3,
        entry .. " passes the book source too")
    ok(c._keep_cards_view == nil, entry .. " clears the keep flag after handing the clip over")
end

-- cardsCoverFromSelection uses a handed-in source, not the temporary host's
-- (missing) notebook page, and still falls back for a lasso in a notebook.
local function coverHost()
    local seen, edited = {}, {}
    local host = {
        cardsSelectionSource = function() return { kind = "page", path = "/notes.inkaway", name = "Notes", n = 3 } end,
        cardsTakeSelection = function() error("a handed-in front must be used") end,
        closeSelectionMenu = function() end,
        dropSelection = function() end,
        cardsChooseDeck = function(_, _, cb) cb("/decks/Physics.inkaway") end,
        cardsAddTo = function(_, path, spec)
            seen[#seen + 1] = { path = path, spec = spec }
            return 1, { nb = { pages = { { id = 7 } } } }
        end,
        cardsCoverEdit = function(_, path, id, done, cancel)
            edited[#edited + 1] = { path = path, id = id, done = done, cancel = cancel }
        end,
    }
    return host, seen, edited
end
do
    local host, seen, edited = coverHost()
    local front = { ops = {}, box = { x0 = 0, y0 = 0, x1 = 10, y1 = 10 } }
    Cards.cardsCoverFromSelection(host, front, rolling)
    ok(#seen == 1 and seen[1].spec.front == front and seen[1].spec.src == rolling,
        "cover-up from a clip keeps the book source on its new card")
    ok(#edited == 1 and edited[1].id == 7, "cover-up still opens the parts editor for the new card")
    local plain = { ops = {} }
    Cards.cardsCoverFromSelection(host, plain)
    ok(#seen == 2 and seen[2].spec.src and seen[2].spec.src.kind == "page" and seen[2].spec.src.n == 3,
        "cover-up from a notebook lasso still uses its notebook page source")
end

-- cardsFromSelection: both question and answer paths carry the handed-in source.
local function cardHost()
    local seen, pending = {}, {}
    local host = {
        cardsTakeSelection = function() error("a handed-in part must be used") end,
        cardsSelectionSource = function() return { kind = "page", path = "/notes.inkaway", n = 3 } end,
        closeSelectionMenu = function() end,
        dropSelection = function() end,
        getSetting = function() return nil end,
        setSetting = function() end,
        cardsChooseDeck = function(_, _, cb) cb("/decks/Physics.inkaway") end,
        cardsAddTo = function(_, _, spec) seen[#seen + 1] = spec; return 1, {} end,
        cardsDone = function() end,
        showNotice = function() end,
        ask = function() end,
        cardsPendingSheet = function(self) pending[#pending + 1] = self._card_pending end,
        chooseFromList = function(self, o)
            self._choices = o.items
            for _, it in ipairs(o.items) do
                if it.label == "Selection as the answer" or it.label == "Selection as the question" then
                    it.cb()
                end
            end
        end,
    }
    return host, seen, pending
end
do
    local host, seen, pending = cardHost()
    local part, answer = { side = "question" }, { side = "answer" }
    Cards.cardsFromSelection(host, part, rolling)
    ok(#pending == 1 and pending[1].src == rolling and pending[1].front == part,
        "a clip made into the question keeps its book source until the card is finished")
    ok(#seen == 1 and seen[1].back == part and seen[1].src == rolling,
        "a clip made into the answer keeps its book source")
    host._card_pending = pending[1]
    Cards.cardsFinishPending(host, answer)
    ok(#seen == 2 and seen[2].front == part and seen[2].back == answer and seen[2].src == rolling,
        "finishing the clip's question still writes the book source on the card")
end

-- Older book cards without a saved TOC path get one when added while their book
-- is open; cards that already carry one are left alone.
do
    local Make = require("ink/cards/make")
    local Book = require("ink/reader/book")
    local ui = { document = { file = "/books/Physics.epub" } }
    local asked = {}
    local book = { notesInfo = function(_, at)
        asked[#asked + 1] = at
        return { toc_path = { "Physics", "Mechanics" } }
    end }
    package.loaded["apps/reader/readerui"] = { instance = ui }
    Book.by_ui[ui] = book
    local saved = {}
    local host = setmetatable({
        cardsDoc = function() return { nb = Make.newDeck(600, 800), open = false } end,
        cardsSave = function(_, doc) saved[#saved + 1] = doc; return true end,
        setSetting = function() end,
        tell = function() error("saving the card should not fail") end,
    }, { __index = Cards })
    local spec = { front_text = { text = "Question" },
        src = { kind = "book", file = "/books/Physics.epub", pos0 = "/body/p[2]/text().0", title = "Physics" } }
    local index = Cards.cardsAddTo(host, "/decks/Physics.inkaway", spec)
    ok(index ~= nil and #asked == 1 and asked[1] == spec.src.pos0 and #saved == 1,
        "adding an older book card fills its TOC path from the open book's current position")
    ok(spec.src.toc_path and #spec.src.toc_path == 2 and spec.src.toc_path[1] == "Physics",
        "the card's source keeps the filled parent-to-chapter path")
    local kept = { "Existing", "Path" }
    local again = { front_text = { text = "Another" },
        src = { kind = "book", file = "/books/Physics.epub", pos0 = "/body/p[3]", toc_path = kept } }
    Cards.cardsAddTo(host, "/decks/Physics.inkaway", again)
    ok(#asked == 1 and again.src.toc_path == kept, "a saved TOC path is not replaced when the card is added")
    Book.by_ui[ui] = nil
    package.loaded["apps/reader/readerui"] = nil
end

print(string.format("capturecards: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
