--@ module=true
-- DFHack presentation and optional AnvilWeave integration. No game build IDs.
local M = {}
local ID, SLOT = 'quality_colors', 'ui.item_quality'
local paths = {'dfhack.screen.readTile','dfhack.screen.paintTile','dfhack.screen.getWindowSize',
    'dfhack.pen.make'}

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

-- Read text tiles only. Keep graphics, gaps and unreadable TrueType cells
-- separate from spaces so that they cannot turn a fragment into a name.
local function line(api,cache,y,width,index,core,config,pens,now)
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
    local count=0
    for _,span in ipairs(entry.spans) do
        local valid=not gaps[span.first-1] and not gaps[span.last+1]
        for x=span.first,span.last do
            if gaps[x] then valid=false;break end
        end
        if valid then
            local fg=M.color(pens,span.quality,config,now)
            local painted=false
            for x=span.first,span.last do
                local old=tiles[x]
                if old and old.ch~=32 then
                    if old.fg==fg%8 and (not not old.bold)==(fg>=8) then
                        painted=true
                    else
                        -- A pen with tile set paints a graphic and erases
                        -- the glyph. Explicitly paint only the text layer.
                        local pen=api.pen.make(old,fg)
                        if pen then
                            pen.tile=0
                            pen.keep_lower=true
                            if screen.paintTile(pen,x-1,y) then painted=true end
                        end
                    end
                end
            end
            if painted then count=count+1 end
        end
    end
    return count
end

function M.draw(api,cache,index,core,config,now)
    local width,height=api.screen.getWindowSize()
    if width<=0 or height<=0 or index.count==0 then return 0 end
    if cache.width~=width or cache.height~=height or cache.index~=index then
        cache.width,cache.height,cache.index=width,height,index
        cache.cursor=0
        cache.rows,cache.chars,cache.tiles,cache.gaps={},{},{},{}
    end
    if cache.config~=config then
        cache.pens=M.palette(config.palette,core.default_palette())
        cache.config=config
    end
    local count=0
    -- Revalidate active rows every frame before painting. Discover new
    -- names in a rotating slice so a large idle screen is cheap to render.
    local budget=math.min(height,math.max(1,math.floor(768/width)))
    for y=0,height-1 do
        local row=cache.rows[y]
        if (y-cache.cursor)%height<budget or (row and #row.spans>0) then
            count=count+line(api,cache,y,width,index,core,config,cache.pens,now)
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
