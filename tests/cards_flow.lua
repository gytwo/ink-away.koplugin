-- 10 条 → 重复 5 条 → 保留 3 条 → 剩 7 条 → 裸高亮 4 条 → 丢弃 1 条 → 最终 6 条
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path
local Notebook = require("ink/notebook")
local Project = require("ink/project")
local Make = require("ink/cards/make")
local FromNotes = require("ink/cards/fromnotes")

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end

local function src(n)
    return { kind = "book", file = "/b/a.epub", title = "A", md5 = "aaa",
        pos0 = "/body/p[" .. n .. "]/text().0" }
end
local function entry(n, decided)
    return { key = "k" .. n, passage = "第" .. n .. "段", note_text = decided and "笔记" or "",
        question = "", decided = decided or false, label = "A", src = src(n) }
end

local path = os.tmpname(); os.remove(path)
local nb = Notebook.new(path)
nb.w, nb.h = 1200, 1600
nb.template = { style = "flashcards" }
nb.pages = { nb:newPage(), nb:newPage() }
nb.pages[1].paper = "flashcards"
for n = 1, 5 do
    Make.addCard(nb, { front_text = { text = "第" .. n .. "段" }, src = src(n) })
end
Project.saveNotebook(nb, path, {}, {})

-- 10 条：1..5 重复；1..3 裸高亮，4、5 有笔记；6..10 不重复，8、9、10 裸高亮
local entries = {}
for n = 1, 10 do
    entries[n] = entry(n, not ((n <= 3) or (n >= 8)))
end

local dup = FromNotes.findExisting({ { path = path } }, entries)
ok(#dup == 5, "five already have cards, got " .. #dup)

-- 保留第 2、3、5 条
local replace, kept = {}, 0
for _i, d in ipairs(dup) do replace[d.entry] = true end
for _i, d in ipairs(dup) do
    local n = tonumber(d.entry.key:sub(2))
    if n == 2 or n == 3 or n == 5 then replace[d.entry] = nil; kept = kept + 1 end
end
ok(kept == 3, "three kept")

local already = {}
for _i, x in ipairs(dup) do already[x.entry] = true end
local left = {}
for _i, e in ipairs(entries) do
    if replace[e] or not already[e] then left[#left + 1] = e end
end
ok(#left == 7, "seven to go on with, got " .. #left)

-- 裸高亮只在 left 里找
local bare = {}
for _i, e in ipairs(left) do if not e.decided then bare[#bare + 1] = e end end
ok(#bare == 4, "four bare highlights, got " .. #bare)

-- 丢弃第 8 条
for _i, e in ipairs(bare) do if e.key == "k8" then e.skip = true end end
local to_make = {}
for _i, e in ipairs(left) do if not e.skip then to_make[#to_make + 1] = e end end
ok(#to_make == 6, "six to make at the end, got " .. #to_make)

local names = {}
for _i, e in ipairs(to_make) do names[#names + 1] = e.key:sub(2) end
table.sort(names)
ok(table.concat(names, ",") == "1,10,4,6,7,9", "the six are 1,4,6,7,9,10, got " .. table.concat(names, ","))

-- 丢弃的那条确实不制卡
local by_key = {}
for _i, e in ipairs(to_make) do by_key[e.key] = e end
ok(by_key["k8"] == nil, "the discarded one is not in the list")

-- 实际制卡：正好 6 张
local made = select(1, FromNotes.write(path, to_make))
ok(made == 6, "six cards made, got " .. tostring(made))

-- 卡组里原来 5 张，被替换的那 3 张（1、4）没删，所以现在 5 + 6 = 11（这里没走 replace）
local doc = FromNotes.open(path)
local n_cards = 0
for _i, p in ipairs(doc.nb.pages or {}) do
    if type(p.card) == "table" then n_cards = n_cards + 1 end
end
ok(n_cards == 11, "eleven cards in the deck, got " .. n_cards)

os.remove(path)
print(string.format("cards_flow: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
