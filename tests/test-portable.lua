-- Pure Lua checks for the same presentation adapter shipped in the mod.
local core = dofile('lua/quality-colors/core.lua')
local host = dofile('lua/quality-colors/host.lua')
local config={palette=core.default_palette(),blink=false,period_ms=2400}
local pens=host.palette(config.palette,core.default_palette())
local expected={[0]=15,10,9,13,14,12,11}
for q=0,6 do assert(host.color(pens,q,config,0)==expected[q]) end
config.blink=true
local hues={}
for i=0,5 do
    local color=host.color(pens,6,config,400*i)
    assert(not hues[color] and color>=9)
    hues[color]=true
end
assert(host.color(pens,6,config,0)==host.color(pens,6,config,2400))
print('PASS grade colors and artifact cycle')

local cache,index={},core.new_index()
core.add_name(index,'steel pick',3)
core.add_name(index,'iron pick',2)
core.add_name(index,'ash bolts',1)
local text,disabled,painted={}, {}, {}
local w,h=80,1
local reads=0
local api={screen={},pen={}}
function api.screen.getWindowSize() return w,h end
function api.screen.readTile(x,y,map)
    assert(map==false and x>=0 and x<w and y>=0 and y<h)
    reads=reads+1
    if disabled[x]=='gap' then return nil end
    return {ch=(text[y] or ''):byte(x+1) or 0,fg=7,bg=3,
        tile=99,write_to_lower=disabled[x]~='graphic'}
end
function api.pen.make(old,fg)
    return {ch=old.ch,fg=fg%8,bold=fg>=8,bg=old.bg,tile=old.tile}
end
function api.screen.paintTile(p,x,y)
    assert(p.ch==text[y]:byte(x+1) and p.bg==3)
    assert(p.keep_lower and p.tile==0,'graphics can erase text')
    painted[y]=painted[y] or {}
    painted[y][x]=p.fg+(p.bold and 8 or 0)
    return true
end
local function draw()
    painted={}
    local gps={dimx=w,dimy=h,top_in_use=false,uccolor={}}
    for color=0,15 do gps.uccolor[color]={[0]=color,[1]=color+16,[2]=color+32} end
    gps.screen=setmetatable({}, {
        __index=function(_,offset)
            local tile=math.floor(offset/8)
            if offset%8==0 then return (text[tile%h] or ''):byte(math.floor(tile/h)+1) or 0 end
            return 99
        end,
        __newindex=function(_,offset,value)
            local channel=offset%8
            assert(channel>=1 and channel<=3,'must preserve glyph, background and flags')
            local tile=math.floor(offset/8)
            local y,x=tile%h,math.floor(tile/h)
            painted[y]=painted[y] or {}
            if channel==1 then painted[y][x]=value end
        end,
    })
    return host.draw(api,cache,index,core,config,100,gps)
end
assert(host.available(api))
local ok,missing=host.available({screen={}})
assert(not ok and missing=='dfhack.screen.readTile')
api.screen.paintTile=function() error('paintTile must never replace translated text') end
text[0]='steel pick, iron pick'
assert(draw()==2 and painted[0][0]==13 and painted[0][12]==9)
assert(not painted[0][10] and not painted[0][11])
text[0]='steel pickaxe'
assert(draw()==0 and not next(painted))
text[0]='steel pick'
for _,kind in ipairs{'gap','graphic'} do
    for _,pos in ipairs{0,5,10} do
        disabled[pos]=kind
        assert(draw()==0,'unreadable cell or truncated boundary')
        disabled[pos]=nil
    end
end
assert(draw()==1)
core.add_name(index,'steel pick',4)
assert(draw()==0,'new ambiguity invalidates cached matches')
text[0]='*fake item*'
assert(draw()==0,'marker alone has no item evidence')
text[0]='ash bolts'
config={palette=core.default_palette(),blink=false}
config.palette[1]={250,75,90}
assert(draw()==1 and painted[0][0]==12)
print('PASS text preservation, graphics, incomplete rows, ambiguity and configuration changes')

