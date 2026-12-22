return function(cache)
    local util = require("util")
    local lfs = require("libs/libkoreader-lfs")
    local json = require("rapidjson")
    local file = require("datastorage"):getSettingsDir() .. "/bookshelf-mangapill.json"
    local S = { cache=cache, limit=100*1024*1024 }
    local function load(path)
        local raw = util.readFromFile(path)
        if raw then return assert(json.decode(raw), "Cannot read " .. path) end
    end
    local function write(path, data)
        local bytes = json.encode(data)
        local part = path .. ".tmp"
        assert(util.writeToFile(bytes, part, true))
        assert(util.readFromFile(part) == bytes, "Settings write failed")
        assert(os.rename(part, path))
    end

    local state = lfs.attributes(file) and assert(load(file)) or { follows={}, files={} }
    assert(type(state.files) == "table" and type(state.follows) == "table")
    S.follows, S.files = state.follows, state.files
    function S.save() write(file, state) end

    local function chapterPath(id)
        assert(id:match("^%d+$"))
        return cache .. "/series-" .. id .. ".json"
    end
    function S.series(id)
        local ok, data = pcall(load, chapterPath(id))
        if ok and type(data) == "table" and type(data.items) == "table" then return data end
    end
    function S.remember(m, data)
        write(chapterPath(m.id), data)
    end

    function S.follow(m, data)
        if state.follows[m.id] then
            state.follows[m.id] = nil
        else
            state.follows[m.id] = { manga=m, last=data.items[1].key }
        end
        S.save()
    end

    function S.updates(m, data)
        local f = state.follows[m.id]
        if not f or not data then return 0 end
        for i, ch in ipairs(data.items) do
            if ch.key == f.last then return i-1 end
        end
        -- If an upload disappeared the exact count is unknown.
        return nil
    end

    function S.markSeen(m, data)
        local f = state.follows[m.id]
        if f and data and data.items[1] then
            f.last = data.items[1].key
            S.save()
        end
    end

    local function temporary(key)
        assert(key:match("^%d+%-%d+$"))
        return cache .. "/read-" .. key .. ".cbz"
    end
    function S.destination(m, ch, keep)
        assert(ch.key:match("^%d+%-%d+$"))
        if not keep then return temporary(ch.key) end
        local home = G_reader_settings:readSetting("home_dir") or require("device").home_dir
        assert(home and home ~= "", "Set a KOReader home folder before saving.")
        local dir = home .. "/MangaPill"
        assert(util.makePath(dir))
        return dir .. "/" .. util.getSafeFilename(m.title .. " - " .. ch.label, nil, 125)
            .. " [" .. ch.key .. "].cbz"
    end
    function S.find(key)
        local entry = state.files[key]
        if entry and lfs.attributes(entry.path, "mode") == "file" then return entry end
    end
    function S.keep(m, ch, path, keep)
        local attr = assert(lfs.attributes(path))
        state.files[ch.key] = { manga=m, chapter=ch, path=path, keep=keep,
            size=attr.size, modified=attr.modification, used=os.time() }
        S.save()
    end

    -- Trim only unchanged, tracked temporary archives in our own cache.
    -- Never purge progress, sidecars, user downloads or a currently open book.
    function S.trim(protect)
        local reader = require("apps/reader/readerui").instance
        local active = reader and reader.document and reader.document.file
        local candidates, total = {}, 0
        for key, item in pairs(state.files) do
            if item.keep == false and item.path == temporary(key) then
                local attr = lfs.attributes(item.path)
                if attr and attr.size == item.size and attr.modification == item.modified then
                    total = total + attr.size
                    if item.path ~= protect and item.path ~= active then
                        candidates[#candidates+1] = item
                    end
                end
            end
        end
        table.sort(candidates, function(a,b) return a.used < b.used end)
        local changed = false
        for _, item in ipairs(candidates) do
            if total <= S.limit then break end
            if os.remove(item.path) then
                total = total - item.size
                state.files[item.chapter.key] = nil
                changed = true
            end
        end
        if changed then S.save() end
    end
    return S
end
