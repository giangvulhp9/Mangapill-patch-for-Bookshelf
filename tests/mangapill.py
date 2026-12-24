"""Run with Python + lupa.luajit21 from the repository root. No network needed."""
import html
import json
import os
import tempfile
from pathlib import Path
from urllib.parse import quote
from zipfile import ZipFile, ZIP_STORED

from lupa.luajit21 import LuaRuntime

lua = LuaRuntime(unpack_returned_tuples=True)
env = lua.globals()


def plain(obj):
    if not hasattr(obj, "items"):
        return obj
    d = {k: plain(v) for k, v in obj.items()}
    if d and all(isinstance(k, int) for k in d):
        return [d[i+1] for i in range(len(d))]
    return d


def attributes(path, key=None):
    p = Path(path)
    if p.exists():
        values = dict(mode="file" if p.is_file() else "directory",
                      size=p.stat().st_size, modification=p.stat().st_mtime)
        return values.get(key) if key else lua.table_from(values)


def write(path, content, *_):
    Path(path).write_bytes(content.encode())
    return True


def read(path, *_):
    if Path(path).is_file():
        return Path(path).read_bytes().decode()


def archive_write(path, entries):
    with ZipFile(path, "w", compression=ZIP_STORED) as file:
        for name, content in entries.items():
            file.writestr(name, content)
    return True


def archive_read(path):
    with ZipFile(path) as file:
        return lua.table_from([dict(path=i.filename, size=i.file_size)
                               for i in file.infolist()], recursive=True)


