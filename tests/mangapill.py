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


def read(path):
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
            i = i + 1; assert(i<100, "Queue never drained")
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
        isWidgetShown=function() return true end, show=function(_,d) dialog=d end,
        close=function(_,d) if d.onCloseWidget then d:onCloseWidget() end end}
    local widget = {new=function(_,t) return t end}
    L["ui/widget/container/inputcontainer"]=widget
    L["ui/widget/infomessage"], L["ui/widget/buttondialog"] = widget, widget
    L["apps/reader/readerui"] = {}
    L["ui/network/manager"] = {isConnected=function() return true end,
        runWhenOnline=function(_,fn) fn() end}
    G_reader_settings = { readSetting=function() return root end }
    L["libs/libkoreader-lfs"] = {attributes=attributes}
    L.util = {readFromFile=read,writeToFile=function(data,path) return write(path,data) end,
        makePath=mkdirs,urlEncode=escape,
        htmlEntitiesToUtf8=unescape,getSafeFilename=function(t) return t end}
    L.rapidjson = {encode=encode,decode=decode}
    L["ffi/util"] = {runInSubProcess=function(fn) fn(42); return 42 end,
        isSubProcessDone=function() return true end}
    L.socketutil = {set_timeout=function() end,reset_timeout=function() end}
    L.docsettings = {updateLocation=function(old,new) assert(attributes(new) and not attributes(old)) end}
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
    L["socket.http"] = {request=function(r)
        assert(r.redirect==false)
        calls = calls+1
        local data
        if r.url=="https://mangapill.com/chapters" then
            data='<a href="'..ch..'">'..cover..'</a><a href="'..ch..'">#2.5</a>'..list
        elseif r.url:find("search?q=A%20B",1,true) then
            data='<a href="'..path..'">'..cover..'</a>'..list..'<a href="/search?q=A&amp;page=2">Next</a>'
        elseif r.url=="https://mangapill.com"..path then
            data=(updates and '<a href="/chapters/10-456/test-chapter-3">Chapter 3</a>' or "")..chapter
        elseif r.url=="https://mangapill.com"..ch then
            data='<img class="js-page" data-src="'..cdn..'page.jpg" alt="Page 1">'
        elseif r.url:find(cdn,1,true)==1 then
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
    local rows=fetch({},results[1].drill)
    assert(rows[1].series_index==2.5 and #rows==1)
    assert(spec.detail(rows[1],ctx).open_text=="Read now")
    spec.folder_info(results[1]); click(1)
    assert(#fetch({list="following"})==1)
    updates=true
    spec.refresh({list="updates"},nil,function() end); drain()
    local updated = fetch({list="updates"})[1]
    assert(updated.new_chapters==1 and updated.book_count==2 and #updated.books==2)
    spec.folder_info(results[1]); click(2)
    assert(#fetch({list="updates"})==0)
    bad=true
    assert(spec.open(rows[1],ctx)); click(1); drain()
    assert(not opened and dialog.text:find("Unsupported image response"),dialog.text)
    bad=false
    assert(spec.open(rows[1],ctx)); click(1); drain()
    assert(opened and attributes(opened),dialog.text)
    assert(spec.local_detail({filepath=opened},ctx).actions[2].id=="keep")
    local before=calls
    spec.open(rows[1],ctx); click(2); drain()
    assert(not attributes(opened) and calls==before)
    local saved = fetch({list="saved"})
    assert(#saved==1)
    local offline=fetch({list="saved"},saved[1].drill)
    assert(#offline==1 and spec.open(offline[1],ctx)==offline[1].filepath)
    assert(calls==before)
    local p = dofile(patch_dir.."/mangapill/parser.lua")
    assert(not p.image("https://other.example/a.png"))
    assert(not pcall(p.pages,'<img class="js-page" data-src="'..cdn..'x" alt="Page 2">'))
    local cache = root.."/cache/bookshelf-mangapill"
    local store = dofile(patch_dir.."/mangapill/store.lua")(cache)
    assert(store.follows["10"] and store.find("10-123").keep)
    store.limit=1
    local function tracked(key)
        local c = {key=key}
        local dest=store.destination({},c,false)
        write(dest,"mock")
        store.keep({},c,dest,false)
        return dest
    end
    local active,old,edited=tracked("10-4"),tracked("10-5"),tracked("10-6")
    write(edited,"manually edited")
    store.trim(active)
    assert(attributes(active) and not attributes(old) and attributes(edited))
    bs.ui.mangapill_events:onExit()
    """)
    files = list((Path(tmp) / "MangaPill").glob("*.cbz"))
    assert len(files) == 1 and not list(Path(tmp).rglob("*.part"))
    with ZipFile(files[0]) as archive:
        assert archive.testzip() is None
        assert archive.read("0001.webp") == b"RIFF1234WEBPfixture"
        assert b"<Series>A &amp; B</Series>" in archive.read("ComicInfo.xml")
        assert b"<Number>2.5</Number>" in archive.read("ComicInfo.xml")
    print("PASS", lua.eval("jit.version"), "registration, search, updates, CBZ, offline, cache safety")
