-- Book:notesInfo keeps the full parent-to-current TOC path, without stale
-- siblings from a branch the reader has already left.
package.path = "./?.lua;./tests/mock/?.lua;" .. package.path
local Book = require("ink/reader/book")

local checks, failures = 0, 0
local function ok(cond, what)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. what) end
end
local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

local entries = {
    { title = "Part I", depth = 1 },
    { title = "Chapter 1", depth = 2 },
    { title = "Chapter 2", depth = 2 },
    { title = "Part II", depth = 1 },
    { title = "Chapter 3", depth = 2 },
    { title = "Section 3.1", depth = 3 },
    { title = "Chapter 4", depth = 2 },
}
local function infoAt(idx)
    local toc = {
        toc = entries,
        getTocIndexByPage = function() return idx end,
        cleanUpTocTitle = function(_, title) return title end,
    }
    local fake = {
        ui = {
            document = { file = "/books/a.epub" },
            doc_props = { display_title = "A Book" },
            doc_settings = { readSetting = function(_, k) return k == "partial_md5_checksum" and "sum-a" or nil end },
            toc = toc,
        },
        currentPage = function() return 10 end,
    }
    return Book.notesInfo(fake)
end

local info = infoAt(2)
ok(info.title == "A Book" and info.chapter == "Chapter 1", "the current chapter is unchanged")
ok(same(info.toc_path, { "Part I", "Chapter 1" }), "a nested chapter includes its parent")
ok(same(infoAt(3).toc_path, { "Part I", "Chapter 2" }), "a sibling replaces the previous chapter")
ok(same(infoAt(4).toc_path, { "Part II" }), "leaving a nested branch drops its old children")
ok(same(infoAt(6).toc_path, { "Part II", "Chapter 3", "Section 3.1" }), "three levels keep their order")
ok(same(infoAt(7).toc_path, { "Part II", "Chapter 4" }), "going up drops the old deeper levels")

-- An empty heading is skipped without leaving an older title at its depth.
local original = entries
entries = { { title = "Part I", depth = 1 }, { title = "Chapter 1", depth = 2 },
    { title = "", depth = 1 }, { title = "Next", depth = 2 } }
ok(same(infoAt(4).toc_path, { "Next" }), "an empty heading clears the branch before it")
entries = original

-- Without a TOC entry there is no path; callers keep their older sources.
local notoc = { ui = { document = { file = "/books/a.epub" }, doc_props = {},
    doc_settings = { readSetting = function() end }, toc = { toc = entries, getTocIndexByPage = function() return nil end } },
    currentPage = function() return 1 end }
local plain = Book.notesInfo(notoc)
ok(plain.title == "a" and plain.md5 == nil and plain.chapter == nil and plain.toc_path == nil,
    "a book without a TOC entry gets no chapter or path")

print(string.format("tocpath: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
