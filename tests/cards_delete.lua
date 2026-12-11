-- replace 走了卡片界面自己的删除：cardsDeletePages（批量入回收站、移出、cardsSave）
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

local path = os.tmpname()
os.remove(path)
local nb = Notebook.new(path)
nb.w, nb.h = 1200, 1600
nb.template = { style = "flashcards" }
nb.pages = { nb:newPage(), nb:newPage() }
nb.pages[1].paper = "flashcards"
for n = 1, 3 do
    Make.addCard(nb, { front_text = { text = "第" .. n .. "段" }, src = src(n) })
end
ok(Project.saveNotebook(nb, path, {}, {}), "deck saved")

local log = {}
local host = { _doc = nil, _method = "cardsDeletePages" }
function host:libraryDir() return "/fake/library" end
function host:cardsDoc(p)
    log[#log + 1] = "cardsDoc"
    if not self._doc then
        local data = Project.load(p)
        self._doc = { nb = Notebook.fromData(data), path = p, data = data, cache = {}, open = false }
    end
    return self._doc
end

-- 真正被调用的那两个（ink/view/*.lua 里的实现，是方法表）
local CardsPart = require("ink/view/cards")
local TrashPart = require("ink/view/trash")
local realDeletePages = CardsPart.cardsDeletePages
local realPagesToTrash = TrashPart.pagesToTrash
assert(type(realDeletePages) == "function", "cardsDeletePages is defined")
assert(type(realPagesToTrash) == "function", "pagesToTrash is defined")
function host:pagesToTrash(p, n, indexes, quiet)
    log[#log + 1] = "pagesToTrash:" .. tostring(#(indexes or {})) .. (quiet and ":quiet" or "")
    return realPagesToTrash(self, p, n, indexes, quiet)
end
function host:cardsDeletePages(doc, indexes, quiet)
    local copy = {}
    for i, x in ipairs(indexes or {}) do copy[i] = x end
    log[#log + 1] = "cardsDeletePages:" .. #copy .. (quiet and ":quiet" or "")
    return realDeletePages(self, doc, indexes, quiet)
end
function host:cardsSave(doc, pages, drawn)
    log[#log + 1] = "cardsSave:" .. tostring(#pages) .. (drawn and ":drawn" or "")
    Project.saveNotebook(doc.nb, doc.path, {}, {})
    return true
end
function host:afterTrash(items) log[#log + 1] = "afterTrash:" .. tostring(items and #items or 0) end
function host:nbLoad() log[#log + 1] = "nbLoad" end
host.trashOn = TrashPart.trashOn   -- (the real one: the reader's own setting)
function host:getSetting(key, default) return default end   -- (the trash on, as by default)

-- 拦下 Trash.putPages（不写真实文件）
local Trash = require("ink/trash")
local realPutPages = Trash.putPages
local put_calls = {}
Trash.putPages = function(root, nb_path, n, indexes)
    local copy = {}
    for i, x in ipairs(indexes or {}) do copy[i] = x end
    put_calls[#put_calls + 1] = { root = root, indexes = copy }
    local items = {}
    for i = 1, #copy do items[i] = { id = "fake" .. i, kind = "page" } end
    return items, 0
end

local dup = FromNotes.findExisting({ { path = path } }, {
    { key = "k1", passage = "第1段", src = src(1) },
    { key = "k2", passage = "第2段", src = src(2) },
})
ok(#dup == 2, "two cards found, got " .. #dup)

local removed, why = FromNotes.replace(dup, host)
Trash.putPages = realPutPages
ok(removed, "replace worked" .. (removed and "" or (" -- " .. tostring(why))))

local joined = table.concat(log, " ")
print("  调用: " .. joined)
print("  putPages 次数: " .. #put_calls)
ok(joined:find("cardsDoc", 1, true) ~= nil, "read the deck through the card screens")
ok(joined:find("cardsDeletePages:2", 1, true) ~= nil, "deleted both cards in one go")
ok(#put_calls == 1, "one write to the trash index, got " .. #put_calls)
ok(put_calls[1] and put_calls[1].root == "/fake/library", "with the library root")

-- 卡片确实没了
local doc = FromNotes.open(path)
local n = 0
for _i, p in ipairs(doc.nb.pages or {}) do
    if type(p.card) == "table" then n = n + 1 end
end
ok(n == 1, "one card left, got " .. n)

os.remove(path)
print(string.format("cards_delete: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
