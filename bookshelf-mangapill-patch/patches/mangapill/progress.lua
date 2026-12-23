-- One live panel per foreground transfer. Hiding it never stops the worker.
return function(menu)
    local UI = require("ui/uimanager")
    local now = require("ffi/util").getTimestamp or os.time
    local P = {}

    local function eta(seconds)
        if not seconds or seconds <= 0 then return "…" end
        if seconds < 59.5 then return math.max(1,math.floor(seconds+0.5)).."s" end
        return math.max(1,math.floor(seconds/60+0.5)).."m"
    end

    function P.status(job)
        local count, index = #job.items, job.index
        local fraction = math.min(0.99, job.fraction or 0)
        local ratio = math.min(1,(index-1+fraction)/count)
        local elapsed = job.started and math.max(0,now()-job.started) or 0
        -- Time only network transfers. Replayed saved chapters and cache
        -- moves advance the bar without distorting the speed measurement.
        local sample = (job.timed or 0) + fraction
        local remaining
        if sample>0 and ratio<1 then
            local average = ((job.seconds or 0)+elapsed)/sample
            remaining = average*(count-index+1-fraction) + (count-index)
        end
        local ch = job.items[index]
        local label = ch and (ch.number and ("Ch. "..ch.number) or ch.label) or "Done"
        local prefix = count>1 and (math.min(count,index).." / "..count.."   ·   ") or ""
        local suffix = ratio==1 and "" or (remaining and ("   ·   "..eta(remaining).." left") or "   ·   …")
        return ratio,prefix..label.."   ·   "..math.floor(ratio*100).."%"..suffix
    end

    local function redraw(job,force)
        local view=job.view
        if not view then return end
        local t=now()
        if not force and t-view.last<1 then return end
        local ratio,text=P.status(job)
        if text==view.text then return end
        view.last,view.text=t,text
        view.bar:setPercentage(ratio)
        view.line:setText(text)
        UI:setDirty(view.dialog,"ui",view.dialog.dimen)
    end

    function P.page(job,percent)
        if percent==0 then job.started=now() end
        job.fraction=percent/100
        redraw(job,false)
    end

    function P.advance(job,downloaded)
        if downloaded and job.started then
            job.seconds=(job.seconds or 0)+math.max(0,now()-job.started)
            job.timed=(job.timed or 0)+1
        end
        job.started,job.fraction=nil,0
        pcall(redraw,job,job.index>#job.items)
    end

    function P.close(job)
        local view=job.view
        job.view=nil
        if view then pcall(UI.close,UI,view.dialog) end
    end

    local function panel(job,actions)
        local Screen=require("device").screen
        local width=math.floor(math.min(Screen:getWidth(),Screen:getHeight())*0.72)
        local ratio,text=P.status(job)
        local line=require("ui/widget/textwidget"):new{
            text=text,face=require("ui/font"):getFace("smallinfofont"),max_width=width,
        }
        local label=require("ui/widget/container/centercontainer"):new{
            dimen=require("ui/geometry"):new{w=width,h=line:getSize().h+Screen:scaleBySize(6)},
            not_focusable=true,line,
        }
        local bar=require("ui/widget/progresswidget"):new{
            width=width,height=Screen:scaleBySize(14),percentage=ratio,not_focusable=true,
        }
        local buttons={}
        for _,item in ipairs(actions) do
            local fn=item[2]
            buttons[#buttons+1]={{text=item[1],callback=function()
                P.close(job)
                fn()
            end}}
        end
        local dialog=require("ui/widget/buttondialog"):new{
            title=job.manga.title,title_align="center",buttons=buttons,
            _added_widgets={bar,label},
        }
        local close=dialog.onCloseWidget
        function dialog:onCloseWidget(...)
            if job.view and job.view.dialog==self then job.view=nil end
            if close then return close(self,...) end
        end
        job.view={dialog=dialog,bar=bar,line=line,text=text,last=now()-1}
        UI:show(dialog)
    end

    function P.show(job,actions)
        P.close(job)
        local ok=pcall(panel,job,actions)
        if not ok then
            P.close(job)
            local _,line=P.status(job)
            menu(job.manga.title.."\n"..line,actions)
        end
    end
    return P
end
