return function(L, menu, notice, changed, input)
    local UI=require("ui/uimanager")
    local M={}
    local function size(bytes)
        if bytes<1024 then return bytes.." B" end
        if bytes<1048576 then return string.format("%.1f KiB",bytes/1024) end
        return string.format("%.1f MiB",bytes/1048576)
    end
    local function files(n)
        return n==1 and "1 file" or (n.." files")
    end
    local function stats(list)
        local bytes,read,volumes,temp=0,0,0,0
        for _,e in ipairs(list) do
            bytes=bytes+e.size
            if e.read then read=read+1 end
            if e.volume then volumes=volumes+1 end
            if e.temporary then temp=temp+1 end
        end
        return size(bytes),read,volumes,temp
    end
    local function attempt(fn)
        local ok,why=pcall(fn)
        if not ok then notice(tostring(why)) end
    end
    local function confirm(ref,list,selection,widget,keepLatest)
        if #list==0 then notice("No matching downloads."); return end
        local amount,read,volumes,temp=stats(list)
        local text=ref.source.." · "..ref.title.."\n"..selection
            ..string.format("\nPermanently delete %s (%s)?\n%d read · %d unread",files(#list),amount,read,#list-read)
        if #list==1 then text=text.."\n"..list[1].label end
        if volumes>0 then text=text.."\nIncludes "..volumes.." WHOLE volumes." end
        if temp>0 then text=text.."\nIncludes "..temp.." temporary copies." end
        text=text.."\nReading metadata and follows will stay."
        local used=false
        UI:show(require("ui/widget/confirmbox"):new{
            text=text,ok_text="Delete",cancel_text="Cancel",
            ok_callback=function()
                if used then return end
                used=true
                attempt(function()
                    local removed={}
                    local n,bytes,warnings=L.remove(ref,list,function(path)
                        removed[path]=true
                        pcall(function() require("lib/bookshelf_book_repository").invalidateProgressCache(path) end)
                        if widget and widget._scrubFromDrilldown then
                            pcall(widget._scrubFromDrilldown,widget,path)
                        end
                    end,keepLatest)
                    if n>0 then
                        pcall(function() require("readhistory"):removeItems(removed) end)
                        pcall(function() require("lib/bookshelf_book_repository").invalidateWalkCache() end)
                        if ref.source=="MangaDex" then
                            pcall(function() require("lib/bookshelf_mangadex_source").changed() end)
                        end
                        changed()
                        if widget and widget._rebuild and UI:isWidgetShown(widget) then
                            pcall(widget._rebuild,widget)
                        end
                    end
                    local result=string.format("Deleted %s (%s).",files(n),size(bytes))
                    if n<#list then result=result.."\nSkipped "..(#list-n).." changed, protected or unavailable files." end
                    if warnings>0 then result=result.."\nCould not update the index. Refresh the shelf." end
                    notice(result)
                end)
            end,
        })
    end

    local function show(ref,widget,focus)
        local items,protected=L.list(ref)
        if #items==0 then
            notice(protected>0 and "No removable files. Close open chapters and check for changed files."
                or "No downloads for this series.")
            return
        end
        local amount,read,volumes,temp=stats(items)
        local title=ref.source.." · "..ref.title.."\n"..amount.." · "..read.." read · "..(#items-read).." unread"
        if protected>0 then title=title.." · "..protected.." protected" end
        if temp>0 then title=title.."\nIncludes "..temp.." temporary copies" end
        local function review(label,filter,keepLatest)
            local chosen={}
            for _,e in ipairs(items) do if filter(e) then chosen[#chosen+1]=e end end
            confirm(ref,chosen,label,widget,keepLatest)
        end
        local choices={}
        local function add(label,fn) choices[#choices+1]={label,fn} end
        if focus then
            add("Delete this file…",function()
                review("This file",function(e) return e.path==focus end)
            end)
        end
        add("Delete read chapters…",function()
            review("Finished files",function(e) return e.read end)
        end)
        add("Delete chapter range…",function()
            input("Chapter range (individual chapters only)","Example: 10-25.5",function(value)
                local a,b=value:match("^%s*([%d%.]+)%s*%-%s*([%d%.]+)%s*$")
                a,b=tonumber(a),tonumber(b)
                assert(a and b and a<=b,"Enter a range such as 10-25.5")
                review("Chapters "..a.." to "..b,function(e)
                    return e.number and e.number>=a and e.number<=b
                end)
            end)
        end)
        add("Select files…",function()
            local picked,count={},0
            local function page(first)
                local buttons={}
                for i=first,math.min(first+4,#items) do
                    local e=items[i]
                    local label=(picked[e] and "[x] " or "[ ] ")..e.label
                        ..(e.read and " · read" or "").." · "..size(e.size)
                    buttons[#buttons+1]={label,function()
                        picked[e]=not picked[e]
                        count=count+(picked[e] and 1 or -1)
                        page(first)
                    end}
                end
                if first>1 then buttons[#buttons+1]={"Previous page",function() page(first-5) end} end
                if first+5<=#items then buttons[#buttons+1]={"Next page",function() page(first+5) end} end
                buttons[#buttons+1]={"Review selection ("..count..")",function()
                    review("Selected files",function(e) return picked[e] end)
                end}
                menu(ref.title.." · "..math.ceil(first/5).."/"..math.ceil(#items/5),buttons)
            end
            page(1)
        end)
        if volumes==0 then
            add("Keep latest 10 chapters…",function()
                review("Older saved chapters, including unread ones",L.older(items),true)
            end)
        end
        if temp>0 then
            add("Clear temporary copies…",function()
                review("Temporary copies only",function(e) return e.temporary end)
            end)
        end
        add("Delete all downloads…",function()
            review("All removable files in this series",function() return true end)
        end)
        menu(title,choices)
    end

    function M.open(ref,widget,focus)
        attempt(function() show(ref,widget,focus) end)
    end
    function M.pill(m,ctx,focus)
        M.open({source="MangaPill",id=m.id,title=m.title},ctx and ctx.widget,focus)
    end

    -- Home series stacks do not use the shelf source's folder_info callback.
    -- Leave ordinary stacks and selection mode alone. Preserve the stock menu.
    function M.install(search,download)
        local BW=require("lib/bookshelf_widget")
        if BW._mp_storage_installed then return end
        local original=BW._openGroupMenu
        if type(original)~="function" then return end
        BW._mp_storage_installed=true
        function BW:_openGroupMenu(group,kind)
            local function normal() return original(self,group,kind) end
            if not group or (self._selection and self._selection:isActive()) then return normal() end
            local function searchTitle(title)
                if not search(title,{widget=self}) then notice("Open Search on a MangaPill shelf.") end
            end
            if group.source_nav then
                if not group.md_manga or group.md_volume or not group.downloaded then return normal() end
                local ref={source="MangaDex",id=group.md_manga,title=group.title or group.label}
                if not ref.title then return normal() end
                menu(ref.title,{
                    {"Delete options · MangaDex",function() M.open(ref,self) end},
                    {"Find on MangaPill",function() searchTitle(ref.title) end},
                    {"MangaDex options…",normal},
                })
                return
            end
            if (kind or group.kind)~="series" or not group.books then return normal() end
            local choices,seen,cache={},{},{}
            local other,mp
            for _,book in ipairs(group.books) do
                local ok,ref=pcall(L.identify,type(book)=="table" and book.filepath,cache)
                if ok and ref then
                    local id=ref.source..":"..ref.id
                    if not seen[id] then
                        seen[id]=true
                        choices[#choices+1]={"Delete options · "..ref.source,function() M.open(ref,self) end}
                        if ref.manga then mp=ref.manga else other=ref.title end
                    end
                end
            end
            if #choices==0 then return normal() end
            if mp and #choices==1 then
                choices[1][1]="Delete options"
                table.insert(choices,1,{"Download",function() download(mp) end})
            elseif other then
                choices[#choices+1]={"Find on MangaPill",function() searchTitle(other) end}
            end
            choices[#choices+1]={"Bookshelf options…",normal}
            menu(group.series_name or "Series",choices)
        end

        -- Source action cards close the book popup before invoking a callback.
        local detail=BW._sourceFileDetail
        if type(detail)=="function" then
            function BW:_sourceFileDetail(book)
                local model=detail(self,book)
                if not book then return model end
                local ok,ref=pcall(L.identify,book.filepath)
                if not ok or not ref or ref.source=="MangaPill" then return model end
                model=model or {actions_label=ref.source,actions={}}
                table.insert(model.actions,1,{id="manage_downloads",text="Delete options",
                    callback=function() M.open(ref,self,book.filepath) end})
                model.actions[#model.actions+1]={id="find_mangapill",text="Find on MangaPill",
                    callback=function() search(ref.title,{widget=self}) end}
                return model
            end
        end
    end
    return M
end
