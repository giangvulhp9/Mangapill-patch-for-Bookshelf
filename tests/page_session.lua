-- Run from mangapill.py with the same archive and storage fixtures.
local L = package.loaded
local http, socket, https = L["socket.http"], L.socket, L["ssl.https"]
local parser = dofile(patch_dir.."/mangapill/parser.lua")
local worker = dofile(patch_dir.."/mangapill/worker.lua")(parser, root)
local host = "cdn.readdetectiveconan.com"
local chapter = {key="1-2", path="/chapters/1-2/example", label="Chapter 2"}
local series = {id="1", title="Example"}
local count, scenario, opens, closes, attempts, completed
local function path(i) return "/file/page-"..i..".webp?h=abc" end
local function image(i) return "RIFF1234WEBPpage"..i end
local function check(headers)
    assert(headers.Referer=="https://mangapill.com/" and headers["Accept-Encoding"]=="identity")
    assert(headers["User-Agent"])
end
local function request(req)
    check(req.headers)
    assert(req.redirect==false)
    if req.url=="https://mangapill.com"..chapter.path then
        for i=1,count do
            assert(req.sink('<img class="js-page" alt="Page '..i..'" data-src="https://'..host..path(i)..'">'))
        end
    else
        attempts=attempts+1
        assert(req.url=="https://"..host..path(attempts))
        assert(req.sink(image(attempts)))
    end
    return 1,200
end
local function open(name,port,create)
    assert(name==host and port==443 and create=="tls")
    opens=opens+1
    local conn={}
    function conn:sendrequestline(method,uri)
        assert(not self.closed and method=="GET" and uri==path(completed+1))
        attempts=attempts+1
    end
    function conn:sendheaders(headers)
        check(headers)
        assert(headers.host==host and headers.connection=="keep-alive")
    end
    function conn:receivestatusline()
        if attempts==2 then
            if scenario=="stale" then return nil,"closed" end
            if scenario=="redirect" then return 302,"HTTP/1.1 302 Found" end
            if scenario=="limited" then return 429,"HTTP/1.1 429 Too Many Requests" end
        end
        return 200,"HTTP/1.1 200 OK"
    end
    function conn:receiveheaders()
        if scenario=="chunked" then return {["transfer-encoding"]="chunked"} end
        if scenario=="unframed" then return {} end
        local headers={["content-length"]=tostring(#image(completed+1))}
        if scenario=="close" then headers.connection="Close" end
        if scenario=="large" then headers["content-length"]="12582913" end
        return headers
    end
    function conn:receivebody(_,sink)
        local bytes=image(completed+1)
        if scenario=="invalid" then bytes="<html>blocked</html>" end
        assert(sink(bytes:sub(1,5)))
        if scenario=="partial" and attempts==2 then error("body interrupted") end
        assert(sink(bytes:sub(6)))
        assert(sink(nil))
        return 1
    end
    function conn:close()
        if not self.closed then closes=closes+1 end
        self.closed=true
    end
    return conn
end
L.socket={protect=function(fn) return fn end}
L["ssl.https"]={tcp=function() return "tls" end}
local function run(mode, connections, requests, failure)
    scenario, opens, closes, attempts, completed = mode, 0, 0, 0, 0
    count = mode=="normal" and 20 or 3
    L["socket.http"]={request=request, open=open}
    if mode=="old" then L["socket.http"].open=nil end
    if mode=="proxy" then L["socket.http"].PROXY="http://localhost" end
    local dest=root..(mode=="normal" and "/session.cbz" or "/probe.cbz")
    local ok, result=pcall(worker.archive,series,chapter,dest,100*1024*1024,function(i,n)
        assert(n==count and i==completed+1)
        completed=i
    end)
    if failure then
        assert(not ok and tostring(result):find(failure,1,true),tostring(result))
    else
        assert(ok and result.pages==count and completed==count,tostring(result))
    end
    assert(opens==connections and closes==opens and attempts==requests,mode)
end
run("normal",1,20)
run("chunked",1,3)
run("close",3,3)
run("unframed",3,3)
run("stale",2,4)
run("old",0,3)
run("proxy",0,3)
run("redirect",1,2,"302")
run("limited",1,2,"429")
run("large",1,1,"oversized")
run("invalid",1,1,"Unsupported image response")
run("partial",1,2,"body interrupted")
L["socket.http"], L.socket, L["ssl.https"] = http, socket, https
print("PASS chapter HTTPS: 20 pages / 1 connection, reconnect, fallback, failures and cleanup")
