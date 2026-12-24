return function(W, S, makeBatch, makeLibrary, makeStorage, makeProgress, installBadges)
    local UI = require("ui/uimanager")
    local lfs = require("libs/libkoreader-lfs")
    local Network = require("ui/network/manager")
    local names = { latest="Recent chapters", following="Following", updates="New chapters", saved="Downloads" }
    local prefix = "mangapill://"
    local spec = { api=1, spines=true, own_series=true, remote_prefix=prefix }
    local series, lists, pending, failed, covers = {}, {}, {}, {}, {}
    local changedPending
    local function changed(foreground)
        -- Coalesce cover/badge updates, but deliver a requested list on
        -- the next UI tick even if a background repaint was scheduled.
        if changedPending and (not foreground or changedPending.foreground) then return end
        local update = {foreground=foreground}
        changedPending = update
        UI:scheduleIn(foreground and 0 or 0.4, function()
            if changedPending ~= update then return end
            changedPending = nil
            local bs = require("pluginloader"):getPluginInstance("bookshelf")
            if bs and bs.sourceChanged then bs:sourceChanged("mangapill") end
        end)
    end
    local function notice(msg)
        UI:show(require("ui/widget/infomessage"):new{ text=tostring(msg), timeout=5 })
    end
    local function menu(title, choices, cancel)
        local d, buttons, chosen = nil, {}, false
        for _, entry in ipairs(choices) do
            local fn = entry[2]
            buttons[#buttons+1] = {{ text=entry[1], callback=function()
                chosen = true
                UI:close(d)
                local ok, err = pcall(fn)
                if not ok then notice(err) end
            end }}
        end
        d = require("ui/widget/buttondialog"):new{title=title, buttons=buttons}
        local close = d.onCloseWidget
        function d:onCloseWidget(...)
            if close then close(self, ...) end
            if not chosen and cancel then cancel() end
        end
        UI:show(d)
    end
    local batch = makeBatch(W,S,pending,changed,menu,notice,makeProgress(menu))
    local storage = makeStorage(makeLibrary(S,pending),menu,notice,changed,batch.input)
    local getBook = batch.single
    local lastCheck, connected = 0, false
    local function online()
        -- isOnline() can do a DNS lookup on the UI thread, once per cover.
        if os.time() - lastCheck >= 3 then
            lastCheck, connected = os.time(), Network:isConnected()
        end
        return connected
    end
    local function request(key, work, cb, force, low)
        if pending[key] or (failed[key] and not force) then return false end
        pending[key], failed[key] = true, nil
        W.submit(key, work, function(data, err, background)
            pending[key], failed[key] = nil, err
            local ok, why = pcall(cb, data, err)
            if not ok then failed[key] = tostring(why); notice(why) end
            changed(not background)
        end,nil,low)
        return true
    end
    local function chapters(m)
        if series[m.id] == nil then series[m.id] = S.series(m.id) or false end
        return series[m.id] or nil
    end
    local listeners={}
    local function loadSeries(m, done, force, low)
        local key = "series:" .. m.id
        -- A tap, follow or download during a badge lookup shares the request.
        if pending[key] then
            if not low then W.promote(key) end
            if done then table.insert(listeners[key],done) end
            return
        end
        listeners[key]=done and {done} or {}
        local started = request(key, function() return W.series(m) end, function(data, err)
            local callbacks=listeners[key]
            listeners[key]=nil
            if data then
                series[m.id] = data
                local ok, why = pcall(S.remember, m, data)
                if not ok then notice(why) end
            end
            for _,fn in ipairs(callbacks) do
                local ok,why=pcall(fn,data,err)
                if not ok then notice(why) end
            end
        end, force, low)
        if not started then
            listeners[key]=nil
            if done then done(nil,failed[key]) end
        end
    end

    -- Use actual listings, never the latest chapter number as a total.
    -- Only painted covers can queue a missing list, at low priority. Local
    -- shelves stay offline. An ordinary series refresh replaces the cache.
    local totals=setmetatable({},{__mode="k"})
    local scheduled,waiting,busy={},{},false
    local function nextBadge()
        local row=table.remove(waiting,1)
        if not row then busy=false; return end
        local m,key=row.m,row.key
        local function finish()
            scheduled[key]=nil
            if #waiting>0 then UI:scheduleIn(0.6,nextBadge) else busy=false end
        end
        if chapters(m) then
            changed()
        elseif not row.localOnly and not pending[key] and not failed[key] and online() then
            loadSeries(m,finish,false,true)
            return
        elseif not pending[key] then
            changed()
        end
        finish()
    end
    local function badgeTotal(m,localOnly)
        local data=series[m.id]
        if data then
            if not totals[data] then
                local seen,n={},0
                for _,ch in ipairs(data.items) do
                    local id=tonumber(ch.number) or ch.key
                    if not seen[id] then seen[id]=true; n=n+1 end
                end
                totals[data]=tostring(n)
            end
            return totals[data]
        end
        local key="series:"..m.id
        if failed[key] then return "?" end
        if not scheduled[key] and not pending[key] and (data==nil or (not localOnly and (connected or lastCheck==0))) then
            scheduled[key]=true
            waiting[#waiting+1]={m=m,key=key,localOnly=localOnly}
            if not busy then busy=true; UI:scheduleIn(0.5,nextBadge) end
        end
        if data==false and (localOnly or not connected) then return "?" end
        return "…"
    end
    installBadges(S,badgeTotal)

    local function listKey(drill)
        return "list:" .. (drill.page or 1) .. ":" .. (drill.query or "")
    end
    local function loadList(drill, done, force)
        local key = listKey(drill)
        local started = request(key, function() return W.list(drill.query, drill.page or 1) end,
            function(data, err)
                if data then lists[key] = data end
                if done then done(data, err) end
            end, force)
        if not started and done then done() end
    end

    local function cover(m, fetch)
        local base = S.cache .. "/cover-" .. m.id
        if covers[m.id] == nil then
            covers[m.id] = false
            for _, ext in ipairs({"jpg","png","webp"}) do
                local path = base .. "." .. ext
                if lfs.attributes(path, "mode") == "file" then covers[m.id] = path; break end
            end
        end
        local key = "cover:" .. m.id
        if fetch and m.cover and not covers[m.id] and not pending[key] and not failed[key] and online() then
            local stage = base .. ".part"
            pending[key] = true
            W.submit(key, function() return W.cover(m.cover, stage) end, function(data)
                pending[key] = nil
                local path = data and base .. "." .. data.ext
                if path and os.rename(stage, path) then
                    covers[m.id] = path
                    changed()
                else failed[key] = true end
            end, stage, true)
        end
        return covers[m.id] or nil
    end

    local chapter
    local function folder(m, fetch, saved)
        local image = cover(m, fetch)
        local count = S.follows[m.id] and S.updates(m, chapters(m)) or 0
        local rec = { is_folder=true, series=true, binding_hint="paperback", title=m.title,
            filepath=prefix.."series/"..m.id, mp=m, drill={label=m.title, manga=m, saved=saved},
            cover_image_path=image, has_cover=image ~= nil, new_chapters=count > 0 and count or nil,
            author=m.latest, authors=m.latest and {m.latest} or {} }
        -- Only use known members to build series boxes. Badge lookups are
        -- deferred until a cover is actually painted.
        local data = series[m.id]
        if not saved and data and #data.items > 1 then
            rec.book_count, rec.books = #data.items, {}
            for i=1,math.min(8,#data.items) do
                rec.books[i] = chapter(m, data.items[i])
            end
        end
        return rec
    end
    chapter = function(m, ch)
        local entry = S.find(ch.key)
        local image = cover(m, false)
        return { title=m.title .. " — " .. ch.label, filepath=entry and entry.path or prefix..ch.key,
            pose_key=prefix..ch.key, mp=m, mp_chapter=ch, binding_hint="paperback",
            series_name=m.title, series=m.title, series_num=ch.number, series_index=tonumber(ch.number),
            format="CBZ", authors={}, has_cover=image ~= nil or entry ~= nil, cover_image_path=image,
            description=series[m.id] and series[m.id].description or nil,
            cover_text={title=ch.label, subtitle=m.title, tint=true},
            downloaded=entry and entry.keep, downloading=pending["book:"..ch.key] }
    end
    local function savedItems(m)
        local items, seen = {}, {}
        for key, item in pairs(S.files) do
            if item.keep and S.find(key) then
                if m and item.manga.id == m.id then
                    items[#items+1] = item.chapter
                elseif not m and not seen[item.manga.id] then
                    items[#items+1], seen[item.manga.id] = item.manga, true
                end
            end
        end
        return items
    end
    local function localList(mode)
        local items = {}
        if mode == "saved" then items = savedItems()
        else
            for _, f in pairs(S.follows) do
                if mode ~= "updates" or S.updates(f.manga, chapters(f.manga)) ~= 0 then
                    items[#items+1] = f.manga
                end
            end
        end
        table.sort(items, function(a,b) return a.title < b.title end)
        return items
    end

    function spec.fetch(source, drill, offset, limit)
        drill, offset, limit = drill or {}, offset or 0, limit or 20
        local mode = drill.query and "latest" or source.list or "latest"
        local m, items, more = drill.manga
        if m then
            if drill.saved then
                items = savedItems(m)
                table.sort(items, function(a,b) return (tonumber(a.number) or 0) > (tonumber(b.number) or 0) end)
            else
                local data = chapters(m)
                if not data and online() then loadSeries(m) end
                items = data and data.items
            end
        elseif mode == "latest" then
            local data = lists[listKey(drill)]
            if not data and online() then loadList(drill) end
            if data then items, more = data.items, data.more end
        else items = localList(mode) end
        if not items then return {}, nil end
        local result = {}
        local total = #items + (more and 1 or 0)
        for i=offset+1, math.min(offset+limit,total) do
            if i > #items then
                local page = (drill.page or 1)+1
                result[#result+1] = { is_folder=true, title="More results →", filepath=prefix.."page/"..page,
                    drill={label="Page "..page, query=drill.query, page=page} }
            elseif m then result[#result+1] = chapter(m,items[i])
            else result[#result+1] = folder(items[i], i <= offset+24 and mode ~= "saved", mode == "saved") end
        end
        return result, total
    end
    function spec.empty(source, drill)
        drill = drill or {}
        local key = drill.manga and ("series:"..drill.manga.id) or listKey(drill)
        if pending[key] then return "Loading MangaPill…", "", {loading=true} end
        if failed[key] then return "MangaPill", failed[key] end
        if not drill.manga and not drill.query then
            if source.list == "saved" then return "No saved chapters","Open a chapter and choose “Download this chapter”." end
            if source.list == "following" then return "Nothing followed","Hold a series cover to follow it." end
            if source.list == "updates" then return "No new chapters","Pull down to check your followed series." end
        end
        if not online() then return "Offline","Connect Wi-Fi and pull down to refresh." end
        return "No results","Try another search or pull down to refresh."
    end
    function spec.refresh(source, drill, done)
        drill = drill or {}
        lastCheck = 0
        if drill.saved or (not drill.query and not drill.manga and source.list == "saved") then
            changed(); done(); return
        end
        if not online() then notice("Connect Wi-Fi and refresh again."); done(); return end
        failed = {}
        local function finish(_, err) if err then notice(err) end; done() end
        if drill.manga then loadSeries(drill.manga, finish, true)
        elseif not drill.query and (source.list == "following" or source.list == "updates") then
            local items = localList("following")
            local function nextOne(_, err)
                if err or #items == 0 then finish(nil,err); return end
                loadSeries(table.remove(items), nextOne, true)
            end
            nextOne()
        else loadList(drill, finish, true) end
    end

    function spec.folder_info(rec,ctx)
        local m = rec.mp or (rec.drill and rec.drill.manga)
        if not m then return end
        local data = chapters(m)
        local function toggle(result, err)
            if not result then notice(err); return end
            S.follow(m, result)
            notice(S.follows[m.id] and "Following " .. m.title or "Unfollowed " .. m.title)
            changed()
        end
        local actions = {{S.follows[m.id] and "Unfollow" or "Follow", function()
            if data or S.follows[m.id] then toggle(data or {})
            else Network:runWhenOnline(function() loadSeries(m,toggle,true) end) end
        end}}
        actions[#actions+1] = {"Download",function() batch.show(m,chapters(m),loadSeries) end}
        actions[#actions+1] = {"Delete options",function() storage.pill(m,ctx) end}
        menu(m.title,actions)
    end

    local function options(book,ctx)
        local ch = book.mp_chapter
        if not ch then return false end
        local key = "book:" .. ch.key
        if pending[key] then
            menu(ch.label, {{"Cancel download", function() W.cancel(key) end}})
        else
            local entry = S.find(ch.key)
            local choices = {{entry and "Read" or "Read now · temporary CBZ",function() getBook(book,ctx,false) end}}
            if not entry or not entry.keep then
                choices[#choices+1] = {"Download this chapter",function() getBook(book,ctx,true) end}
            end
            choices[#choices+1] = {"More Download options",function()
                batch.show(book.mp,chapters(book.mp),loadSeries)
            end}
            if entry then
                choices[#choices+1] = {"Delete options",function()
                    storage.pill(book.mp,ctx,entry.path)
                end}
            end
            menu(book.title,choices)
        end
        return true
    end
    function spec.open(book,ctx)
        if not book.mp_chapter then return false end
        local entry = S.find(book.mp_chapter.key)
        if entry and entry.keep then return entry.path end
        return options(book,ctx)
    end
    spec.info = options

    -- Native Bookshelf popups run these callbacks after closing the dialog.
    function spec.detail(book,ctx)
        local m, ch = book.mp, book.mp_chapter
        if not m or not ch then return end
        local function action(keep)
            return function()
                local ok, err = pcall(getBook, book, ctx, keep)
                if not ok then notice(err) end
            end
        end
        local key = "book:" .. ch.key
        local read = action(false)
        local actions = {
            {id="series",text="Series options",callback=function() spec.folder_info(book,ctx) end},
        }
        if pending[key] then
            actions[2] = {id="cancel",text="Cancel download",callback=function() W.cancel(key) end}
        else
            actions[2] = {id="keep",text="Download this chapter",callback=action(true)}
        end
        actions[3] = {id="batch",text="More Download options",callback=function()
            batch.show(m,chapters(m),loadSeries)
        end}
        local entry=S.find(ch.key)
        if entry then
            local manage={id="manage_downloads",text="Delete options",callback=function()
                storage.pill(m,ctx,entry.path)
            end}
            if entry.keep then actions[2]=manage else actions[4]=manage end
        end
        return { description=book.description, facts={m.title, ch.label},
            actions_label="MangaPill", actions=actions, open=read, open_text="Read now" }
    end

    function spec.local_detail(book, ctx)
        local key = book.filepath:match("/read%-(%d+%-%d+)%.cbz$")
            or book.filepath:match("%[(%d+%-%d+)%]%.cbz$")
        local entry = key and S.find(key)
        if not entry or entry.path ~= book.filepath then return end
        return spec.detail({mp=entry.manga,mp_chapter=entry.chapter},ctx)
    end

    local function search(query,ctx)
        local widget = ctx.widget
        if not widget or not widget._expandSourceNav then return false end
        widget._drilldown_path = {}
        widget:_expandSourceNav{source_kind="mangapill", filepath=prefix.."search/"..os.time(),
            label=query, drill={query=query,label=query,search="MangaPill search"}}
        return true
    end
    local installed,why = pcall(storage.install,search,function(m)
        batch.show(m,chapters(m),loadSeries)
    end)
    if not installed then require("logger").warn("MangaPill Home actions unavailable",why) end
    spec.search_anywhere = search
    function spec.search_anywhere_text() return "Search MangaPill" end
    function spec.search(_,ctx)
        local box
        box = require("ui/widget/inputdialog"):new{
            title="Search MangaPill",input=ctx.prefill or "",input_hint="Manga title",
            buttons={{
                {text="Cancel",callback=function() UI:close(box) end},
                {text="Search",is_enter_default=true,callback=function()
                    local q = box:getInputText():match("^%s*(.-)%s*$")
                    UI:close(box)
                    if q ~= "" and not search(q,ctx) then notice("Bookshelf search navigation unavailable") end
                end},
            }},
        }
        UI:show(box)
        box:onShowKeyboard()
        return true
    end
    function spec.pick(draft,done)
        local choices = {}
        for _, mode in ipairs({"latest","following","updates","saved"}) do
            local selected = mode
            choices[#choices+1] = {names[mode],function()
                draft.source = {kind="mangapill",list=selected}
                done()
            end}
        end
        menu("MangaPill",choices,function() done(false) end)
    end
    function spec.new_shelf(tab)
        if tab.series_boxes == nil then tab.series_boxes = true end
        tab.spine_face_out = tab.spine_face_out or "all"
        tab.spine_same_size = tab.spine_same_size or "height"
    end
    function spec.shelf_name(src) return "MangaPill · " .. (names[src.list] or names.latest) end
    function spec.label() return "MangaPill" end
    function spec.available() return true end
    return spec
end
