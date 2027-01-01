--[[
Cards made from a book's annotations: a passage highlighted while reading becomes
a question, and the note written under it the answer. One entry of the batch is one
card, and a batch goes into one deck.

The deck is read and written as a file, with no canvas and no Cards screen open:
what reads a book's annotations (KOReader's own, or a plugin that lists them) can
call `FromNotes.make` and pick the deck there and then, or `FromNotes.write` with a
deck already chosen.

The same three ways of making a card from a passage that "Flashcard" offers are
here (see ink/reader/cardsbook.lua):

    { passage = "..." }                    the passage as the question, the answer
                                           left to be written on the card
    { passage = "...", note = "..." }      the passage as the question, the note
                                           written while reading as the answer
    { passage = "...", question = "..." }  a question written for the passage, the
                                           passage as the answer
    { passage = "...", hide = true }       words of the passage marked [like this]
                                           hidden: the card asks for them
    { passage = "...", side = "back" }     the passage on the answer side, the
                                           question left to be written

A passage with a note, a question, or words to hide is put together from what the
entry carries; only the last two are needed when it has none of them.

Each entry may carry `src`, where it came from, kept on the card so it can open
the book at the passage (see cardsItem). Entries that make no card are counted,
not thrown away: an empty passage or note is one.
]]

local _ = require("ink/l10n")
local logger = require("logger")
local Make = require("ink/cards/make")
local Notebook = require("ink/notebook")
local Project = require("ink/project")

local FromNotes = {}

