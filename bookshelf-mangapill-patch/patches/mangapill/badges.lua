-- Annotate Bookshelf's rendered covers, without replacing their tap handlers.
return function(S, total)
    local function entry(book)
        local path=book and book.filepath
        if type(path)~="string" then return end
        local id=path:match("%[(%d+%-%d+)%]%.cbz$") or path:match("/read%-(%d+%-%d+)%.cbz$")
        local e=id and S.files[id]
        if e and e.path==path then return e end
    end

    local function series(book)
        if not book then return end
        if book.mp and not book.mp_chapter then return book.mp,book.drill and book.drill.saved end
        if not book.books or not book.series_name or (book.kind and book.kind~="series") then return end
        -- A local Home stack can group several sources with the same title.
        local m
        for _,member in ipairs(book.books) do
            local e=entry(member)
            if not e or (m and m.id~=e.manga.id) then return end
            m=e.manga
        end
        return m,true
    end

    local function draw(slot,bb,x,y,text)
        local width,height=slot.width,slot.height
        if slot.shape then
            width,height=slot.shape.w,slot.shape.h
            y=y+(slot.top or 0)
        elseif slot._cardDimensions then
            width,height=slot:_cardDimensions()
        elseif slot[1] and slot[1][1] and slot[1][1].overlap_offset then
            y=y+(slot[1][1].overlap_offset[2] or 0)
        end
        local screen=require("device").screen
        local pad=math.max(1,screen:scaleBySize(2))
        if not width or not height or width<10*pad then return end
        if slot._mp_text~=text then
            local BB=require("ffi/blitbuffer")
            local face=require("ui/font"):getFace("smallinfofont",width<screen:scaleBySize(58) and 10 or 14)
            local label=require("ui/widget/textwidget"):new{
                text=text,face=face,bold=true,fgcolor=BB.COLOR_WHITE,
            }
            if slot._mp_box then slot._mp_box:free() end
            slot._mp_box=require("ui/widget/container/framecontainer"):new{
                background=BB.COLOR_BLACK,color=BB.COLOR_WHITE,bordersize=1,
                padding=pad,padding_left=2*pad,padding_right=2*pad,margin=0,radius=pad,label,
            }
            slot._mp_text=text
        end
        local size=slot._mp_box:getSize()
        if size.w+pad<=width and size.h+pad<=height then
            slot._mp_box:paintTo(bb,x+width-size.w-pad,y+pad)
        end
    end

    local function hook(name,kind)
        local ok,class=pcall(require,"lib/bookshelf_"..name)
        if not ok or type(class)~="table" or class._mp_badges then return end
        local init,paint,free=class.init,class.paintTo,class.free
        if not init or not paint then return end
        class._mp_badges=true
        function class:init(...)
            if kind=="chapter" then
                if not self.suppress_number_badges then
                    local book=self.book
                    local saved=entry(book)
                    local ch=book and book.mp_chapter or (saved and saved.chapter)
                    if ch then
                        self._mp_number=ch.number and tostring(ch.number) or "Sp."
                        self.suppress_number_badges=true
                    elseif self.flat_thumb and book and book.mp then
                        self._mp_series,self._mp_local=series(book)
                    end
                end
            elseif kind~="box" then
                self._mp_series,self._mp_local=series(self.folder or self.series)
                if self._mp_series then
                    if kind=="folder" then self.book_count=nil else self.show_count_badge=false end
                end
            end
            init(self,...)
            if kind=="box" then self._mp_series,self._mp_local=series(self.book) end
        end
        function class:paintTo(bb,x,y,...)
            local result=paint(self,bb,x,y,...)
            if self._mp_series or self._mp_number then
                -- Metadata or a theme change must never break the shelf.
                pcall(function()
                    local text=self._mp_number or total(self._mp_series,self._mp_local)
                    if text then draw(self,bb,x,y,text) end
                end)
            end
            return result
        end
        if free then
            function class:free(...)
                if self._mp_box then
                    self._mp_box:free()
                    self._mp_box,self._mp_text=nil,nil
                end
                return free(self,...)
            end
        end
    end
    hook("folder_stack","folder")
    hook("series_stack","stack")
    hook("series_box_widget","box")
    hook("spine_widget","chapter")
end
