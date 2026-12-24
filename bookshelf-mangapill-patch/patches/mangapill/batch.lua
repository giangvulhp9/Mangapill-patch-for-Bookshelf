-- One durable batch. Only its current chapter enters the worker queue.
-- A restart replays the plan against the actual files, not a guessed cursor.
return function(W, S, pending, changed, menu, notice, P)
    local UI = require("ui/uimanager")
    local Network = require("ui/network/manager")
    local lfs = require("libs/libkoreader-lfs")
    local B = {}
    local active
    local transfers = {}
    local function identity(ch)
        local n = tonumber(ch.number)
        return n and ("n:"..n) or ch.key
    end
    B.identity = identity
    local function transferKey(m, ch)
        return m.id .. ":" .. identity(ch)
    end
    local function safe(fn, fail)
        local ok, err = pcall(fn)
        if not ok then fail(tostring(err)) end
    end

    -- Single and bulk actions share this gate. A complete cached copy can
    -- become permanent by moving it, without fetching its pages again.
    local function acquire(m, ch, keep, inventory, job, done)
        local key = "book:" .. ch.key
        local old = S.locate(m, ch, inventory)
        if old and (old.keep or not keep) then
            if old.recovered and old.keep then S.keep(m, ch, old.path, true) end
            done("existing", old.path)
            return
        end
        local dest = S.destination(m,ch,keep)
        assert(not lfs.attributes(dest), "Destination occupied. Nothing overwritten.")
        if old then
            local attr = assert(lfs.attributes(old.path))
            assert(not old.recovered and attr.size == old.size and attr.modification == old.modified,
                "Changed or untracked cache file. Inspect before moving: "..old.path)
            local reader = require("apps/reader/readerui").instance
            assert(not (reader and reader.document and reader.document.file == old.path),
                "Close this chapter before moving it to Downloads.")
            assert(os.rename(old.path, dest))
            S.keep(m, ch, dest, true)
            require("docsettings").updateLocation(old.path, dest, false)
            changed()
            done("moved", dest)
            return
        end
        local transfer = transferKey(m,ch)
        assert(not pending[key] and not transfers[transfer], "Chapter already queued")
        local part = dest .. ".part"
        local flight = {key=key, readers={}}
        pending[key], transfers[transfer] = true, flight
        local function finish(kind, value)
            pending[key], transfers[transfer] = nil, nil
            changed()
            for _, reader in ipairs(flight.readers) do
                local ok, why = pcall(reader, kind, value)
                if not ok then require("logger").warn("MangaPill chapter switch", why) end
            end
            done(kind, value)
        end
        W.submit(key, function(report)
            -- A queued job may start after another action has completed.
            assert(not lfs.attributes(dest), "File appeared before download. Retry to recheck.")
            return W.archive(m,ch,part,keep and 256*1024*1024 or S.limit,report)
        end, function(result,err)
            if not result then finish(nil,err); return end
            local ok, why = pcall(function()
                assert(not lfs.attributes(dest), "Destination appeared during download")
                assert(os.rename(part,dest))
                S.keep(m,ch,dest,keep)
                if not keep then S.trim(dest) end
            end)
            if ok then finish("saved",dest) else finish(nil,tostring(why)) end
        end, part, job.ahead and "ahead" or false, 600, function(percent) P.page(job,percent) end)
        if not job.ahead then changed() end
    end

    -- A reader can join the exact transfer already fetching this chapter
    -- (including a batch or a different upload of the same number). Only
    -- the owner of speculative work gets a cancellation handle.
    function B.readChapter(m, ch, ahead, done)
        local id = transferKey(m,ch)
        local flight = transfers[id]
        if flight then
            if not ahead then
                table.insert(flight.readers, done)
                W.promote(flight.key)
            end
            return
        end
        if ahead and active then return end
        local entry = S.find(ch.key)
        if entry then done("existing",entry.path); return end
        local old, inventory = S.locate(m,ch)
        if not old and not Network:isConnected() then
            done(nil,"Connect Wi-Fi to load "..ch.label..".")
            return
        end
        local job = {manga=m, items={ch}, index=1, ahead=ahead}
        acquire(m,ch,false,inventory,job,done)
        local owned = transfers[id]
        if owned then
            return function()
                if transfers[id] == owned then W.cancel(owned.key) end
            end
        end
    end

    local function confirm(title, label, fn)
        UI:show(require("ui/widget/confirmbox"):new{ text=title, ok_text=label,
            ok_callback=function() safe(fn,notice) end })
    end

    function B.single(book, ctx, keep)
        local m, ch = book.mp, book.mp_chapter
        local key = "book:" .. ch.key
        -- Share one directory scan within this tap, never across a Wi-Fi
        -- prompt or confirmation where files may have changed.
        local old, inventory = S.locate(m,ch)
        local function start()
            if pending[key] then notice("Chapter already queued"); return end
            safe(function()
                local job={manga=m,items={ch},index=1}
                acquire(m,ch,keep,inventory,job,function(kind,path)
                    P.close(job)
                    if not kind then notice(path)
                    elseif not keep and ctx.open and UI:isWidgetShown(ctx.widget)
                        and not require("apps/reader/readerui").instance then ctx.open(path)
                    elseif keep then notice(kind == "existing" and "Already saved" or "Saved to "..path)
                    else notice("Chapter ready. Tap it to read.") end
                end)
                if pending[key] then
                    P.show(job,{
                        {"Continue in background",function() end},
                        {"Cancel download",function() W.cancel(key) end},
                    })
                end
            end, notice)
        end
        if old then start(); return end
        local function online()
            if transfers[transferKey(m,ch)] then notice("Chapter already queued"); return end
            if not inventory then old, inventory = S.locate(m,ch) end
            if not old and tonumber(ch.number) then
                for id, e in pairs(S.files) do
                    if id ~= ch.key and e.manga.id == m.id and identity(e.chapter) == identity(ch)
                        and S.find(id) then
                        inventory = nil
                        confirm(ch.label.." already has a local copy. Download another edition?",
                            "Download another edition",start)
                        return
                    end
                end
            end
            start()
        end
        -- Let the worker resolve the actual site. runWhenOnline also
        -- performs a separate DNS probe on the Kindle's UI thread.
        if Network.runWhenConnected then Network:runWhenConnected(online)
        else Network:runWhenOnline(online) end
        inventory = nil
    end

    -- MangaPill sometimes lists multiple groups for one chapter. Prefer an
    -- existing copy, then an in-flight upload. Keep specials distinct by ID.
    local function selectChapters(m, data, unread, limit, first, last)
        local groups, ordered, inventory = {}, {}, S.inventory()
        local function consider(ch, index)
            local id, num = identity(ch), tonumber(ch.number)
            if first and (not num or num < first or num > last) then return end
            local g = groups[id]
            if not g then
                if not index then return end
                g = { priority=-1, position=index, number=num }
                groups[id] = g
                ordered[#ordered+1] = g
            end
            local file = S.locate(m,ch,inventory)
            local priority = file and (file.keep and 3 or 2) or (pending["book:"..ch.key] and 1 or 0)
            if priority > g.priority then g.priority, g.ch = priority, ch end
            if unread and g.priority < 3 and not g.read then g.read = S.read(ch.key) end
        end
        for i, ch in ipairs(data.items) do consider(ch,i) end
        -- Include older local editions no longer listed by the website.
        for _, entry in pairs(S.files) do
            if entry.manga.id == m.id then consider(entry.chapter) end
        end
        table.sort(ordered,function(a,b)
            if a.number and b.number then return a.number < b.number end
            if a.number or b.number then return a.number ~= nil end
            return a.position > b.position
        end)
        local items, saved, cached = {}, 0, 0
        for _,g in ipairs(ordered) do
            if g.priority == 3 then saved = saved+1
            elseif not g.read and (not limit or #items < limit) then
                items[#items+1] = g.ch
                if g.priority == 2 then cached = cached+1 end
            end
        end
        return items, saved, cached
    end

    local function progress(job)
        return string.format("%s\n%d / %d complete · %d already saved\n%d moved from cache",
            job.manga.title,job.index-1,#job.items,job.skipped,job.moved)
    end
    local function stop(job, reason)
        if active ~= job then return end
        active = nil
        P.close(job)
        if reason then notice("Batch paused. "..reason.."\nResume from Download.")
        else
            S.setPlan(nil)
            notice("Batch finished\n"..progress(job))
        end
        changed()
    end
    local function step(job)
        if active ~= job then return end
        local function pause(err) stop(job, tostring(err)) end
        safe(function()
            local ch = job.items[job.index]
            if not ch then stop(job); return end
            local key = "book:"..ch.key
            if pending[key] or transfers[transferKey(job.manga,ch)] then
                UI:scheduleIn(1,function() step(job) end)
                return
            end
            -- Recheck other editions in case a single chapter was saved
            -- while this series was waiting.
            if ch.number then
                for _, e in pairs(S.files) do
                    if e.manga.id == job.manga.id and identity(e.chapter) == identity(ch)
                        and S.find(e.chapter.key) then
                        ch = e.chapter
                        if e.keep then break end
                    end
                end
            end
            key = "book:"..ch.key
            if not S.locate(job.manga,ch,job.inventory) and not Network:isConnected() then
                pause("Connect Wi-Fi."); return
            end
            job.current = key
            acquire(job.manga,ch,true,job.inventory,job,function(kind,value)
                job.current = nil
                if active ~= job then return end
                if not kind then pause(value); return end
                if kind == "existing" then job.skipped = job.skipped+1 end
                if kind == "moved" then job.moved = job.moved+1 end
                job.index=job.index+1
                P.advance(job,kind=="saved")
                UI:scheduleIn(kind=="saved" and 1 or 0.05,function() step(job) end)
            end)
        end, pause)
    end

    local function monitor(job)
        local function halt(cancel)
            if active ~= job then return end
            active = nil
            if job.current then W.cancel(job.current) end
            if cancel then S.setPlan(nil) end
            notice(cancel and "Batch cancelled. Saved chapters kept." or "Batch paused.")
        end
        P.show(job,{
            {"Continue in background",function() end},
            {"Pause",function() halt(false) end},
            {"Cancel remaining",function() halt(true) end},
        })
    end

    local function run(plan)
        assert(not active, "A batch is already running")
        active = {manga=plan.manga, items=plan.items, index=1, skipped=0, moved=0, inventory=S.inventory()}
        monitor(active)
        step(active)
    end
    local function input(title,hint,fn)
        local box
        box = require("ui/widget/inputdialog"):new{title=title,input_hint=hint,buttons={{
            {text="Cancel",callback=function() UI:close(box) end},
            {text="Next",is_enter_default=true,callback=function()
                local value = box:getInputText()
                UI:close(box)
                safe(function() fn(value) end,notice)
            end},
        }}}
        UI:show(box)
        box:onShowKeyboard()
    end
    B.input = input
    local function choose(m,data)
        local function preview(unread,limit,first,last)
            local items,saved,cached = selectChapters(m,data,unread,limit,first,last)
            if #items == 0 then notice("No new chapters to save. Already saved: "..saved); return end
            local text = string.format("%s\nKeep %d chapters? %s to %s\n%d to fetch · %d cached · %d already saved\nOne edition per number. Storage reserve: 100 MiB.",
                m.title,#items,items[1].label,items[#items].label,#items-cached,cached,saved)
            confirm(text,"Start batch",function()
                assert(not active and not S.plan(),"Another batch is pending")
                local plan={manga=m,items=items}
                S.setPlan(plan)
                run(plan)
            end)
        end
        local choices={}
        for _,n in ipairs({5,10,20}) do
            local count=n
            choices[#choices+1]={"Next "..count.." unread",function() preview(true,count) end}
        end
        choices[4]={"Custom unread amount",function()
            input("How many unread chapters?","Example: 12",function(value)
                local count=tonumber(value:match("^%s*(%d+)%s*$") or "")
                assert(count and count>0,"Enter a positive whole number")
                preview(true,count)
            end)
        end}
        choices[5]={"Chapter range",function()
            input("Inclusive chapter range","Example: 10-25.5",function(value)
                local a,b=value:match("^%s*([%d%.]+)%s*%-%s*([%d%.]+)%s*$")
                a,b=tonumber(a),tonumber(b)
                assert(a and b and a<=b,"Enter a range such as 10-25.5")
                preview(false,nil,a,b)
            end)
        end}
        choices[6]={"All unread",function() preview(true) end}
        choices[7]={"Entire series",function() preview(false) end}
        menu(m.title,choices)
    end

    function B.show(m,data,loadSeries)
        local job = active
        if job then
            monitor(job)
            return
        end
        local plan = S.plan()
        if plan then
            menu("Unfinished batch · "..plan.manga.title,{
                {"Resume missing chapters",function() run(plan) end},
                {"Cancel remaining",function() S.setPlan(nil); notice("Saved chapters kept.") end},
            })
            return
        end
        if data then choose(m,data); return end
        Network:runWhenOnline(function()
            loadSeries(m,function(result,err)
                if result then choose(m,result) else notice(err) end
            end,true)
        end)
    end
    return B
end
