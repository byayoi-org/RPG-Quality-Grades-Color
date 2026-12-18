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
    return host.draw(api,cache,index,core,config,100)
end
assert(host.available(api))
local ok,missing=host.available({screen={}})
assert(not ok and missing=='dfhack.screen.readTile')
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
