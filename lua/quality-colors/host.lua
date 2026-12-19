--@ module=true
-- DFHack presentation and optional AnvilWeave integration. No game build IDs.
local M = {}
local ID, SLOT = 'quality_colors', 'ui.item_quality'
local paths = {'dfhack.screen.readTile','dfhack.screen.getWindowSize'}

function M.available(api)
    for _,path in ipairs(paths) do
        local v = api
        for part in path:sub(8):gmatch('[^.]+') do v = v and v[part] end
        if type(v) ~= 'function' then return false,path end
    end
    return true
end

-- The screen API takes palette indices. Keep the canonical seven defaults
-- distinct even when a player's terminal has a very different theme.
local defaults = {[0]=15,10,9,13,14,12,11}
local colors = {[0]={0,0,0},{0,0,170},{0,170,0},{0,170,170},
    {170,0,0},{170,0,170},{170,85,0},{170,170,170},
    {85,85,85},{85,85,255},{85,255,85},{85,255,255},
    {255,85,85},{255,85,255},{255,255,85},{255,255,255}}
local rainbow = {12,14,10,11,9,13}

function M.palette(palette,standard)
    local out = {}
    for q=0,6 do
        local rgb,base = palette[q],standard[q]
        if rgb[1]==base[1] and rgb[2]==base[2] and rgb[3]==base[3] then
            out[q] = defaults[q]
        else
            local best = math.huge
            -- Avoid black text on the game's dark backgrounds.
            for i=1,15 do
                local c=colors[i]
                local d=(rgb[1]-c[1])^2+(rgb[2]-c[2])^2+(rgb[3]-c[3])^2
                if d<best then best,out[q]=d,i end
            end
        end
    end
    return out
end