w,h=150,66
text={[65]='iron pick'}
reads=0
assert(draw()==0 and reads<=768)
for _=1,13 do draw() end
assert(painted[65] and painted[65][0]==9)
assert(draw()==1 and painted[65][0]==9)
text[65]='no item'
assert(draw()==0 and not next(painted))
print('PASS bounded discovery, scrolling and resize')

do
    local index=core.new_index();core.add_name(index,'copper left gauntlet',1)
    local source='copper left gauntlet'
    local gps={dimx=#source,dimy=1,top_in_use=true,screen={},screen_top={},
        screentexpos_top={},uccolor={[10]={[0]=74,[1]=222,[2]=128}}}
    for x=0,#source-1 do
        gps.screentexpos_top[x]=0
        for j=0,7 do gps.screen[x*8+j]=j==0 and source:byte(x+1) or 42 end
        for j=0,7 do gps.screen_top[x*8+j]=j==0 and source:byte(x+1) or 43 end
    end
    local api={screen={getWindowSize=function() return #source,1 end,
        readTile=function(x) return {ch=source:byte(x+1),fg=7,bg=0,tile=55,write_to_lower=true} end,
        paintTile=function() error('must not clear DFCN textures') end}}
    local cfg={palette=core.default_palette(),blink=false}
    assert(host.draw(api,{},index,core,cfg,0,gps)==1)
    for x=0,#source-1 do for j=0,7 do
        assert(gps.screen[x*8+j]==(j==0 and source:byte(x+1) or 42),'lower layer must stay intact')
        local expected= j>=1 and j<=3 and source:byte(x+1)~=32 and gps.uccolor[10][j-1] or (j==0 and source:byte(x+1) or 43)
        assert(gps.screen_top[x*8+j]==expected,'only active foreground RGB may change')
    end end
    gps.screen_top[0]=0;gps.screentexpos_top[0]=12345
    assert(host.draw(api,{},index,core,cfg,0,gps)==0,'do not color a partial label')
    assert(gps.screen_top[0]==0 and gps.screentexpos_top[0]==12345)
    assert(host.draw(api,{},index,core,cfg,0,nil)==0)
    print('PASS DFCN-safe RGB writes, top-layer selection and texture preservation')
end