env.patch_dir = Path("bookshelf-mangapill-patch/patches").resolve().as_posix()
env.attributes = attributes
env.files = lambda p: lua.table_from(os.listdir(p))
env.read = read
env.write = write
env.mkdirs = lambda p: Path(p).mkdir(parents=True, exist_ok=True) or True
env.escape = lambda s: quote(s, safe="")
env.unescape = html.unescape
env.encode = lambda t: json.dumps(plain(t), sort_keys=True)
env.decode = lambda s: lua.table_from(json.loads(s), recursive=True)
env.pack_zip = archive_write
env.unpack_zip = archive_read
env.replace = lambda a, b: os.replace(a, b) or True
with tempfile.TemporaryDirectory(dir=".") as tmp:
    env.root = Path(tmp).resolve().as_posix()
    lua.execute(r"""
    local L = package.loaded
    os.rename = replace
    local later, dialog, hook, spec, changed = {}, nil, nil, nil, 0
    local function drain()
        local i = 0
        while #later > 0 do
            i = i + 1; assert(i<1000, "Queue never drained")
            table.remove(later,1)()
        end
    end
    local function click(i)
        assert(dialog.buttons, dialog.text)
        dialog.buttons[i][1].callback()
    end
    local function fetch(source,drill)
        spec.fetch(source,drill,0,10)
        drain()
        -- The initial list triggers a redraw which starts visible cover jobs.
        spec.fetch(source,drill,0,10)
        drain()
        return spec.fetch(source,drill,0,10)
    end
    L.logger = {warn=function(...) error(table.concat({...}," ")) end}
    L.userpatch = {registerPatchPluginFunc=function(name,fn)
        assert(name=="bookshelf"); hook=fn end}
    local bs = {SOURCE_API=1,registerSource=function(_,id,t)
        assert(id=="mangapill" and t.api==1); spec=t; return true end,
        sourceChanged=function(_,id) assert(id=="mangapill"); changed=changed+1 end}
    L.pluginloader = {getPluginInstance=function() return bs end}
    bs.ui = {registerModule=function(self,name,listener) self[name]=listener end}
    L.datastorage = {getPatchesDir=function() return patch_dir end,
        getFullDataDir=function() return root end,getSettingsDir=function() return root end}
    L["ui/uimanager"] = {scheduleIn=function(_,_,fn) later[#later+1]=fn end,
        setDirty=function() end,isWidgetShown=function() return true end, show=function(_,d) dialog=d end,
        close=function(_,d) if d.onCloseWidget then d:onCloseWidget() end end}
    -- Simulate the Bookshelf cover classes, keeping native tap behavior.
    local function drawCover(name,values)
        local slot=setmetatable(values,{__index=L["lib/bookshelf_"..name]})
        slot.width,slot.height=100,150
        slot:init()
        local bb={}
        assert(slot:paintTo(bb,20,30)=="original" and slot:onTap()=="opened")
        if bb.text then assert(bb.x+bb.width==118 and bb.y==32,bb.text) end
        slot:free()
        return bb.text
    end
    local function resetHome()
        for _,name in ipairs({"spine_widget","series_box_widget","folder_stack","series_stack"}) do
            L["lib/bookshelf_"..name]={
                init=function() end,paintTo=function() return "original" end,
                free=function() end,onTap=function() return "opened" end,
            }
        end
        L["lib/bookshelf_widget"]={
            _openGroupMenu=function() return "original" end,
            _sourceFileDetail=function(self,book) return spec.local_detail(book,{widget=self}) end,
        }
    end
    resetHome()
    local widget = {new=function(_,t) return t end}
    L.device={screen={getWidth=function() return 800 end,getHeight=function() return 1000 end,
        scaleBySize=function(_,n) return n end}}
    L["ui/geometry"]=widget
    L["ui/widget/container/centercontainer"]=widget
    L["ui/font"]={getFace=function() return {} end}
    L["ui/widget/textwidget"]={new=function(_,t)
        t.getSize=function() return {h=22,w=60} end
        t.setText=function(self,s) self.text=s end
        return t
    end}
    L["ffi/blitbuffer"]={COLOR_BLACK=0,COLOR_WHITE=255}
    L["ui/widget/container/framecontainer"]={new=function(_,t)
        t.getSize=function() return {h=22,w=30} end
        t.paintTo=function(self,bb,x,y)
            bb.text,bb.x,bb.y,bb.width=self[1].text,x,y,self:getSize().w
        end
        t.free=function() end
        return t
    end}
    local painted={}
    L["ui/widget/progresswidget"]={new=function(_,t)
        t.setPercentage=function(self,n) assert(n>=0 and n<=1);self.percentage=n;painted[#painted+1]=n end
        return t
    end}
    L["ui/widget/confirmbox"] = widget
    local input
    L["ui/widget/inputdialog"] = { new=function(_,t)
        t.onShowKeyboard=function() end
        t.getInputText=function() return input end
        return t
    end }
    L["ui/widget/container/inputcontainer"]=widget
    L["ui/widget/infomessage"], L["ui/widget/buttondialog"] = widget, widget
    L["apps/reader/readerui"] = {}
    L["ui/network/manager"] = {isConnected=function() return true end,
        runWhenOnline=function(_,fn) fn() end}
    G_reader_settings = { readSetting=function() return root end }
    local scans=0
    L["libs/libkoreader-lfs"] = {attributes=attributes,dir=function(p)
        scans=scans+1
        local list,i=files(p),0
        return function() i=i+1;return list[i] end
    end}
    L.util = {readFromFile=read,writeToFile=function(data,path) return write(path,data) end,
        makePath=mkdirs,urlEncode=escape,
        htmlEntitiesToUtf8=unescape,getSafeFilename=function(t) return t end}
    L.rapidjson = {encode=encode,decode=decode}
    local space = 999*1024*1024
    L["ffi/util"] = {realpath=function(p) return p end,df=function() return space,space,space end,terminateSubProcess=function() end,
        runInSubProcess=function(fn,pipe)
            fn(42,pipe and 8 or nil)
            return 42,pipe and 9 or nil
        end,
        isSubProcessDone=function() return true end}
    local stream,openPipes,clock="",0,100
    local ffiutil=L["ffi/util"]
    ffiutil.getTimestamp=function() return clock end
    ffiutil.writeToFD=function(fd,s) assert(fd==8);stream=stream..s;openPipes=1 end
    ffiutil.getNonBlockingReadSize=function(fd) assert(fd==9);return #stream end
    L.ffi={new=function() return {} end,C={
        read=function(_,buf,n)
            for i=1,n do buf[i-1]=stream:byte(i) end
            stream=stream:sub(n+1);return n
        end,
        close=function(fd) assert(fd==9);openPipes=0;stream="" end}}
    local progress=dofile(patch_dir.."/mangapill/progress.lua")()
    local probe={items={{number="2.5"}},index=1}
    progress.page(probe,0)
    clock=130;progress.page(probe,50)
    local ratio,line=progress.status(probe)
    assert(ratio==0.5 and line:find("30s left",1,true) and line:find("2.5",1,true),line)
    clock=160;assert(select(2,progress.status(probe)):find("1m left",1,true))
    clock=700;assert(select(2,progress.status(probe)):find("10m left",1,true))
    L.socketutil = {set_timeout=function() end,reset_timeout=function() end}
    L.docsettings = {findSidecarFile=function() end,updateLocation=function(old,new) assert(attributes(new) and not attributes(old)) end}
    L["ffi/archiver"] = {
        Writer={new=function() local out, files = nil, {}
            return {open=function(_,p) out=p; return true end,setZipCompression=function() end,
                addFileFromMemory=function(_,name,bytes) files[name]=bytes; return true end,
                close=function() pack_zip(out,files) end} end},
        Reader={new=function() local files
            return {open=function(_,p) files=unpack_zip(p); return true end,
                iterate=function() local i=0; return function() i=i+1; return files[i] end end,
                close=function() end} end}
    }
    local cdn = "https://cdn.readdetectiveconan.com/file/"
    local path = "/manga/10/test"
    local ch = "/chapters/10-123/test-chapter-2"
    local cover = '<img data-src="'..cdn..'cover.jpg">'
    local list = '<a href="'..path..'"><div>A &amp; B</div><div>Other title</div></a>'
    local chapter = '<a href="'..ch..'">Group 3 Chapter 2.5</a>'
    local updates, bad, calls = false, false, 0
    local imageCalls, extra, issued = 0, "", {}
    L["socket.http"] = {request=function(r)
        assert(r.redirect==false)
        calls = calls+1
        local data
        if r.url=="https://mangapill.com/chapters" then
            data='<a href="'..ch..'">'..cover..'</a><a href="'..ch..'">#2.5</a>'..list
        elseif r.url:find("search?q=A%20B",1,true) then
            data='<a href="'..path..'">'..cover..'</a>'..list..'<a href="/search?q=A&amp;page=2">Next</a>'
        elseif r.url=="https://mangapill.com"..path then
            data=extra..(updates and '<a href="/chapters/10-456/test-chapter-3">Chapter 3</a>' or "")..chapter
        elseif r.url:find("https://mangapill.com/chapters/10-",1,true) then
            local id=r.url:match("/chapters/(%d+%-%d+)")
            issued[id]=(issued[id] or 0)+1
            data='<img class="js-page" data-src="'..cdn..'page.jpg" alt="Page 1">'
        elseif r.url:find(cdn,1,true)==1 then
            if r.url:find("page.jpg",1,true) then imageCalls=imageCalls+1 end
            data=bad and '<html>blocked</html>' or 'RIFF1234WEBPfixture'
        else error(r.url) end
        assert(r.sink(data)); return 1,200
    end}
    dofile(patch_dir.."/2-bookshelf-mangapill.lua")
    hook()
    assert(spec and spec.available())
    bs.ui.mangapill_events:onSuspend()
    bs.ui.mangapill_events:onResume()
    local draft={}
    spec.pick(draft,function() end); click(2)
    assert(draft.source.list=="following")
    local books = fetch({})
    assert(books[1].title=="A & B" and books[1].has_cover and books[1].author=="#2.5")
    assert(changed>0)
    local ctx={widget={_expandSourceNav=function(_,r) nav=r.drill end},open=function(p) opened=p end}
    assert(spec.search_anywhere("A B",ctx))
    local results=fetch({},nav)
    assert(#results==2 and results[2].drill.page==2)
    -- Deliver partial page reports separately, just as the worker poll does.
    local worker=dofile(patch_dir.."/mangapill/worker.lua")({},root)
    local received={}
    local doneFn=ffiutil.isSubProcessDone
    ffiutil.isSubProcessDone=function() return #stream==0 end
    local sizeFn=ffiutil.getNonBlockingReadSize
    ffiutil.getNonBlockingReadSize=function() return math.min(#stream,1) end
    worker.submit("book:preview",function(report)
        for i=1,4 do report(i,4) end
        return {pages=4}
    end,function(result) assert(result.pages==4) end,nil,false,600,
        function(n) received[#received+1]=n end)
    drain()
    assert(table.concat(received,",")=="0,25,50,75,100" and openPipes==0)
    ffiutil.isSubProcessDone,ffiutil.getNonBlockingReadSize=doneFn,sizeFn
    do
        local order={}
        local function submit(key)
            worker.submit(key,function()
                order[#order+1]=key
                return {}
            end,function(_,_,low) assert((not low)==(key=="series:10")) end,nil,true)
        end
        submit("cover:1"); submit("cover:2"); submit("series:10")
        worker.promote("series:10")
        drain()
        assert(table.concat(order,",")=="cover:1,series:10,cover:2")
    end
    dofile("tests/page_session.lua")
    local offlineStart=calls
    local localOnly={mp={id="888",title="Offline"},drill={saved=true}}
    drawCover("folder_stack",{folder=localOnly})
    drain()
    assert(drawCover("folder_stack",{folder=localOnly})=="?" and calls==offlineStart)
    local startCalls=calls
    assert(drawCover("folder_stack",{folder=results[1]})=="…")
    assert(drawCover("folder_stack",{folder=results[1]})=="…")
    assert(calls==startCalls and #later==1)
    -- A foreground download action can join the background chapter lookup.
    table.remove(later,1)()
    spec.folder_info(results[1]);click(2);drain()
    assert(dialog.buttons[1][1].text=="Next 5 unread" and calls==startCalls+1)
    assert(drawCover("folder_stack",{folder=results[1]})=="1")
    assert(drawCover("folder_stack",{folder={title="Ordinary books"}})==nil)
    assert(drawCover("spine_widget",{book={series_num=99}})==nil)
    local rows=fetch({},results[1].drill)
    assert(rows[1].series_index==2.5 and #rows==1)
    assert(drawCover("spine_widget",{book=rows[1]})=="2.5")
    assert(spec.detail(rows[1],ctx).open_text=="Read now")
    spec.folder_info(results[1]); click(1)
    assert(#fetch({list="following"})==1)
    updates=true
    spec.refresh({list="updates"},nil,function() end); drain()
    local updated = fetch({list="updates"})[1]
    assert(updated.new_chapters==1 and updated.book_count==2 and #updated.books==2)
    assert(drawCover("series_box_widget",{book=updated,shape={w=100,h=150}})=="2")
    spec.folder_info(results[1])
    assert(#dialog.buttons==3 and dialog.buttons[1][1].text=="Unfollow")
    assert(dialog.buttons[2][1].text=="Download" and dialog.buttons[3][1].text=="Delete options")
    local detail=spec.detail(rows[1],ctx)
    assert(#detail.actions==3 and detail.actions[1].text=="Series options")
    assert(detail.actions[2].text=="Download this chapter")
    assert(detail.actions[3].text=="More Download options")
    assert(#fetch({list="updates"})==1)
    bad=true
    assert(spec.open(rows[1],ctx)); click(1); drain()
    assert(not opened and dialog.text:find("Unsupported image response"),dialog.text)
    bad=false
    assert(spec.open(rows[1],ctx)); click(1)
    assert(dialog._added_widgets[1].percentage==0 and dialog.buttons[1][1].text=="Continue in background")
    drain()
    assert(openPipes==0 and #painted>0 and painted[#painted]==0.99)
    assert(opened and attributes(opened),dialog.text)
    assert(spec.local_detail({filepath=opened},ctx).actions[2].id=="keep")
    local before=calls
    spec.open(rows[1],ctx); click(2); drain()
    assert(not attributes(opened) and calls==before)
    local saved = fetch({list="saved"})
    assert(#saved==1)
    local offline=fetch({list="saved"},saved[1].drill)
    assert(#offline==1 and spec.open(offline[1],ctx)==offline[1].filepath)
    assert(drawCover("folder_stack",{folder=saved[1]})=="2")
    assert(drawCover("spine_widget",{book={filepath=offline[1].filepath}})=="2.5")
    assert(drawCover("series_stack",{series={series_name="A & B",books=offline}})=="2")
    assert(calls==before)
    local p = dofile(patch_dir.."/mangapill/parser.lua")
    assert(not p.image("https://other.example/a.png"))
    assert(not pcall(p.pages,'<img class="js-page" data-src="'..cdn..'x" alt="Page 2">'))
    local cache = root.."/cache/bookshelf-mangapill"
    local store = dofile(patch_dir.."/mangapill/store.lua")(cache)
    assert(store.follows["10"] and store.find("10-123").keep)
    -- Recover by ID if a restart lost the index write after a rename.
    local savedEntry = store.files["10-123"]
    store.files["10-123"] = nil
    local recovered = store.locate(savedEntry.manga,savedEntry.chapter)
    assert(recovered.recovered and recovered.keep and recovered.path==savedEntry.path)
    store.files["10-123"] = savedEntry
    -- KOReader completion sidecar, including an explicit reset to unread.
    L.docsettings.findSidecarFile=function() return "test.lua" end
    local status, pct = "reading", 0.98
    L.docsettings.openSettingsFile=function()
        return {readSetting=function(_,name)
            if name=="summary" then return {status=status} end
            if name=="percent_finished" then return pct end
        end}
    end
    assert(not store.read("10-123"))
    pct=0.99
    assert(store.read("10-123"))
    status="new"
    assert(not store.read("10-123"))
    L.docsettings.findSidecarFile=function() end
    store.limit=1
    local function tracked(key)
        local c = {key=key}
        local dest=store.destination({},c,false)
        write(dest,"mock")
        store.keep({},c,dest,false)
        return dest
    end
    local active,old,edited=tracked("99-4"),tracked("99-5"),tracked("99-6")
    write(edited,"manually edited")
    store.trim(active)
    assert(attributes(active) and not attributes(old) and attributes(edited))
    -- Finish chapter 3 in the temporary cache, then evict it. The read
    -- baseline survives eviction and is independent of the update count.
    local m = results[1].mp
    local function upload(id,n)
        return '<a href="/chapters/10-'..id..'/test-chapter-'..n..'">Chapter '..n..'</a>'
    end
    extra=upload(11,11)..upload(10,10)..upload(9,9)..upload(88,8)..upload(8,8)..upload(7,7)
        ..upload(6,6)..upload(5,5)..upload(45,4.5)..upload(44,4)..upload(4,4)
    spec.refresh({},results[1].drill,function() end); drain()
    local chapters=fetch({},results[1].drill)
    local function findChapter(key)
        for _,row in ipairs(spec.fetch({},results[1].drill,0,30)) do
            if row.mp_chapter.key==key then return row end
        end
        error(key)
    end
    local network=L["ui/network/manager"]
    local connectedChecks,previousScans=0,scans
    network.runWhenConnected=function(_,fn) connectedChecks=connectedChecks+1; fn() end
    spec.open(findChapter("10-456"),ctx); click(1); drain()
    assert(scans==previousScans+1 and connectedChecks==1)
    local beforeReopen=calls
    spec.open(findChapter("10-456"),ctx); click(1); drain()
    assert(scans==previousScans+2 and calls==beforeReopen and connectedChecks==1)
    -- Files can appear while waiting for Wi-Fi. Discard the old scan.
    do
        local resume
        network.runWhenConnected=function(_,fn) resume=fn end
        local key="10-789"
        local arrived=root.."/MangaPill/Already here [10-789].cbz"
        spec.open({mp=m,mp_chapter={key=key,label="Special"}},ctx); click(1)
        assert(resume)
        write(arrived,"already saved")
        local previous=opened
        resume(); drain()
        assert(opened==arrived and calls==beforeReopen)
        opened=previous
        assert(os.remove(arrived))
    end
    network.runWhenConnected=nil
    bs.ui.document={file=opened}
    bs.ui.doc_settings={readSetting=function(_,k) if k=="summary" then return {status="complete"} end end}
    bs.ui.mangapill_events:onCloseDocument()
    bs.ui.document=nil
    assert(os.remove(opened))
    assert(drawCover("folder_stack",{folder=results[1]})=="11")
    assert(drawCover("spine_widget",{book=findChapter("10-45")})=="4.5")
    local c4=findChapter("10-4")
    spec.open(c4,ctx); click(1); drain()
    local cached=opened
    local function batch()
        spec.folder_info(results[1])
        click(2)
    end
    local function range(value)
        batch(); click(5); input=value; dialog.buttons[1][2].callback()
    end
    local function confirm()
        assert(dialog.ok_callback,dialog.text)
        dialog.ok_callback()
    end
    -- Fractional endpoints, custom amount and the preset menus.
    range("4-4.5"); assert(dialog.text:find("Keep 2 chapters",1,true),dialog.text)
    range("9-4"); assert(dialog.text:find("Enter a range"),dialog.text)
    batch(); click(4); input="2"; dialog.buttons[1][2].callback()
    assert(dialog.text:find("Keep 2 chapters",1,true),dialog.text)
    batch(); click(2); assert(dialog.text:find("Keep 9 chapters",1,true),dialog.text)
    batch(); click(3); assert(dialog.text:find("Keep 9 chapters",1,true),dialog.text)
    -- KOReader 2026.07 and earlier return only total and free bytes.
    local total=4096*1024*1024
    local function twoValues(dir)
        assert(dir==root.."/MangaPill",dir)
        return total,space
    end
    ffiutil.df=twoValues
    local beforeBatch=imageCalls
    batch(); click(1); assert(dialog.text:find("4 to fetch",1,true),dialog.text); confirm()
    drain()
    assert(not attributes(cached) and imageCalls==beforeBatch+4,dialog.text)
    assert(not issued["10-44"] and issued["10-4"]==1 and issued["10-456"]==1)
    assert(issued["10-45"]==1 and issued["10-7"]==1 and not issued["10-8"])
    -- A separate upload of a saved chapter needs explicit confirmation.
    spec.open(findChapter("10-44"),ctx); click(2); drain()
    assert(dialog.ok_text=="Download another edition" and not issued["10-44"])
    -- A single download is already in flight when the overlapping batch starts.
    range("7-8")
    local startBatch=dialog.ok_callback
    spec.open(findChapter("10-8"),ctx); click(2)
    startBatch(); drain()
    assert(issued["10-7"]==1 and issued["10-8"]==1 and not issued["10-88"])
    -- Pause after one complete chapter. Simulate a full restart with a new store.
    batch(); click(6); confirm()
    assert(dialog._added_widgets[1].percentage==0)
    click(1) -- Hide the live bar. The batch continues in the background.
    while not attributes(root.."/MangaPill/A & B - Chapter 9 [10-9].cbz") do
        assert(#later>0,dialog.text); table.remove(later,1)()
    end
    batch(); assert(dialog._added_widgets[1].percentage==1/3,dialog.title)
    assert(dialog._added_widgets[2][1].text:find("2 / 3",1,true))
    click(2);drain()
    assert(issued["10-9"]==1 and not issued["10-10"])
    bs.ui.mangapill_events=nil
    resetHome()
    dofile(patch_dir.."/2-bookshelf-mangapill.lua"); hook()
    local function expectPause(probe,reason)
        ffiutil.df=probe
        batch(); click(1); drain()
        assert(dialog.text:find(reason,1,true),dialog.text)
        assert(not issued["10-10"] and issued["10-9"]==1)
        assert(attributes(root.."/bookshelf-mangapill.json.queue"))
    end
    space=1024
    expectPause(twoValues,"Low storage")
    space=999*1024*1024
    -- Never substitute free for a low or zero user-available count.
    expectPause(function() return total,space,0 end,"Low storage")
    expectPause(function() return total,space,101*1024*1024 end,"Low storage")
    expectPause(function() return nil,"statvfs unavailable" end,"statvfs unavailable")
    assert(dialog.text:find(root.."/MangaPill",1,true))
    expectPause(function() error("query failed") end,"query failed")
    expectPause(function() return 0,0 end,"Invalid free-space report")
    expectPause(function() return total,space,"bad" end,"Invalid free-space report")
    -- The first page no longer fits after the metadata was written.
    local probes=0
    ffiutil.df=function()
        probes=probes+1
        if probes==3 then return total,space,101*1024*1024+1 end
        return total,space,space-1024
    end
    batch(); click(1); drain()
    assert(probes==3 and dialog.text:find("Low storage",1,true),dialog.text)
    local interrupted=root.."/MangaPill/A & B - Chapter 10 [10-10].cbz"
    assert(not attributes(interrupted) and not attributes(interrupted..".part"))
    assert(attributes(root.."/bookshelf-mangapill.json.queue"))
    assert(issued["10-9"]==1 and issued["10-10"]==1 and not issued["10-11"])
    ffiutil.df=function() return total,space,space-1024 end
    batch(); click(1); drain()
    assert(issued["10-9"]==1 and issued["10-10"]==2 and issued["10-11"]==1)
    batch(); click(6)
    assert(dialog.text:find("No new chapters",1,true),dialog.text)
    -- Cancel an active transfer. Only its unfinished stage may be removed.
    batch(); click(7); confirm(); batch(); click(3); drain()
    assert(not attributes(root.."/bookshelf-mangapill.json.queue"))
    batch(); click(7); confirm(); drain()
    local done=imageCalls
    batch(); click(7); assert(dialog.text:find("No new chapters",1,true),dialog.text)
    assert(imageCalls==done and issued["10-4"]==1 and not issued["10-44"])
    function storageTests()
        local home=L["lib/bookshelf_widget"]
        local function tap(label)
            for i,row in ipairs(dialog.buttons or {}) do
                if row[1].text:find(label,1,true) then click(i); return end
            end
            error("Missing "..label.." in "..tostring(dialog.title or dialog.text))
        end
        local function manage()
            spec.folder_info(results[1],ctx)
            tap("Delete options")
        end
        local function chapterFile(id)
            return findChapter("10-"..id).filepath
        end
        local c3,c4,c45,c9=chapterFile(456),chapterFile(4),chapterFile(45),chapterFile(9)
        local unrelated=root.."/MangaPill/Unknown [10-999].cbz"
        write(unrelated,"Untracked")
        assert(home:_openGroupMenu({books={{filepath=unrelated}}},"series")=="original")
        assert(home:_openGroupMenu({books={{filepath=c4}},source_nav=true},"series")=="original")
        home:_openGroupMenu({books={{filepath=c3},{filepath=c4}},series_name="A & B"},"series")
        assert(#dialog.buttons==3 and dialog.buttons[1][1].text=="Download")
        assert(dialog.buttons[2][1].text=="Delete options")
        tap("Delete options")
        assert(dialog.title:find("MangaPill",1,true) and dialog.title:find("1 read",1,true),dialog.title)
        tap("Keep latest 10")
        assert(dialog.text:find("delete 1 file",1,true) and attributes(chapterFile(123)),dialog.text)
        -- If a newer file becomes protected, the keep-10 rule is rechecked.
        L["apps/reader/readerui"].instance={document={file=c4}}
        confirm()
        assert(dialog.text:find("Skipped 1",1,true) and attributes(chapterFile(123)))
        L["apps/reader/readerui"].instance=nil
        -- Dismiss the next confirmation without approving anything.
        manage(); tap("Delete read"); assert(dialog.ok_callback)
        manage(); tap("Delete all downloads")
        assert(dialog.text:find("delete 11 files",1,true),dialog.text)
        assert(attributes(c3) and attributes(c45))
        local queueFile=root.."/bookshelf-mangapill.json.queue"
        write(queueFile,encode({manga=m,items={}}))
        confirm()
        assert(dialog.text:find("pending batch",1,true) and attributes(c3),dialog.text)
        assert(os.remove(queueFile))
        local metadata=c3..".progress"
        write(metadata,"keep my bookmarks")
        manage(); tap("Delete read"); confirm(); drain()
        assert(not attributes(c3) and attributes(c4) and read(metadata)=="keep my bookmarks")
        local check=dofile(patch_dir.."/mangapill/store.lua")(cache)
        assert(check.follows["10"] and check.read("10-456") and not check.files["10-456"])
        batch();click(6);assert(dialog.text:find("No new",1,true),dialog.text)
        manage();tap("Delete chapter range");input="4.5-4.5";dialog.buttons[1][2].callback()
        assert(dialog.text:find("4.5",1,true));confirm();drain()
        assert(not attributes(c45) and attributes(c4))
        manage();tap("Select files");click(1);tap("Next page");click(1);tap("Review selection (2)")
        assert(dialog.text:find("delete 2 files",1,true),dialog.text)
        local picked1,picked2=chapterFile(123),chapterFile(8)
        assert(attributes(picked1) and attributes(picked2))
        confirm();drain()
        assert(not attributes(picked1) and not attributes(picked2) and attributes(c4))
        -- A concurrent edit after a single-file preview must not be touched.
        local fileCard=home:_sourceFileDetail({filepath=c9})
        assert(fileCard.actions[2].id=="manage_downloads")
        fileCard.actions[2].callback(); tap("Delete this file")
        write(c9,"user replacement")
        confirm();drain()
        assert(read(c9)=="user replacement" and dialog.text:find("Skipped 1",1,true),dialog.text)
        spec.open(findChapter("10-45"),ctx);click(1);drain()
        local temp=opened
        assert(attributes(temp))
        manage();tap("Clear temporary");confirm();drain()
        assert(not attributes(temp) and attributes(c4))
        manage();tap("Delete all downloads")
        L["apps/reader/readerui"].instance={document={file=c4}}
        confirm();drain()
        assert(attributes(c4) and attributes(c9) and attributes(unrelated))
        assert(not attributes(root.."/MangaPill/A & B - Chapter 11 [10-11].cbz"))
        L["apps/reader/readerui"].instance=nil
        -- Same title, three owners. Old Rakuyomi data works without a plugin.
        local dir=root.."/rakuyomi/downloads"
        mkdirs(dir)
        local rak=dir.."/abc.cbz"
        local side=dir.."/custom_metadata.lua"
        local raw='-- Generated by rakuyomi-link v1\nreturn { doc_props = {}, custom_props = {\n'
            ..'    title = "Ch. 4",\n    series = "A & B",\n    series_index = "4",\n} }\n'
        L["ffi/sha2"]={sha256=function(s) return s==raw and "ok" or "invalid" end}
        write(rak,"old");write(side,raw)
        local ledger=root.."/rakuyomi-link.json"
        write(ledger,encode({version=1,entries={[rak]={target=side,digest="ok"}}}))
        local md=root.."/MangaDex"
        mkdirs(md)
        local vol,one=md.."/v1.cbz",md.."/ch.cbz"
        write(vol,"volume");write(one,"chapter")
        local v={path=vol,manga_id="md",volume=1,chapters={{id="inside"}}}
        local c={path=one,manga_id="md",chapter=4}
        local forgotten={}
        local outside=root.."/Elsewhere.cbz"
        write(outside,"unrelated")
        local foreign={path=outside,manga_id="md",chapter=6}
        L["lib/bookshelf_mangadex_store"]={
            downloadByPath=function(p) if p==one then return "c",c elseif p==outside then return "x",foreign end end,
            volumeByPath=function(p) if p==vol then return "v",v end end,
            downloadDir=function() return md end,dl_manga={md={title="A & B"}},
            downloadedManga=function() return {{manga={id="md"},chapters={c,foreign},volumes={v}}} end,
            finishedHere=function() return false end,
            forgetIfGone=function(p) assert(not attributes(p));forgotten[p]=true end,
        }
        home:_openGroupMenu({books={{filepath=c4},{filepath=rak},{filepath=one}}},"series")
        assert(#dialog.buttons==5)
        tap("Rakuyomi");tap("Delete all downloads");write(side,"edited")
        confirm();assert(attributes(rak))
        write(side,raw)
        home._expandSourceNav=function(_,rec) nav=rec.drill end
        nav=nil
        home:_openGroupMenu({books={{filepath=rak}}},"series")
        tap("Find on MangaPill")
        assert(nav.query=="A & B" and attributes(rak))
        home:_sourceFileDetail({filepath=rak}).actions[1].callback()
        tap("Delete this file");confirm()
        assert(not attributes(rak) and attributes(c4) and attributes(one) and read(side)==raw)
        home:_openGroupMenu({source_nav=true,md_manga="md",downloaded=true,title="A & B"})
        tap("Delete options")
        tap("Delete chapter range");input="1-9";dialog.buttons[1][2].callback()
        confirm()
        assert(forgotten[one] and not attributes(one) and attributes(vol))
        home:_sourceFileDetail({filepath=vol}).actions[1].callback()
        tap("Delete all downloads");assert(dialog.text:find("WHOLE volumes",1,true))
        confirm();drain()
        assert(forgotten[vol] and not attributes(vol) and attributes(c4) and attributes(unrelated) and attributes(outside))
        bs.ui.mangapill_events:onExit()
    end
    function readerTests()
        -- Fresh patch session and data directory, reusing the network,
        -- archive and asynchronous KOReader fixtures above.
        resetHome()
        extra=upload(5,5)..upload(45,4.5)..upload(44,4)..upload(4,4)
        updates=true
        issued={}
        dofile(patch_dir.."/2-bookshelf-mangapill.lua")
        dofile("tests/reader.lua")({
            bs=bs, register=hook, drain=drain, click=click, issued=issued,
            tick=function() table.remove(later,1)() end,
            dialog=function() return dialog end, calls=function() return calls end,
            bad=function(flag) bad=flag end,
            spec=function() return spec end,
            chapters=function() return fetch({},results[1].drill) end,
            more=function() extra=upload(6,6)..extra end,
        })
    end
    """)
    files = list((Path(tmp) / "MangaPill").glob("*.cbz"))
    with ZipFile(Path(tmp) / "session.cbz") as archive:
        assert archive.testzip() is None
        assert len(archive.namelist()) == 21
        for i in range(1, 21):
            assert archive.read(f"{i:04}.webp") == f"RIFF1234WEBPpage{i}".encode()
    assert len(files) == 11 and not list(Path(tmp).rglob("*.part"))
    with ZipFile(next(p for p in files if "[10-123]" in p.name)) as archive:
        assert archive.testzip() is None
        assert archive.read("0001.webp") == b"RIFF1234WEBPfixture"
        assert b"<Series>A &amp; B</Series>" in archive.read("ComicInfo.xml")
        assert b"<Number>2.5</Number>" in archive.read("ComicInfo.xml")
    env.storageTests()
    env.root = (Path(tmp) / "reader").resolve().as_posix()
    env.readerTests()
    assert not list(Path(tmp).rglob("*.part"))
    print("PASS", lua.eval("jit.version"), "registration, search, updates, CBZ, offline, cache safety, batches, resume, deduplication, storage, cover badges and download progress")