function M.color(pens,q,config,now)
    if q==6 and config.blink then
        return rainbow[1+math.floor(now%config.period_ms * #rainbow/config.period_ms)]
    end
    return pens[q]
end

-- DFCN can temporarily bind gps to a private DFHack output plane while
-- readTile still reads the game. The renderer's current planes hold the
-- original captions. Never keep a plane pointer across frames or use *_old.
local function original_planes(gps,get_renderer)
    local renderer=get_renderer()
    if not renderer or not renderer.screen or renderer.screen==gps.screen then return end
    -- renderer.dimx/dimy can describe the unzoomed grid. Confirm the
    -- active tile size and viewport before using the current GPS stride.
    local w,h=gps.screen_pixel_x,gps.screen_pixel_y
    local dx,dy=gps.tile_pixel_x,gps.tile_pixel_y
    if not dx or not dy or dx<=0 or dy<=0 or not w or not h or
            renderer.cur_w~=w or renderer.cur_h~=h or
            renderer.dispx_z~=dx or renderer.dispy_z~=dy or
            math.floor(w/dx)~=gps.dimx or math.floor(h/dy)~=gps.dimy then return end
    if gps.top_in_use and (not renderer.screen_top or not renderer.screentexpos_top) then return end
    return {owner=renderer,screen=renderer.screen,screentexpos=renderer.screentexpos,
            screen_top=renderer.screen_top,screentexpos_top=renderer.screentexpos_top,
            top_in_use=gps.top_in_use}
end

local function plane(g,tile)
    if g.top_in_use and (g.screen_top[tile*8]~=0 or g.screentexpos_top[tile]~=0) then
        return g.screen_top
    end
    return g.screen
end

-- DFCN samples the first cell of a caption, including any paired outer
-- decorations. Only extend a confirmed name. Never infer quality here.
local wrappers={[40]=41,[123]=125,[60]=62,[174]=175,[17]=16}
local function caption_bounds(text,span)
    local first,last=span.first,span.last
    while first>1 and last<#text and wrappers[text:byte(first-1)]==text:byte(last+1) do
        first,last=first-1,last+1
    end
    return first,last
end

local function same_binding(g)
    local r=g.owner
    return r.screen==g.screen and r.screen_top==g.screen_top and
           r.screentexpos==g.screentexpos and r.screentexpos_top==g.screentexpos_top
end

local function same_cell(g,tile,ch,boundary)
    local buffer=plane(g,tile)
    local tex=g.screentexpos
    if buffer==g.screen_top then tex=g.screentexpos_top end
    if tex and tex[tile]~=0 then return false end
    local actual=buffer[tile*8]
    return actual==ch or boundary and (actual==0 or actual==32) and (ch==0 or ch==32)
end

-- A private character sheet, popup, or stale row may expose different
-- text at the same coordinates. Require one complete, unobscured label
-- on one surface before changing even its first byte of foreground RGB.
local function color_span(gps,original,tiles,first,last,y,rgb)
    local target
    local stride=gps.dimy
    for x=first,last do
        local p=tiles[x]
        if not p then return false end
        local tile=(x-1)*stride+y
        local buffer=plane(gps,tile)
        local source=gps
        if buffer[tile*8]~=p.ch then
            if not original or buffer[tile*8]~=0 or
                    (gps.screentexpos and gps.screentexpos[tile]~=0) or
                    (gps.top_in_use and gps.screentexpos_top[tile]~=0) then return false end
            source=original
            if not target and not same_binding(source) then return false end
            if not same_cell(source,tile,p.ch) then return false end
        end
        if target and target~=source then return false end
        target=source
    end
    if target==original then
        -- A shorter name on a popup may be a prefix of a different item
        -- underneath it. Check both word boundaries on the real grid too.
        if first>1 and not same_cell(target,(first-2)*stride+y,
                tiles[first-1] and tiles[first-1].ch or 0,true) then return false end
        if last<gps.dimx and not same_cell(target,last*stride+y,
                tiles[last+1] and tiles[last+1].ch or 0,true) then return false end
        if not same_binding(target) then return false end
    end
    for x=first,last do
        if tiles[x].ch~=32 then
            local tile=(x-1)*stride+y
            local buffer,offset=plane(target,tile),tile*8
            if buffer[offset+1]~=rgb[0] or buffer[offset+2]~=rgb[1] or buffer[offset+3]~=rgb[2] then
                buffer[offset+1],buffer[offset+2],buffer[offset+3]=rgb[0],rgb[1],rgb[2]
            end
        end
    end
    return true
end

-- Read text tiles only. Keep graphics, gaps and unreadable TrueType cells
-- separate from spaces so that they cannot turn a fragment into a name.
local function line(api,cache,y,width,index,core,config,pens,now,gps,get_renderer)
    local chars,tiles,gaps = cache.chars,cache.tiles,cache.gaps
    local screen=api.screen
    for x=1,width do
        local p=screen.readTile(x-1,y,false)
        local ch=p and p.ch
        -- DFHack can return text over a lower-layer window texture.
        local graphic=p and p.tile and p.tile~=0 and not p.write_to_lower
        local visible=type(ch)=='number' and ch>0 and ch<256 and not graphic
        tiles[x]=visible and p or nil
        chars[x]=visible and string.char(ch) or ' '
        gaps[x]=not p or type(ch)~='number' or ch<0 or ch>255 or graphic
    end
    local text=table.concat(chars,'',1,width)
    local entry=cache.rows[y]
    if not entry or entry.text~=text or entry.rev~=index.revision then
        entry={text=text,rev=index.revision,
               spans=core.find_spans(text,index,{require_index=true})}
        cache.rows[y]=entry
    end
    if #entry.spans==0 then return 0 end
    local original
    if get_renderer then
        local ok,g=pcall(original_planes,gps,get_renderer)
        if ok then original=g end
    end
    local count=0
    for _,span in ipairs(entry.spans) do
        local first,last=caption_bounds(text,span)
        if not gaps[first-1] and not gaps[last+1] then
            local fg=M.color(pens,span.quality,config,now)
            if color_span(gps,original,tiles,first,last,y,gps.uccolor[fg]) then
                count=count+1
            end
        end
    end
    return count
end

-- DFCN knows the identity of each Stocks row and owns its translated text.
-- Its palette expires every frame. Older builds ignore the empty string.
local function submit_stocks_palette(api,cache,config,now,gps)
    if not api.gui or not api.gui.getCurFocus or not api.screen.paintString then return end
    local focus=api.gui.getCurFocus()
    if type(focus)=='table' then focus=focus[1] end
    if focus~='dwarfmode/Stocks' then return end
    local request=cache.stocks_rgb or {'stockrgb'}
    cache.stocks_rgb=request
    for q=0,6 do
        local rgb=gps.uccolor[M.color(cache.pens,q,config,now)]
        request[q+2]=(rgb[0]<<16) | (rgb[1]<<8) | rgb[2]
    end
    api.screen.paintString(COLOR_WHITE,0,0,'',false,request)
end

function M.draw(api,cache,index,core,config,now,gps,get_renderer)
    local width,height=api.screen.getWindowSize()
    if width<=0 or height<=0 or not gps or
            gps.dimx~=width or gps.dimy~=height or not gps.screen or not gps.uccolor then return 0 end
    if cache.width~=width or cache.height~=height or cache.index~=index then
        cache.width,cache.height,cache.index=width,height,index
        cache.cursor=0
        cache.rows,cache.chars,cache.tiles,cache.gaps={},{},{},{}
    end
    if cache.config~=config then
        cache.pens=M.palette(config.palette,core.default_palette())
        cache.config=config
    end
    if api.internal and api.internal.dfcn_unicode_widgets then
        -- Keep ordinary text rendering available if the optional API differs.
        pcall(submit_stocks_palette,api,cache,config,now,gps)
    end
    if index.count==0 then return 0 end
    local count=0
    -- Revalidate active rows every frame before painting. Discover new
    -- names in a rotating slice so a large idle screen is cheap to render.
    local budget=math.min(height,math.max(1,math.floor(768/width)))
    for y=0,height-1 do
        local row=cache.rows[y]
        if (y-cache.cursor)%height<budget or (row and #row.spans>0) then
            count=count+line(api,cache,y,width,index,core,config,cache.pens,now,gps,get_renderer)
        end
    end
    cache.cursor=(cache.cursor+budget)%height
    return count
end

-- The AW client belongs to one loaded fortress. Outside a fortress the
-- normal DFHack overlay still works, including in adventure mode.
function M.connect(aw,version,controls)
    if type(aw)~='table' or aw.API~=1 or type(aw.register)~='function' then
        return nil,'unsupported'
    end
    local bridge={state='registered',active=true}
    local lifecycle=aw.LIFECYCLE_API==1
    local checks=aw.COMPAT_API==1
    if lifecycle then bridge.active=false end
    local function stop()
        bridge.client,bridge.claimed,bridge.active=nil,false,false
        bridge.state='inactive'
    end
    function bridge.sync()
        local m=bridge.client
        if not m then return end
        if aw.CLAIM_API~=1 then
            bridge.active=controls.enabled()
            bridge.state=bridge.active and 'active' or 'disabled'
            return
        end
        if not controls.enabled() then
            if bridge.claimed then m:release(SLOT) end
            bridge.active,bridge.claimed,bridge.state=false,false,'disabled'
        elseif not bridge.claimed then
            bridge.active=false
            local held,_,why=m:claim(SLOT,10,function(_,_,reason)
                bridge.active=false
                bridge.state='waiting'
                if reason=='cleared' then stop() end
            end)
            if why then error(why) end
            bridge.claimed=true
            bridge.active=held
            bridge.state=held and 'active' or 'waiting'
        else
            bridge.active=m:owns(SLOT)
            bridge.state=bridge.active and 'active' or 'waiting'
        end
    end
    local function start(m)
        if checks and not m:canUse('color_ui') then
            bridge.state,bridge.active='unsupported',false
            return
        end
        bridge.client,bridge.active,bridge.state=m,true,'active'
        if aw.COOP_API==1 then
            m:feature('enabled','Color item names',controls.enabled,
                function(_,on) controls.enable(on) end)
            m:feature('rainbow','Animate artifact colors',controls.blink,
                function(_,on) controls.animate(on) end)
            m:provide('status',function()
                return {enabled=controls.enabled(),rainbow=controls.blink(),
                    version=version,renderer=bridge.state}
            end)
        end
        bridge.sync()
    end
    local spec={version=version,optional={anvilweave='^1.0.0'}}
    if lifecycle then spec.lifecycle={start=start,stop=stop} end
    if checks then spec.compatibility={features={color_ui={lua=paths}}} end
    aw.register(ID,spec)
    if type(aw.check)=='function' and not aw.check(ID) then
        bridge.active,bridge.state=false,'blocked'
    end
    return bridge
end

if dfhack_flags then host=M end
return M