do
    local index=core.new_index()
    core.add_name(index,'-copper bolts [25]-',1)
    local caption='('..string.char(174)..'-copper bolts [25]-'..string.char(175)..')'
    local source='  '..caption..'  '
    local width,height=#source,3
    local cfg={palette=core.default_palette(),blink=false}
    local rgb={[0]=74,222,128}
    local g={dimx=width,dimy=height,tile_pixel_x=9,tile_pixel_y=13,
        screen_pixel_x=width*9+5,screen_pixel_y=height*13+2,top_in_use=true,
        screen={},screen_top={},screentexpos={},screentexpos_top={},uccolor={[10]=rgb}}
    local r={cur_w=g.screen_pixel_x,cur_h=g.screen_pixel_y,dispx_z=9,dispy_z=13,
        screen={},screen_top={},screentexpos_top={},screentexpos={}}
    local api={screen={getWindowSize=function()return width,height end,
        readTile=function(x,y)
            return {ch=y==1 and source:byte(x+1) or 0,fg=7,bold=true,tile=41,write_to_lower=true}
        end}}
    local cache={}
    local function reset()
        for i=0,width*height-1 do
            g.screentexpos[i],g.screentexpos_top[i],r.screentexpos_top[i]=0,0,0
            r.screentexpos[i]=0
            for ch=0,7 do
                local off=i*8+ch
                g.screen[off],g.screen_top[off],r.screen_top[off]=0,0,0
                r.screen[off]=ch==0 and (i%height==1 and source:byte(i//height+1) or 0) or 255
            end
        end
    end
    local function run(renderer)
        return host.draw(api,cache,index,core,cfg,0,g,function()return renderer end)
    end
    reset()
    assert(run(nil)==0 and run(r)==1)
    for i=0,width*height-1 do
        local c=i%height==1 and source:byte(i//height+1) or 0
        for ch=0,7 do
            local offset=i*8+ch
            local expected=ch==0 and c or (c~=0 and c~=32 and rgb[ch-1] or 255)
            assert(r.screen[offset]==expected,'only letters and paired marks may change foreground')
            assert(r.screen_top[offset]==0 and g.screen[offset]==0 and g.screen_top[offset]==0)
        end
    end
    local first=(2*height+1)*8
    local tail=(height*(width-3)+1)*8
    reset()
    r.screen[tail]=65
    assert(run(r)==0 and r.screen[first+1]==255,'mismatched final cell must block the entire label')
    reset()
    g.screen[tail]=r.screen[tail]
    assert(run(r)==0 and r.screen[first+1]==255,'never mix independent surfaces')
    reset()
    g.screentexpos_top[tail//8]=12
    assert(run(r)==0 and r.screen[first+1]==255,'a covering graphic must win')
    reset()
    r.screentexpos[tail//8]=41
    assert(run(r)==0 and r.screen[first+1]==255,'foreground texture on the original plane')
    reset()
    r.screen[tail+8*height]=65
    assert(run(r)==0 and r.screen[first+1]==255,'different suffix on the original plane')
    reset()
    local swaps=0
    local transient=setmetatable({}, {__index=function(_,key)
        if key=='screen' then
            swaps=swaps+1
            if swaps>3 then return {} end
        end
        return r[key]
    end})
    assert(run(transient)==0 and r.screen[first+1]==255,'rebound renderer')
    reset()
    r.cur_w=r.cur_w+1
    assert(run(r)==0 and r.screen[first+1]==255,'resizing renderer')
    r.cur_w=g.screen_pixel_x
    r.dispy_z=15
    assert(run(r)==0 and r.screen[first+1]==255,'stale zoom')
    r.dispy_z=13
    assert(run(setmetatable({},{__index=function()error('unsupported renderer')end}))==0)
    r.screen_top,r.screen=r.screen,r.screen_top
    assert(run(r)==1 and r.screen_top[first+1]==74 and r.screen[first+1]==0)
    print('PASS DFCN split output, wrapped captions, overlays, zoom and stale rows')
end

-- Load the command as a DFHack module with a tiny in-memory host. The stub
-- deliberately supplies no game version, AW, private memory or DLL loading.
local function class()
    return {ATTRS=function() end}
end
local events={}
local overlay={OverlayWidget={},get_state=function()return {db={}} end}
local stubs={['gui']={},['gui.widgets']={},['json']={},['plugins.overlay']=overlay}
local env=setmetatable({
    dfhack_flags={module=true},defclass=class,
    SC_WORLD_UNLOADED=1,SC_MAP_LOADED=2,SC_MAP_UNLOADED=3,SC_VIEWSCREEN_CHANGED=4,
    dfhack={screen=api.screen,pen=api.pen,filesystem={exists=function()return false end},
        findScript=function(name)return name~='anvilweave' end,
        getDFPath=function()return '.' end,onStateChange=events,
        isMapLoaded=function()return false end,isWorldLoaded=function()return false end},
    reqscript=function(path)
        assert(path:match('^internal/quality%-colors/'))
        return {host=host,core=core}
    end,
    require=function(name)return assert(stubs[name])end
},{__index=_G})
assert(loadfile('scripts/quality-colors.lua','t',env))()
assert(env.state.integration=='standalone' and env.OVERLAY_WIDGETS.names)
env.NameColors:overlay_onupdate()
env.NameColors:onRenderFrame()
core.add_name(env.state.index,'steel pick',2)
events.quality_colors(env.SC_MAP_UNLOADED)
assert(env.state.index.count==0 and not env.state.previous_index)
env.self_test()
print('PASS standalone DFHack fallback and map cleanup')
