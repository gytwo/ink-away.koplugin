-- 复现：make() 里 explain 的 #entries 到底是多少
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

-- 造 5 条 entry，其中 3 条已有卡
local tmp = os.tmpname()
os.remove(tmp)
local nb = Notebook.new(tmp)
nb.w, nb.h = 1200, 1600
nb.template = { style = "flashcards" }
nb.pages = { nb:newPage() }
nb.pages[1].paper = "flashcards"

local function src(n)
    return { kind = "book", file = "/b/a.epub", title = "A", md5 = "aaa",
        pos0 = "/body/p[" .. n .. "]/text().0" }
end

for n = 1, 3 do
    Make.addCard(nb, { front_text = { text = "原文" .. n }, back_text = { text = "笔记" .. n }, src = src(n) })
end
ok(Project.saveNotebook(nb, tmp, {}, {}), "牌组已保存")

local entries = {}
for n = 1, 5 do
    entries[n] = { key = "k" .. n, passage = "原文" .. n, note = "笔记" .. n, src = src(n) }
end

ok(#entries == 5, "传入 5 条，得到 " .. #entries)

local dup = FromNotes.findExisting({ { path = tmp } }, entries)
ok(#dup == 3, "查重到 3 条已存在，得到 " .. #dup)

local to_update = {}
for _i, d in ipairs(dup) do
    local e = d.entry
    if type(e.note) == "string" and e.note ~= "" and not e.hide and tostring(e.question or "") == "" then
        to_update[#to_update + 1] = d
    end
end
ok(#to_update == 3, "有笔记的 3 条进更新，得到 " .. #to_update)

os.remove(tmp)
print(string.format("cards_explain: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
