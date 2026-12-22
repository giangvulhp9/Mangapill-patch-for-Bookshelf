-- Only accept MangaPill catalog paths and its image CDN. No remote Lua or JS.
local util = require("util")
local P = {}
local function text(html)
    local plain = html:gsub("<[^>]*>", " ")
    return (util.htmlEntitiesToUtf8(plain):gsub("%s+", " "):match("^%s*(.-)%s*$"))
end

local function attr(tag, name)
    local value = tag:match("%s" .. name .. "%s*=%s*\"([^\"]+)\"")
        or tag:match("%s" .. name .. "%s*=%s*'([^']+)'")
    if value then return util.htmlEntitiesToUtf8(value) end
end

function P.image(url)
    return type(url) == "string" and url:match("^https://cdn%.readdetectiveconan%.com/file/[%w%-%._/%%?=&]+$")
        and not url:find("..", 1, true)
end

local function image(tag)
    local url = attr(tag, "data%-src") or attr(tag, "src")
    if P.image(url) then return url end
end

function P.series(path)
    return path:match("^/manga/(%d+)/[%w_%%%-%.]+$")
end

function P.chapter(path)
    return path:match("^/chapters/(%d+%-%d+)/[%w_%%%-%.]+$")
end

function P.catalog(html, page)
    local entries, seen, images, latest = {}, {}, {}, {}
    local more = false
    for tag, body in html:gmatch("(<a%s[^>]*>)(.-)</a>") do
        local path = attr(tag, "href") or ""
        local id = P.series(path)
        local ch = P.chapter(path)
        local mid = id or (ch and ch:match("^%d+"))
        if mid then
            local img = body:match("<img%s[^>]*>")
            if img then
                images[mid] = images[mid] or image(img)
            elseif ch then
                latest[mid] = latest[mid] or text(body)
            elseif not seen[id] then
                local title = text(body:match("<div[^>]*>(.-)</div>") or body)
                if title ~= "" then
                    entries[#entries+1] = { id=id, path=path, title=title,
                        cover=images[id], latest=latest[id] }
                    seen[id] = true
                end
            end
        elseif tonumber(path:match("[?&]page=(%d+)")) == page + 1 then
            more = true
        end
    end
    if #entries == 0 and not html:find("Search Manga") then
        error("No recognizable MangaPill results. Check the connection or site format.")
    end
    return { items=entries, more=more }
end

function P.chapters(html, id)
    local items, seen = {}, {}
    for tag, body in html:gmatch("(<a%s[^>]*>)(.-)</a>") do
        local path = attr(tag, "href") or ""
        local key = P.chapter(path)
        if key and key:match("^%d+") == id and not seen[key] then
            local label = text(body)
            if label ~= "" then
                items[#items+1] = { key=key, path=path, label=label,
                    number=label:match("[Cc]hapter%s*([%d%.]+)") }
                seen[key] = true
            end
        end
    end
    assert(#items > 0, "No chapters found. Try refreshing the series.")
    return { items=items, description=text(html:match('<meta name="description" content="([^"]+)"') or "") }
end

function P.pages(html)
    local pages = {}
    for tag in html:gmatch("<img%s[^>]*>") do
        if (" " .. (attr(tag, "class") or "") .. " "):find(" js-page ", 1, true) then
            local url = assert(image(tag), "Unrecognized page image host")
            local n = tonumber((attr(tag, "alt") or ""):match("Page%s+(%d+)$"))
            assert(not n or n == #pages+1, "Missing or out-of-order chapter page")
            pages[#pages+1] = url
        end
    end
    assert(#pages > 0 and #pages <= 500, "Missing or unsupported page list")
    return pages
end

function P.format(bytes)
    if bytes:sub(1,3) == "\255\216\255" then return "jpg" end
    if bytes:sub(1,8) == "\137PNG\r\n\26\n" then return "png" end
    if bytes:sub(1,4) == "RIFF" and bytes:sub(9,12) == "WEBP" then return "webp" end
end

local function xml(s)
    return (s:gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;"))
end

function P.comicInfo(series, chapter)
    local number = chapter.number and ("<Number>" .. xml(chapter.number) .. "</Number>") or ""
    return '<?xml version="1.0" encoding="UTF-8"?><ComicInfo><Series>' .. xml(series.title)
        .. "</Series><Title>" .. xml(chapter.label) .. "</Title>" .. number .. "</ComicInfo>"
end
return P