-- A translated text with %1, %2... filled in (as KOReader's template): Lua 5.1's
-- string.format has no %n$ order of its own.
local function T(s, ...)
    local args = { ... }
    return (tostring(s):gsub("%%(%d)", function(i) return tostring(args[tonumber(i)]) end))
end


-- The words to hide in `passage`, as the passage with them in brackets: `phrases`
-- are the words as they read in it, and every place one appears is hidden, the way
-- the reader's own picked words are (see NoteItemWidget.clozeMarks). What is not
-- found is left out, so a phrase the book has since changed cannot break the passage.
function FromNotes.markHidden(passage, phrases)
    local text = tostring(passage or "")
    if text == "" or type(phrases) ~= "table" then return text end
    -- Which characters to hide: a phrase found in the passage marks every character of
    -- that place, found from the end of the one before so the places do not overlap.
    local cs, starts = {}, {}
    local off = 0
    for c in text:gmatch("[%z\1-\127\194-\253][\128-\191]*") do
        cs[#cs + 1] = c
        starts[#starts + 1] = off
        off = off + #c
    end
    local hide = {}
    for _i, phrase in ipairs(phrases) do
        local p = tostring(phrase or "")
        if p ~= "" and #cs > 0 then
            local from = 1
            while from <= #cs do
                local a = text:find(p, starts[from] + 1, true)
                if not a then break end
                -- the characters whose bytes fall in [a, a + #p - 1]
                local first, lastc
                for i = from, #cs do
                    local s0 = starts[i] + 1
                    local e0 = s0 + #cs[i] - 1
                    if e0 >= a and s0 <= a + #p - 1 then
                        if not first then first = i end
                        lastc = i
                    end
                end
                if not first then break end
                for i = first, lastc do hide[i] = true end
                from = lastc + 1
            end
        end
    end
    -- the passage again, each run to hide in brackets
    local out, open = {}, false
    for i, c in ipairs(cs) do
        local h = hide[i] == true
        if h ~= open then out[#out + 1] = h and "[" or "]"; open = h end
        out[#out + 1] = c
    end
    if open then out[#out + 1] = "]" end
    return table.concat(out)
end

-- The answer side of a card made from a highlight that has a question: the passage, and -- when
-- there is one -- the note under it, a paragraph of its own so the two read apart. The note is
-- not dropped just because the question was written first: the question says what to answer, the
-- passage answers it, and the note is what the reader added about it.
function FromNotes.answerPassage(passage, note)
    local text = tostring(passage or "")
    local n = tostring(note or ""):gsub("\r", ""):gsub("%s+$", "")
    if n == "" then return text end
    return text .. "\n" .. n
end

-- The card a batch entry asks for: a Make.addCard spec, or nil when the entry
-- carries nothing to ask.
function FromNotes.spec(e)
    if type(e) ~= "table" or e.skip then return nil end
    local src = e.src
    -- (what is written under a side: a name, never a table or a function, which would
    -- show on the card as its address)
    local label = type(e.label) == "string" and e.label or nil
    -- Ink on a book's page as a side of the card (ink/annot/preview.lua gives it as
    -- { ops, box }): an entry can bring one where a passage of words would go -- the
    -- drawing is the card, not something read off the page -- so it needs no passage to
    -- fall back on. `question` may come with it, to go on the other side.
    if type(e.front) == "table" or type(e.back) == "table" then
        local question = tostring(e.question or "")
        local spec = { src = src }
        if type(e.front) == "table" and type(e.front.ops) == "table" and #e.front.ops > 0 then
            spec.front = e.front
            if question ~= "" then
                spec.back_text = { text = question, label = label }
            elseif tostring(e.note or "") ~= "" then
                spec.back_text = { text = e.note, label = label }
            end
        elseif type(e.back) == "table" and type(e.back.ops) == "table" and #e.back.ops > 0 then
            spec.back = e.back
            if question ~= "" then
                spec.front_text = { text = question, label = label }
            elseif tostring(e.note or "") ~= "" then
                spec.front_text = { text = e.note, label = label }
            end
        else
            return nil
        end
        if type(e.masks) == "table" then
            spec.masks = e.masks
            spec.mode = e.mode
        end
        return spec
    end
    local passage = tostring(e.passage or "")
    if passage == "" then return nil end
    if e.hide then
        local marked = e.hidden_text or FromNotes.markHidden(passage, e.phrases)
        if not Make.hasHidden(marked) then return nil end
        return { front_text = { text = marked, hide = "front", label = label },
            back_text = { text = marked, hide = "back", label = label }, src = src }
    end
    local question = tostring(e.question or "")
    if question ~= "" then
        return { front_text = { text = question, label = label },
            back_text = { text = FromNotes.answerPassage(passage, e.note), label = label }, src = src }
    end
    local note = tostring(e.note or "")
    if note ~= "" then
        return { front_text = { text = passage, label = label },
            back_text = { text = note, label = label }, src = src }
    end
    -- the passage on its own: as the question, the answer left to be written (the
    -- default), or on the back, the question left to be written
    if e.side == "back" then
        return { back_text = { text = passage, label = label }, src = src }
    end
    return { front_text = { text = passage, label = label }, src = src }
end

-- A deck's file, read: { nb = notebook, path = path, data = what was read }, or
-- nil and why. The file is read rather than asked about first: reading says both
-- whether it is there and whether it is a deck.
function FromNotes.open(path)
    if type(path) ~= "string" or path == "" then return nil, "no deck" end
    local data, err = Project.load(path)
    if not (data and Project.isNotebook(data)) then return nil, err or "not a deck" end
    return { nb = Notebook.fromData(data), path = path, data = data }
end

-- Write `entries` into the deck at `path`. Returns the number of cards made, and
-- whether the deck was written: a batch too big for the disk still says how many
-- cards it made. `now` is when the cards are dated (os.time by default).
-- The passage's place filled in for its card ("page 5  \u{00B7}  Chapter 2"), when the
-- book it is from is open: the card's foot shows it, and it is worked out the same way
-- a card made in the book gets its own (see BoardBook:passageLabel). A book that is not
-- open has no page to work out, so nothing is added and the foot shows the title alone.
local function withLabel(src)
    if type(src) ~= "table" or not src.pos0 then return src end
    pcall(function()
        local ReaderUI = require("apps/reader/readerui")
        local ui = ReaderUI.instance
        if not (ui and ui.document and ui.document.file == src.file) then return end
        local Book = require("ink/reader/book")
        local book = Book.by_ui and Book.by_ui[ui]
        if not book then return end
        -- the chapter the position falls in, from the book's own contents (what a card
        -- made on the board gets from Book:highlightKey)
        if book.notesInfo then
            local info = book:notesInfo(src.pos0)
            if (not src.chapter or src.chapter == "") and info and info.chapter and info.chapter ~= "" then
                src.chapter = info.chapter
            end
            if info and type(info.toc_path) == "table" and #info.toc_path > 0 then
                src.toc_path = info.toc_path
            end
        end
        if book.passageLabel then src.label = book.passageLabel(src) end
    end)
    return src
end

-- Does this card come from the same annotation as `e`? The passage's position in the
-- book says so: the same annotation is read at the same place every time, and the
-- book's checksum keeps a position in one book from matching a position in another.
local function sameSource(src, e, card_kind)
    local want = type(e) == "table" and e.src
    if type(src) ~= "table" or type(want) ~= "table" then return false end
    if src.pos0 == nil or want.pos0 == nil then return false end
    if tostring(src.pos0) ~= tostring(want.pos0) then return false end
    if src.md5 and want.md5 and src.md5 ~= want.md5 then return false end
    -- An entry that says where it puts its ink is the card of that kind only: the same ink
    -- makes a question card (front: the question, back: the drawing) and a cover card (the
    -- drawing itself, parts of it hidden) -- two cards of one place. Without this, making
    -- the second is told it is already there, because the first one is.
    -- (`side`: where an entry puts its ink. A passage of words has none, and is asked
    -- about as before: one annotation, one card.)
    if e and e.side then
        local want_kind = e.side == "front" and "cover" or "basic"
        if card_kind and card_kind ~= want_kind then return false end
    end
    return true
end

-- The cards that came from one of `entries`, wherever they are: `decks` is a list of
-- { path = ... } (InkAwayView:cardsDecks) or of paths. Asks nothing of where the new
-- cards would go, since a deck is picked last. Returns, one per annotation that already
-- has a card, { entry = e, path = the deck, index = the page in it }: what a new run of
-- cards would duplicate. Nothing is changed.
function FromNotes.findExisting(decks, entries)
    local out = {}
    for _d, d in ipairs(decks or {}) do
        local path = type(d) == "table" and d.path or d
        local doc = path and FromNotes.open(path)
        if doc then
            for _i, e in ipairs(entries or {}) do
                local seen = false
                for k = 1, #out do if out[k].entry == e then seen = true; break end end
                if not seen then
                    for i, page in ipairs(doc.nb.pages or {}) do
                        local card = page.card
                        if type(card) == "table"
                                and sameSource(card.src, e, card.kind or "basic") then
                            out[#out + 1] = { entry = e, path = path, index = i, page = page, card = card }
                            break
                        end
                    end
                end
            end
        end
    end
    return out
end

-- Take the cards `dups` (from findExisting) out of their decks, the way the deck screen
-- deletes one (InkAwayView:cardsDeletePages): the pages into the trash -- unless the
-- reader turned the trash off, which is that screen's own setting -- then off the
-- notebook, the deck saved through the card screens, and an open canvas reloaded. The
-- duplicates may be spread over several decks; each is changed once. Returns true, or
-- nil and why.
function FromNotes.replace(dups, host)
    local by_path, order = {}, {}
    for _i, d in ipairs(dups or {}) do
        local path = d.path
        local index = tonumber(d.index)
        if path and index then
            if not by_path[path] then by_path[path] = {}; order[#order + 1] = path end
            by_path[path][#by_path[path] + 1] = index
        end
    end
    for _i, path in ipairs(order) do
        local doc = host:cardsDoc(path)
        if not doc then return nil, "could not read the deck" end
        -- (quiet: the run says what was made and how many old cards went, once)
        local ok = host:cardsDeletePages(doc, by_path[path], true)
        if not ok then return nil, "could not save the deck" end
    end
    return true
end

-- Write the back of the cards in `items` (from findExisting) again, from the notes of the
-- annotations they came from: the card stays as it is otherwise -- its front, its ink, its masks,
-- and everything the deck remembers of it -- so a note written since the card was made lands on
-- the card instead of a new one starting with nothing known of it. The decks are read once each,
-- and saved through the card screens, which clears what they cached and tells the cloud sync.
-- Returns how many were written, or nil and why.
function FromNotes.refresh(items, host)
    local by_path, order = {}, {}
    for _i, d in ipairs(items or {}) do
        local path, index = d.path, tonumber(d.index)
        if path and index then
            local spec = FromNotes.spec(d.entry)
            if spec and (spec.front_text or spec.back_text) then
                if not by_path[path] then by_path[path] = {}; order[#order + 1] = path end
                by_path[path][#by_path[path] + 1] = { index = index, sides = {
                    front = spec.front_text, back = spec.back_text } }
            end
        end
    end
    local written = 0
    for _i, path in ipairs(order) do
        local doc = host and host.cardsDoc and host:cardsDoc(path) or FromNotes.open(path)
        if not doc then return nil, "could not read the deck" end
        local nb, touched = doc.nb, {}
        for _k, it in ipairs(by_path[path]) do
            local page = nb.pages[it.index]
            if page and type(page.card) == "table" then
                Make.updateSides(nb, page, it.sides)
                touched[#touched + 1] = page
                written = written + 1
            end
        end
        if #touched > 0 then
            if host and host.cardsSave then
                local ok = host:cardsSave(doc, touched, true)
                if not ok then return nil, "could not save the deck" end
            else
                local ok, err = Project.saveNotebook(nb, doc.path or path, {},
                    { export = doc.data and doc.data.export })
                if not ok then return nil, err end
            end
        end
    end
    return written
end

function FromNotes.write(path, entries, now)
    now = now or os.time()
    local doc, why = FromNotes.open(path)
    if not doc then return nil, 0, why end
    local made = 0
    for _i, e in ipairs(entries or {}) do
        if type(e.src) == "table" then e.src = withLabel(e.src) end
        local spec = FromNotes.spec(e)
        if spec and Make.addCard(doc.nb, spec, now) then made = made + 1 end
    end
    if made == 0 then return 0, 0 end
    local cache = {}   -- (the cards are new pages: nothing of them is read yet)
    local ok, err = Project.saveNotebook(doc.nb, doc.path, cache, { export = doc.data and doc.data.export })
    if not ok then
        logger.warn("Ink Away cards: could not save the deck", doc.path, err)
        return nil, made, err
    end
    return made, made
end

-- Make the cards: what this run would duplicate, then the bare highlights it has to
-- ask about, then the deck, and the cards. Nothing about a deck is asked until the
-- cards themselves are settled, since where they go is the last thing to decide.
--
--   entries  what to make cards of (see ink/cards/fromnotes.lua)
--   done     called once they are written: (made, why)
--
-- An annotation that already has a card, in any deck, and has a note, is not a duplicate
-- to ask about: the card's back is written again from the note, which keeps the card, and
-- what the deck remembers of it, where a new one would start knowing nothing of it. Any
-- other that already has a card is put to the reader on its own: replaced (the old card
-- goes to the trash, a new one is made where the new cards go) or kept (this run leaves
-- that annotation out). Then a bare highlight is settled the same way -- as the question,
-- as the answer, words of it hidden, or left out -- and only then the deck is picked and
-- everything settled at once: the cards written, the old ones gone, the backs written again.
function FromNotes.make(entries, done)
    local UIManager = require("ui/uimanager")
    local Notification = require("ui/widget/notification")
    local host
    local ok = pcall(function() host = require("ink/launcher").newHost() end)
    if not (ok and host) then
        if done then done(nil, "Ink Away is not ready") end
        return
    end
    local function tell(text) UIManager:show(Notification:new{ text = text, timeout = 3 }) end

    -- 1. already there, in any deck
    local dup = FromNotes.findExisting(host:cardsDecks(), entries)
    local replace = {}
    local to_update = {}   -- already there and its annotation has a note and nothing else
    -- A note on its own is written again into the card already there, which keeps the card and
    -- everything the deck remembers of it. Anything else is asked about: a question can have been
    -- reworded (a different card), words picked out are settled on the card's own screen, and a
    -- bare highlight has no card kind at all. Nothing is asked here at all for an annotation that
    -- has no card yet: askBare below is the only other place that asks, and only about bare ones.
    local asked = {}
    for _i, d in ipairs(dup) do
        local e = d.entry
        local has_note = type(e.note) == "string" and e.note ~= ""
        local has_question = tostring(e.question or "") ~= ""
        if has_note and not has_question and not e.hide then
            to_update[#to_update + 1] = d
        else
            asked[#asked + 1] = d
        end
    end
    local left = {}      -- what this run still makes a card of
    local ways = {}      -- how a bare highlight is made (see FromNotes.ask)

    -- 4. the deck, then the cards: everything this run settled, all at once
    local function pickDeck()
        local to_make = {}
        for _i, e in ipairs(left) do to_make[#to_make + 1] = e end
        -- What the run did, in words: what was made, and -- only when there was any -- what was
        -- written again and what went.
        local function report(made, updated, removed, why)
            local parts = {}
            if made and made > 0 then
                parts[#parts + 1] = made == 1 and _("1 card added.") or string.format(_("%d cards added."), made)
            end
            if updated and updated > 0 then
                parts[#parts + 1] = updated == 1 and _("1 card updated.") or string.format(_("%d cards updated."), updated)
            end
            if removed and removed > 0 then
                parts[#parts + 1] = removed == 1 and _("1 old card removed.") or string.format(_("%d old cards removed."), removed)
            end
            if #parts == 0 then
                parts[1] = _("Nothing to turn into cards.") ..
                    (why and ("\n" .. tostring(why)) or "")
            end
            tell(table.concat(parts, " "))
        end
        local function settle(path)
            local made, written, why = FromNotes.write(path, to_make)
            local updated = 0
            if #to_update > 0 then
                local n, err = FromNotes.refresh(to_update, host)
                if n then updated = n
                else tell(_("The cards could not be updated.") .. "\n" .. tostring(err)) end
            end
            -- The old cards of the annotations replaced go now, and only if there are new
            -- ones to take their place: a run whose cards could not be written leaves the
            -- deck as it was rather than emptying it.
            local removed = 0
            if (made and made > 0) then
                local gone = {}
                for _k, x in ipairs(dup) do if replace[x.entry] then gone[#gone + 1] = x end end
                if #gone > 0 then
                    local ok, err = FromNotes.replace(gone, host)
                    if ok then removed = #gone
                    else tell(_("The old cards could not be removed.") .. "\n" .. tostring(err)) end
                end
            elseif written and written > 0 then
                report(nil, updated, nil, string.format(_("%d cards made, but the deck could not be saved."), written))
                if done then done(nil, why) end
                return
            end
            report(made, updated, removed, why)
            if done then done(made, why) end
        end
        if #to_make == 0 then
            -- nothing new to write: only the cards already there, whose backs are written again
            if #to_update == 0 then
                report(0, 0, 0)
                if done then done(0) end
                return
            end
            settle(nil)
            return
        end
        -- The number is worked out here, not by the caller: what is made is what the filters,
        -- the cards already there and the bare highlights settled leave, which the caller cannot
        -- know when it hands the annotations over. What is done beside making cards is said
        -- under the title, so picking a deck for two cards reads as that and not as the deck
        -- the whole batch goes into.
        local n, u = #to_make, #to_update
        local note
        if u > 0 then
            note = u == 1 and _("1 card already there is updated as well.")
                or string.format(_("%d cards already there are updated as well."), u)
        end
        host:cardsChooseDeck(n == 1 and _("Make 1 new card, in which deck?")
            or string.format(_("Make %d new cards, in which deck?"), n), function(path)
            settle(path)
        end, note)
    end

    -- 3. the bare highlights: each as the question, the answer, words hidden, or not.
    -- One left out is off the run altogether, so the deck sheet counts only the cards
    -- to be made.
    local function askBare()
        local bare = {}
        for _i, e in ipairs(left) do if not e.decided then bare[#bare + 1] = e end end
        local function after()
            local to_make = {}
            for _i, e in ipairs(left) do if not e.skip then to_make[#to_make + 1] = e end end
            left = to_make
            pickDeck()
        end
        if #bare == 0 then return after() end
        FromNotes.ask(host, #left, bare, ways, after)
    end

    -- 2. the annotations that already have a card, one at a time
    local function settleDup(i)
        local d = asked[i]
        if not d then
            -- done asking: nothing is deleted yet (the cards are written first, and only
            -- then the old ones go, so a run that stops here leaves the deck as it was).
            -- Everything goes on, but the annotations whose old card is kept.
            local already = {}
            for _k, x in ipairs(dup) do already[x.entry] = true end
            left = {}
            for _k, e in ipairs(entries) do
                if replace[e] or not already[e] then left[#left + 1] = e end
            end
            -- (a bare highlight kept out of the run is gone; one to replace still has
            -- its card kind to settle, as on a first run -- askBare skips to the deck
            -- when there is nothing to ask)
            return askBare()
        end
        local e = d.entry
        local text = tostring(e.passage or ""):gsub("\r", ""):gsub("[ \t]+", " "):gsub("\n ", "\n")
        local on = replace[e]
        -- (nothing ticked until the reader picks one: `on` is nil until then, and neither choice
        -- may show as taken)
        local items = {
            { label = (on == true and "\u{2713} " or "") .. _("Replace with a new card"),
                cb = function() replace[e] = true
                    settleDup(i + 1) end },
            { label = (on == false and "\u{2713} " or "") .. _("Keep the old card"),
                cb = function() replace[e] = false
                    settleDup(i + 1) end },
        }
        local footer = {}
        if i > 1 then
            footer[#footer + 1] = { label = _("Prev"), cb = function() settleDup(i - 1) end }
        end
        if i < #asked then
            footer[#footer + 1] = { label = _("Next"), cb = function() settleDup(i + 1) end }
        end
        -- The rest of the duplicates are settled at once, one way or the other: what was already
        -- chosen here stays as it was chosen, and only what was never reached follows. (Marking one
        -- annotation "replace" and then choosing "keep the rest" replaces that one and keeps the
        -- others; the other way round does the reverse.)
        footer[#footer + 1] = { label = _("Replace the rest"), cb = function()
            for _k = i, #asked do replace[asked[_k].entry] = true end
            settleDup(#asked + 1)
        end }
        footer[#footer + 1] = { label = _("Keep the rest"), cb = function()
            for _k = i, #asked do replace[asked[_k].entry] = false end
            settleDup(#asked + 1)
        end }
        -- What the whole run adds up to, and why these are the only ones put to the reader:
        -- how many already have a card, how many of those are written again from their notes
        -- without asking, how many have none and are settled here, and what the two buttons that
        -- settle the rest do. Behind "What for?", so it is read when it is wanted.
        -- %1: the annotations the run is about
        -- %2: the ones a card was found for, in any deck
        -- %3: those of them with a note (its card is updated, nothing asked)
        -- %4: those of them without one (asked about here)
        local explain = T(
            _("Of the %1 annotations, %2 already have a card. %3 of those have a note: the cards are updated, so nothing is asked about them. %4 have no note and are settled here."),
            #entries, #dup, #to_update, #asked) .. "\n\n"
            .. _("Replace with a new card: a new card is made, and the old one goes to the trash.") .. "\n"
            .. _("Keep the old card: no new card is made, and the old one stays as it is.") .. "\n"
            .. _("Prev / Next: go back or on without settling this one.") .. "\n"
            .. _("Replace the rest: the same as Replace with a new card, for every one not yet settled.") .. "\n"
            .. _("Keep the rest: the same as Keep the old card, for every one not yet settled.") .. "\n"
            .. _("Cancel: nothing is done at all.") .. "\n\n"
            .. _("So a run left untouched keeps every one of them as it is: no new card is made, and the old cards stay.")
        host:chooseFromList{ field = "_cards_dup", title = T(_("Duplicates (%1 of %2)"), i, #asked),
            note = text, items = items, close_text = _("Cancel"), footer = footer,
            extra = { { label = _("What for?"), cb = function()
                host:tell(explain)
            end } } }
    end

    if #asked > 0 then return settleDup(1) end
    -- (nothing to ask about: everything left is made a card, less what already has one)
    local taken = {}
    for _i, d in ipairs(dup) do taken[d.entry] = true end
    left = {}
    for _i, e in ipairs(entries) do if not taken[e] then left[#left + 1] = e end end
    askBare()
end


-- Ask, one entry at a time, how a passage without a note, a question or words to
-- hide becomes a card: the passage as the question, the passage as the answer, or
-- with words of it picked out and hidden. `entries` are the ones to ask about;
-- `ways` holds what was picked so far, by entry key, and is filled in here.
--
-- Sheets are Ink Away's own (ink/view/dialogs.lua), so this looks like the rest of
-- it rather than KOReader's dialogs. `done()` is called once the last one has been
-- settled -- walked through, or by the "Make the cards" button.
-- The ways a passage becomes a card, worded as they are in "Flashcard" (see
-- ink/reader/cardsbook.lua): the same choices for the same passage. The labels are
-- asked for each time the sheet is built, after l10n is ready.
local WAYS = {
    { id = "front", label = function() return _("Passage as the question") end },
    { id = "back", label = function() return _("Passage as the answer") end },
    { id = "hide", label = function() return _("Hide words\u{2026}") end },
    -- ("Discard", not "Skip": the annotation is left out of the cards, it is not
    -- just passed over in this run)
    { id = "skip", label = function() return _("Discard") end },
}

-- `total`: how many annotations the run covers (the ones asked about are only some
-- of them), so the sheet can say how many of those are the bare highlights being
-- settled here.
function FromNotes.ask(host, total, entries, ways, done)
    local field = "_cards_fromnotes"
    local i = 1
    -- The picks go back on the entries, so what makes a card reads them (spec): the
    -- passage on the back, or its words hidden, or "skip" for leaving it out.
    local function finish()
        host:closeSheet(field)
        for _i, e in ipairs(entries) do
            local way = ways[e.key]
            if way == "back" then e.side = "back" end
            if way == "hide" then
                e.hide = true
                if not e.hidden_text then e.hidden_text = e.passage end
            end
            if way == "skip" then e.skip = true end
        end
        done()
    end
    -- the words to hide, typed in the passage with [brackets] round them
    local function pickWords(e, next)
        host:promptText{ field = field .. "_words", title = _("Hide words"), input = e.hidden_text or e.passage or "",
            description = _("Put [square brackets] round each word or phrase to hide. Each one is a gap on the card."),
            ok_text = _("Next"),
            on_ok = function(text)
                local marked = tostring(text or "")
                if not marked:find("%[[^%[%]]-%S[^%[%]]-%]") then
                    host:showNotice(_("Nothing is marked to hide. Put [square brackets] round the words to hide."), 4)
                    return
                end
                e.hidden_text = marked
                next()
            end }
    end
    local show
    show = function()
        local e = entries[i]
        if not e then return finish() end
        local way = ways[e.key]   -- (nothing ticked until the reader picks something)
        -- the annotation in full: it is what is being settled, so it is shown as it
        -- reads, only its runs of spaces and line breaks put into one line each
        local text = tostring(e.passage or ""):gsub("\r", ""):gsub("[ \t]+", " "):gsub("\n ", "\n")
        local items = {}
        for _k, w in ipairs(WAYS) do
            local id, label = w.id, w.label
            items[#items + 1] = {
                label = (way == id and "\u{2713} " or "") .. label(),
                cb = function()
                    ways[e.key] = id
                    if id == "hide" then
                        pickWords(e, function() i = i + 1; show() end)
                    else
                        i = i + 1; show()
                    end
                end,
            }
        end
        -- Moving through the entries without picking anything: what is ticked stays
        -- as it is, so the way suggested can be taken as it stands. Previous only
        -- once there is one to go back to, Next only while there is one ahead (a
        -- button with no label would be an empty one), and the cards are made at
        -- the end either way.
        local footer = {}
        if i > 1 then
            footer[#footer + 1] = { label = _("Prev"), cb = function() i = i - 1; show() end }
        end
        if i < #entries then
            footer[#footer + 1] = { label = _("Next"), cb = function() i = i + 1; show() end }
        end
        -- The rest of the bare highlights are settled at once, one way or the other: what was
        -- already chosen here stays as it was chosen, and only what was never reached follows.
        -- (Picking one "passage as the answer" and then "the rest as the question" cards that one
        -- on its back and the others on their front; the other way round does the reverse.)
        local function restOf(id)
            for _k = i, #entries do
                if not ways[entries[_k].key] then ways[entries[_k].key] = id end
            end
            finish()
        end
        footer[#footer + 1] = { label = _("The rest as the question"), cb = function() restOf("front") end }
        footer[#footer + 1] = { label = _("The rest as the answer"), cb = function() restOf("back") end }
        -- What is on the screen is what is being dealt with now (one annotation),
        -- and a pill beside the title says what the run is doing with the rest; the
        -- long explanation is behind it, so it is read when it is wanted.
        local explain = T(
            _("%1 of the %2 annotations to be made into cards have no note, no question and no words picked out -- a bare highlight, whose card the plugin cannot work out, so they are settled here one by one."),
            #entries, total) .. "\n\n"
            .. _("Passage as the question: the passage on the front, the answer written on the card later.") .. "\n"
            .. _("Passage as the answer: the passage on the back, the question written later.") .. "\n"
            .. _("Hide words: the words in [brackets] are covered, the rest stays readable.") .. "\n"
            .. _("Discard: no card is made for it.") .. "\n"
            .. _("Prev / Next: go back or on without settling this one.") .. "\n"
            .. _("The rest as the question: the same as Passage as the question, for every one not yet settled.") .. "\n"
            .. _("The rest as the answer: the same as Passage as the answer, for every one not yet settled.") .. "\n"
            .. _("Cancel: nothing is done at all.") .. "\n\n"
            .. _("So a run left untouched makes every one of them with the passage as the question, the answer written later.") .. "\n\n"
            .. _("The rest need no asking, as their cards follow from what they are. One annotation can have more than one of these, and they are taken in this order -- words picked out first, then a question, then a note:") ..
            "\n" .. _("1. Words picked out: the card covers them in the passage, the rest stays readable.") ..
            "\n" .. _("2. A question: the question is the question, the passage the answer, and a note under the passage when there is one.") ..
            "\n" .. _("3. A note: the card is updated, if it is already there -- the passage is the question, the note the answer.") .. " " ..
            _("So a highlight with both a question and a note becomes a question card, the note unused, and one that also has words picked out becomes a card with those words covered.")
        -- The line above the choices is the annotation itself, in full: it is what
        -- is being settled here.
        host:chooseFromList{ field = field, title = T(_("Card kind (%1 of %2)"), i, #entries),
            note = text, items = items, close_text = _("Cancel"), footer = footer,
            extra = { { label = _("What for?"), cb = function()
                host:tell(explain)
            end } } }
    end
    show()
end

return FromNotes
