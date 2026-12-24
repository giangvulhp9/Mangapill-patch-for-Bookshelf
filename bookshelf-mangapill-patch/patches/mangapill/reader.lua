-- Bound per ReaderUI, not to the shared ReaderStatus prototype.
return function(S, batch, chapters, loadSeries, menu, notice)
    local UI = require("ui/uimanager")
    local Network = require("ui/network/manager")
    local fs = require("libs/libkoreader-lfs")
    local identity = batch.identity
    local onlineTarget

    -- Plugin initialization precedes ReadSettings. Seed existing and new
    -- CBZs once, then leave any subsequent per-book adjustments alone.
    local function defaults(ds)
        if ds:readSetting("mangapill_cbz_defaults") then return end
        ds:saveSetting("zoom_mode", "page")
        ds:saveSetting("normal_zoom_mode", "page")
        ds:saveSetting("kopt_zoom_mode_genus", 4)
        ds:saveSetting("kopt_zoom_mode_type", 2)
        ds:saveSetting("kopt_page_scroll", 0)
        ds:saveSetting("mangapill_cbz_defaults", true)
    end

    -- MangaPill lists newest first. Follow its order, including specials
    -- and fractional chapters, skipping alternate scans of the same number.
    local function neighbours(entry)
        local m, current = entry.manga, identity(entry.chapter)
        local data = chapters(m)
        local ordered, seen, index = {}, {}
        for _, ch in ipairs(data and data.items or {}) do
            local id = identity(ch)
            if not seen[id] then
                ordered[#ordered+1], seen[id] = ch, true
                if id == current then index = #ordered end
            end
        end
        local newer, older
        if index then newer, older = ordered[index-1], ordered[index+1] end
        local number = tonumber(entry.chapter.number)
        -- Prefer a local edition even if that upload disappeared from the
        -- catalog. Without a listing, navigate known local numbers only.
        for key, file in pairs(S.files) do
            if file.manga.id == m.id then
                local ch = file.chapter
                local n = tonumber(ch.number)
                if not index and n and number then
                    if n > number and (not newer or n < tonumber(newer.number)) and S.find(key) then newer = ch end
                    if n < number and (not older or n > tonumber(older.number)) and S.find(key) then older = ch end
                elseif index then
                    local id = identity(ch)
                    if newer and id == identity(newer) and S.find(key) then newer = ch end
                    if older and id == identity(older) and S.find(key) then older = ch end
                end
            end
        end
        return newer, older
    end

    return function(ui, listener)
        local path = ui.document.file
        local continuing = onlineTarget == path
        onlineTarget = nil
        if not path or not path:lower():match("%.cbz$") then return end
        defaults(ui.doc_settings)
        local entry = S.byPath(path)
        if not entry or not ui.status or not ui.switchDocument then return end
        local online = continuing or not entry.keep
        local closed, endDialog, waiting, stopAhead, stopRequest, switching
        local scheduled, tryAfterTurn = false, false
        local function live()
            return not closed and not ui.tearing_down and ui.document and ui.document.file == path
                and require("apps/reader/readerui").instance == ui
        end
        local function inFront()
            return live() and (not UI.getTopmostVisibleWidget or UI:getTopmostVisibleWidget() == ui)
        end
        local function preload()
            if not live() or waiting or switching or stopAhead then return end
            -- A startup notification can still be above the reader.
            -- Try again on a real page turn instead of polling the UI.
            tryAfterTurn = not inFront()
            if tryAfterTurn then return end
            local nextChapter = neighbours(entry)
            if nextChapter and not S.find(nextChapter.key) and Network:isConnected() then
                stopAhead = batch.readChapter(entry.manga, nextChapter, true, function() stopAhead = nil end)
            end
        end
        local function scheduleAhead()
            -- ReaderUI.instance isn't set until after ReaderReady. Give the
            -- first paint priority and never wake Wi-Fi for speculative work.
            if not online or closed or scheduled then return end
            scheduled = true
            UI:scheduleIn(1, function()
                scheduled = false
                local ok, why = pcall(preload)
                if not ok then require("logger").warn("MangaPill read ahead", why) end
            end)
        end
        listener.onReaderReady = scheduleAhead
        listener.onNetworkConnected = scheduleAhead
        function listener:onPageUpdate()
            if tryAfterTurn then scheduleAhead() end
        end

        local function dismissWait()
            waiting = nil
            if stopRequest then stopRequest(); stopRequest = nil end
        end
        local function openChapter(ch)
            if not live() or waiting or switching then return end
            local request = {}
            waiting = request
            local function ready(kind, value)
                if waiting ~= request then return end
                waiting, stopRequest = nil, nil
                if request.dialog then UI:close(request.dialog) end
                if not live() then return end
                if not kind then notice(value); return end
                switching = value
                -- Never tear down the document inside a page-turn event.
                UI:scheduleIn(0, function()
                    if not inFront() then switching = nil; return end
                    if fs.attributes(value, "mode") ~= "file" then
                        switching = nil
                        notice("Chapter no longer available. Try again.")
                        return
                    end
                    if online then onlineTarget = value end
                    ui:switchDocument(value, true)
                end)
            end
            local ok, cancel = pcall(batch.readChapter, entry.manga, ch, false, ready)
            if not ok then ready(nil, tostring(cancel)); return end
            if waiting == request then
                stopRequest = cancel
                request.dialog = menu("Opening "..ch.label.."…", {{"Stay here", dismissWait}}, dismissWait)
            end
        end

        local function showEnd()
            if not live() or endDialog or waiting or switching then return end
            local nextChapter, previous = neighbours(entry)
            local choices = {}
            local function add(label, fn)
                choices[#choices+1] = {label, function()
                    endDialog = nil
                    if live() then fn() end
                end}
            end
            if nextChapter then
                add("Next chapter · "..(nextChapter.number or nextChapter.label), function() openChapter(nextChapter) end)
            end
            if previous then
                add("Previous chapter · "..(previous.number or previous.label), function() openChapter(previous) end)
            end
            if not nextChapter or not previous then
                add("Refresh chapter list", function()
                    if not Network:isConnected() then notice("Connect Wi-Fi to refresh."); return end
                    loadSeries(entry.manga, function(data, err)
                        if not inFront() then return end
                        if data then showEnd() else notice(err) end
                    end, true)
                end)
            end
            add("Close chapter", function()
                UI:scheduleIn(0, function() if inFront() then ui:onHome() end end)
            end)
            endDialog = menu(entry.manga.title.."\n"..entry.chapter.label.." · End of chapter",
                choices, function() endDialog = nil end)
        end
        function ui.status:onEndOfBook()
            if G_reader_settings.isTrue and G_reader_settings:isTrue("end_document_auto_mark") then
                self:markBook(true)
            end
            showEnd()
            return true
        end
        local record = listener.onCloseDocument
        function listener:onSaveSettings()
            -- On a reader switch KOReader can flush the final percentage
            -- after CloseDocument, when ui.document is already nil.
            if closed then
                local ok, why = pcall(S.recordProgress, path, ui.doc_settings)
                if not ok then require("logger").warn("MangaPill read status", why) end
            end
        end
        function listener:onCloseDocument()
            closed = true
            if endDialog then UI:close(endDialog) end
            if waiting and waiting.dialog then UI:close(waiting.dialog) end
            dismissWait()
            if stopAhead then stopAhead() end
            record()
            if S.overLimit then
                UI:scheduleIn(0, function()
                    local ok, why = pcall(S.trim, switching)
                    if not ok then require("logger").warn("MangaPill cache trim", why) end
                end)
            end
        end
    end
end
