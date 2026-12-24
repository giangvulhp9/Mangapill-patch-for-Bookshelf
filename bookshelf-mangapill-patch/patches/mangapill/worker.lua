-- Work runs in one short-lived KOReader child at a time.
return function(P, cache)
    local ffiutil = require("ffi/util")
    local UI = require("ui/uimanager")
    local util = require("util")
    local json = require("rapidjson")
    local lfs = require("libs/libkoreader-lfs")
    local W = {}
    local site = "https://mangapill.com"
    local MB = 1024 * 1024
    -- LuaSocket's high-level request closes the socket after every GET.
    -- Keep one LuaSec connection for the validated images of this chapter
    -- only. Leave proxy handling and older builds on the original path.
    local function pageSession()
        local http = require("socket.http")
        if http.PROXY or type(http.open) ~= "function" then return end
        local ok, https = pcall(require, "ssl.https")
        if not ok or type(https) ~= "table" or type(https.tcp) ~= "function" then return end
        local socketOK, socket = pcall(require, "socket")
        if not socketOK or type(socket) ~= "table" or type(socket.protect) ~= "function" then return end
        local conn, host
        local function close()
            if conn then pcall(conn.close, conn); conn = nil end
        end
        local send = socket.protect(function(path, headers)
            conn:sendrequestline("GET", path)
            conn:sendheaders(headers)
            return conn:receivestatusline()
        end)
        local get = socket.protect(function(req, max)
            local origin, path = req.url:match("^https://([^/]+)(/.*)$")
            if host ~= origin then close(); host = origin end
            local headers = req.headers
            headers.host, headers.connection = host, "keep-alive"
            local reused = conn ~= nil
            conn = conn or http.open(host, 443, https.tcp({}))
            local code, status = send(path, headers)
            -- An idle peer may have closed between pages. Retry only a
            -- stale GET with no status, never an HTTP error or partial body.
            if reused and not code then
                close()
                conn = http.open(host, 443, https.tcp({}))
                code, status = send(path, headers)
            end
            if code ~= 200 then return nil, code or status end
            local response = conn:receiveheaders()
            local length = response["content-length"]
            local encoding = response["transfer-encoding"]
            if length and (encoding or not length:match("^%d+$") or tonumber(length) > max) then
                return nil, "Invalid or oversized image length"
            end
            if encoding and encoding:lower() ~= "chunked" then return nil, "Unsupported transfer encoding" end
            conn:receivebody(response, req.sink)
            if not status or not status:match("^HTTP/1%.1 ") or not (length or encoding)
                or (response.connection or ""):lower():find("close", 1, true) then close() end
            return 1, code
        end)
        return {get=get, close=close}
    end

    local function request(url, max, session)
        local timeout = require("socketutil")
        local chunks, size = {}, 0
        local req = {
            url=url, redirect=false,
            headers={ ["User-Agent"]="KOReader MangaPill Shelf/0.1", Referer=site.."/",
                ["Accept-Encoding"]="identity" },
            sink=function(chunk)
                if chunk then
                    size = size + #chunk
                    if size > max then return nil, "Response too large" end
                    chunks[#chunks+1] = chunk
                end
                return 1
            end,
        }
        timeout:set_timeout(10, 35)
        local get = session and session.get or require("socket.http").request
        local ok, success, code = pcall(get, req, session and max or nil)
        timeout:reset_timeout()
        if not ok then error(success) end
        assert(success and code == 200, "MangaPill request failed (" .. tostring(code) .. ")")
        return table.concat(chunks)
    end

    function W.list(query, page)
        local path = query and ("/search?q=" .. util.urlEncode(query)) or "/chapters"
        if page > 1 then path = path .. (query and "&" or "?") .. "page=" .. page end
        return P.catalog(request(site .. path, 4*MB), page)
    end

    function W.series(m)
        assert(P.series(m.path) == m.id)
        return P.chapters(request(site .. m.path, 5*MB), m.id)
    end

    local function picture(url, max, session)
        assert(P.image(url), "Unsupported image host")
        local bytes = request(url, max, session)
        return bytes, assert(P.format(bytes), "Unsupported image response")
    end

    function W.cover(url, stage)
        local bytes, ext = picture(url, 2*MB)
        local f = assert(io.open(stage,"wb"))
        assert(f:write(bytes))
        assert(f:close())
        return { ext=ext }
    end

    -- Keep at least 100 MiB for the Kindle and space for ZIP headers.
    local function space(stage, bytes)
        local dir = stage:match("^(.*)/")
        if not dir or lfs.attributes(dir,"mode") ~= "directory" then
            error("Download folder missing: "..tostring(dir), 0)
        end
        -- Older KOReader builds return (total, free). Newer ones add
        -- available, which excludes reserved blocks and may be zero.
        local ok, total, free, available = pcall(ffiutil.df, dir)
        if available == nil then available = free end
        if not ok or type(total) ~= "number" or not (total > 0)
            or type(available) ~= "number" or not (available >= 0 and available <= total) then
            local reason = not ok and tostring(total)
                or (type(free) == "string" and free) or "Invalid free-space report"
            error("Cannot check storage for "..dir.."\n"..reason, 0)
        end
        if available <= 101*MB + bytes then
            error(string.format("Low storage (%.1f MiB available). Free space before resuming.",
                available/MB), 0)
        end
    end
    function W.archive(m, ch, stage, maxBytes, report)
        assert(P.chapter(ch.path) == ch.key and ch.key:match("^%d+") == m.id)
        space(stage, 0)
        local pages = P.pages(request(site .. ch.path, 4*MB))
        local archive = require("ffi/archiver")
        local zip = archive.Writer:new()
        assert(zip:open(stage, "zip"), "Cannot write temporary CBZ")
        local sizes, total = {}, 0
        local function add(name, bytes)
            space(stage, #bytes)
            total = total + #bytes
            assert(total < maxBytes, "Chapter exceeds size limit")
            assert(zip:addFileFromMemory(name, bytes), "CBZ write failed. Check free space.")
            sizes[name] = #bytes
        end
        local session
        local ok, err = pcall(function()
            zip:setZipCompression("store")
            add("ComicInfo.xml", P.comicInfo(m, ch))
            if #pages > 1 then session = pageSession() end
            for i, url in ipairs(pages) do
                local bytes, ext = picture(url, 12*MB, session)
                add(string.format("%04d.%s", i, ext), bytes)
                if report then report(i,#pages) end
                if i % 4 == 0 then collectgarbage("collect") end
            end
        end)
        if session then session.close() end
        zip:close()
        if not ok then error(err) end
        -- Writer:close doesn't return a result. Reopen before publishing.
        local reader = archive.Reader:new()
        assert(reader:open(stage), "Cannot verify CBZ")
        local valid = true
        for entry in reader:iterate() do
            if sizes[entry.path] ~= tonumber(entry.size) then valid = false; break end
            sizes[entry.path] = nil
        end
        reader:close()
        assert(valid and not next(sizes), "Incomplete CBZ")
        return { pages=#pages }
    end

    local pending, queue, current = {}, {}, nil
    local paused, stopped = false, false
    local function reply(pid) return cache .. "/result-" .. tostring(pid) .. ".json" end
    -- One byte per new whole percent, at most 100 per chapter. Use the
    -- worker pipe, not a file per page on the Kindle's flash storage.
    local function readProgress(job)
        local n=ffiutil.getNonBlockingReadSize(job.fd)
        if not n or n<=0 then return end
        local ffi=require("ffi")
        local buf=ffi.new("uint8_t[100]")
        local got=tonumber(ffi.C.read(job.fd,buf,math.min(n,100)))
        if got>0 then job.progress(tonumber(buf[got-1])) end
    end
    local function closePipe(job)
        if job.fd then
            pcall(function() require("ffi").C.close(job.fd) end)
            job.fd=nil
        end
    end
    local function run()
        if stopped or paused or current or #queue == 0 then return end
        local job = table.remove(queue, 1)
        current = job
        local function complete(result, err)
            current, pending[job.key] = nil, nil
            for _, cb in ipairs(job.callbacks) do
                local ok, why = pcall(cb, result, err, job.low)
                if not ok then require("logger").warn("MangaPill callback", why) end
            end
            if job.stage then os.remove(job.stage) end
            if queue[1] then UI:scheduleIn(queue[1].low and 0.15 or 0, run) end
        end
        if job.stage and lfs.attributes(job.stage) then
            job.stage = nil
            return complete(nil, "Unfinished .part file exists. Inspect it before retrying.")
        end
        local function childWork(child, fd)
            local last=0
            local function report(page,total)
                local percent=math.floor(100*page/total)
                if percent>last then
                    last=percent
                    pcall(ffiutil.writeToFD,fd,string.char(percent))
                end
            end
            local ok, result = pcall(job.work, fd and report or nil)
            local data = ok and { result=result } or { error=tostring(result) }
            util.writeToFile(json.encode(data), reply(child))
        end
        local pipe=job.progress and ffiutil.writeToFD and ffiutil.getNonBlockingReadSize and true or false
        local pid,fd=ffiutil.runInSubProcess(childWork,pipe)
        if not pid and pipe then pid,fd=ffiutil.runInSubProcess(childWork) end
        if not pid then return complete(nil, "KOReader could not start background work") end
        job.pid,job.fd = pid,fd
        if job.progress then pcall(job.progress,0) end
        local start, polls = os.time(), 0
        local function poll()
            if stopped then return end
            if job.fd then pcall(readProgress,job) end
            if not ffiutil.isSubProcessDone(pid) then
                if os.time()-start > job.timeout then W.cancel(job.key) end
                polls = polls + 1
                UI:scheduleIn(not job.low and polls < 5 and 0.1 or 0.25, poll)
                return
            end
            closePipe(job)
            local raw = util.readFromFile(reply(pid))
            os.remove(reply(pid))
            if job.cancelled then return complete(nil, "Cancelled or timed out") end
            local ok, decoded = pcall(json.decode, raw or "")
            if not ok or type(decoded) ~= "table" then
                return complete(nil, "No background response. Check storage and network.")
            end
            complete(decoded.result, decoded.error)
        end
        UI:scheduleIn(job.low and 0.25 or 0.1, poll)
    end

    function W.pause()
        paused = true
        if current then W.cancel(current.key) end
    end
    function W.resume()
        paused = false
        run()
    end
    function W.shutdown()
        if stopped then return end
        stopped = true
        if current and current.pid then
            ffiutil.terminateSubProcess(current.pid)
            ffiutil.isSubProcessDone(current.pid, true)
            closePipe(current)
            os.remove(reply(current.pid))
            if current.stage then os.remove(current.stage) end
        end
    end

    -- A series badge may already have queued the listing a user just
    -- opened. Move it ahead of background art, without a second request.
    function W.promote(key)
        local job = pending[key]
        if not job or not job.low then return end
        job.low = false
        if job == current then return end
        for i, entry in ipairs(queue) do
            if entry == job then
                table.remove(queue, i)
                table.insert(queue, 1, job)
                break
            end
        end
    end

    function W.submit(key, work, cb, stage, low, timeout, progress)
        local old = pending[key]
        if old then
            if not low then W.promote(key) end
            old.callbacks[#old.callbacks+1] = cb
            return
        end
        local job = { key=key, work=work, callbacks={cb}, progress=progress, stage=stage, low=low, timeout=timeout or 50 }
        pending[key] = job
        local position = low and #queue+1 or 1
        if low == "ahead" then
            -- Read-ahead can pass queued cover/badge jobs, not user actions.
            for i, entry in ipairs(queue) do
                if entry.low then position = i; break end
            end
        end
        table.insert(queue, position, job)
        run()
    end

    function W.cancel(key)
        local job = pending[key]
        if not job then return end
        if job == current then
            job.cancelled = true
            ffiutil.terminateSubProcess(job.pid)
        else
            for i, entry in ipairs(queue) do
                if job == entry then table.remove(queue,i); break end
            end
            pending[key] = nil
            for _, cb in ipairs(job.callbacks) do pcall(cb,nil,"Cancelled") end
        end
    end
    return W
end
