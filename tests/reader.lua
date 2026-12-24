return function(t)
    local L = package.loaded
    local Reader = L["apps/reader/readerui"]
    local UI, network = L["ui/uimanager"], L["ui/network/manager"]
    local register = t.bs.ui.registerModule
    local visible, connected, switched, marks = nil, true, nil, 0
    local show, close = UI.show, UI.close
    function UI:show(widget) visible=widget; show(self,widget) end
    function UI:close(widget)
        close(self,widget)
        if visible==widget then visible=Reader.instance end
    end
    function UI:getTopmostVisibleWidget() return visible end
    function network:isConnected() return connected end
    function G_reader_settings:isTrue(key) return key=="end_document_auto_mark" end
    local function leave(ui)
        ui.mangapill_events:onCloseDocument()
        Reader.instance, ui.document, visible = nil, nil, nil
        if ui.mangapill_events.onSaveSettings then
            ui.doc_settings:saveSetting("percent_finished",1)
            ui.mangapill_events:onSaveSettings()
        end
    end
    local function reader(path,values)
        local settings=values or {}
        local ui={document={file=path}, registerModule=register,
            doc_settings={
                readSetting=function(_,key) return settings[key] end,
                saveSetting=function(_,key,value) settings[key]=value end,
            },
            status={
                onEndOfBook=function() return "native" end,
                markBook=function(_,flag)
                    assert(flag)
                    marks=marks+1
                    settings.summary={status="complete"}
                end,
            },
            onHome=leave,
            switchDocument=function(self,file,seamless)
                assert(attributes(file) and seamless and self==Reader.instance)
                assert(not switched,"double switch")
                switched=file
                leave(self)
            end,
        }
        t.bs.ui=ui
        switched=nil
        t.register()
        local listener=ui.mangapill_events
        if listener.onReaderReady then listener:onReaderReady() end
        Reader.instance,visible=ui,ui
        return ui
    end
    local function menu(ui)
        assert(ui.status:onEndOfBook()==true)
        assert(visible.title:find("End of chapter",1,true))
        local buttons={}
        for i,row in ipairs(visible.buttons) do
            assert(not row[1].text:find("Book status") and not row[1].text:find("Open next file"))
            buttons[i]=row[1].text
        end
        return table.concat(buttons," / ")
    end
    local function tap(prefix)
        for i,row in ipairs(visible.buttons) do
            if row[1].text:sub(1,#prefix)==prefix then t.click(i); return end
        end
        error("Missing "..prefix)
    end
    local function temp(id) return root.."/cache/bookshelf-mangapill/read-10-"..id..".cbz" end
    local data={zoom_mode="pagewidth", kopt_page_scroll=1}
    local other=reader(root.."/other/read-10-123.CBZ",data)
    assert(data.zoom_mode=="page" and data.normal_zoom_mode=="page")
    assert(data.kopt_zoom_mode_genus==4 and data.kopt_zoom_mode_type==2 and data.kopt_page_scroll==0)
    assert(other.status:onEndOfBook()=="native")
    leave(other)
    data.zoom_mode,data.kopt_page_scroll="pageheight",1
    other=reader(root.."/other/read-10-123.CBZ",data)
    assert(data.zoom_mode=="pageheight" and data.kopt_page_scroll==1)
    leave(other)
    local pdf={}
    other=reader(root.."/book.pdf",pdf)
    assert(not next(pdf) and other.status:onEndOfBook()=="native")
    leave(other)

    local rows=t.chapters()
    local spec=t.spec()
    local first
    spec.open(rows[#rows],{widget={},open=function(file) first=file end})
    t.click(1); t.drain()
    assert(first==temp(123) and not t.issued["10-456"])
    -- No work after a quick exit, and no Wi-Fi wake while offline.
    local ui=reader(first)
    leave(ui); t.drain()
    connected=false
    ui=reader(first); t.drain()
    assert(not t.issued["10-456"] and not menu(ui):find("Previous chapter",1,true))
    tap("Next chapter"); t.drain()
    assert(t.dialog().text:find("Wi-Fi",1,true) and not switched)
    leave(ui)
    connected=true
    -- A failed speculative load is silent. Explicit Next retries it.
    t.bad(true)
    ui=reader(first)
    visible={name="notification"}; t.drain()
    assert(not t.issued["10-456"])
    visible=ui
    ui.mangapill_events:onPageUpdate(2)
    t.drain()
    assert(visible==ui and not attributes(temp(456)) and t.issued["10-456"]==1)
    t.bad(false)
    menu(ui); tap("Next chapter")
    assert(not switched and visible.title:find("Opening",1,true))
    t.drain()
    assert(switched==temp(456) and t.issued["10-456"]==2)
    local cache=root.."/cache/bookshelf-mangapill"
    local function persisted() return dofile(patch_dir.."/mangapill/store.lua")(cache) end
    assert(persisted().read("10-123"))

    -- Turn past the last page while the next chapter is still in flight.
    ui=reader(switched); t.tick()
    assert(t.issued["10-44"]==1 and not t.issued["10-4"])
    local labels=menu(ui)
    assert(labels:find("Previous chapter",1,true) and labels:find("2.5",1,true))
    tap("Next chapter")
    assert(not switched and visible.title:find("Opening",1,true))
    t.drain()
    assert(switched==temp(44) and t.issued["10-44"]==1 and not t.issued["10-45"])
    -- Only one chapter ahead. Turning back and forward is entirely local.
    ui=reader(switched); t.drain()
    assert(visible==ui and attributes(temp(45)) and not t.issued["10-5"])
    local before=t.calls()
    assert(menu(ui):find("4.5",1,true))
    tap("Previous chapter"); t.drain()
    assert(switched==temp(456))
    ui=reader(switched); t.drain()
    menu(ui); tap("Next chapter"); t.drain()
    assert(switched==temp(44))
    ui=reader(switched); t.drain()
    menu(ui); tap("Next chapter"); t.drain()
    assert(switched==temp(45) and t.calls()==before)
    -- Dismissing the modal must never switch later behind the user's back.
    ui=reader(switched); t.tick()
    menu(ui); tap("Next chapter"); tap("Stay here"); t.drain()
    assert(not switched and attributes(temp(5)) and visible==ui)
    menu(ui); tap("Next chapter"); t.drain()
    assert(switched==temp(5))
    ui=reader(switched); t.drain()
    assert(not menu(ui):find("Next chapter",1,true))
    t.more(); tap("Refresh chapter list"); t.drain()
    assert(visible.buttons[1][1].text:find("Next chapter",1,true))
    tap("Next chapter")
    leave(ui); t.drain()
    assert(not switched and not attributes(temp(6)))
    -- A subsequent open must not inherit a closed reader's waiter.
    ui=reader(temp(5)); t.tick()
    leave(ui); t.drain()
    assert(not switched and not attributes(temp(6)))
    spec.open(rows[1],{widget={}}); t.click(2); t.drain()
    local saved=t.chapters()[2].filepath
    assert(saved:find("/MangaPill/",1,true))
    local calls=t.calls()
    ui=reader(saved); t.drain()
    assert(t.calls()==calls and not attributes(temp(6)))
    menu(ui); tap("Close chapter"); t.drain()
    assert(not Reader.instance and marks>0)
    -- A saved chapter reached from an online session keeps that session
    -- going, even though opening the same saved file directly stays local.
    ui=reader(temp(45)); t.drain()
    menu(ui); tap("Next chapter"); t.drain()
    assert(switched==saved and t.calls()==calls)
    ui=reader(switched); t.drain()
    assert(attributes(temp(6)) and t.calls()==calls+2)
    leave(ui)
    -- Keep both the open and incoming chapters, then enforce the cache
    -- budget once there is only one protected file.
    local store=persisted()
    store.limit=attributes(temp(6),"size")
    Reader.instance={document={file=temp(45)}}
    store.trim(temp(6))
    assert(store.overLimit and attributes(temp(6)) and attributes(temp(45)))
    Reader.instance=nil
    store.trim(temp(6))
    assert(not store.overLimit and not attributes(temp(45)) and attributes(temp(6)) and attributes(saved))
    print("PASS CBZ defaults, reader lifecycle, chapter navigation, one ahead, reuse, retry and cancellation")
end
