-- Standalone Lua 5.3. Run from the project root with lua tests/test-aw.lua.
-- This exercises the shipping adapter, without a game, AW, or a native module.
assert(not df and not dfhack, 'Run outside the game')
local path=debug.getinfo(1,'S').source:sub(2):gsub('\\','/')
local root=assert(path:match('^(.*)tests/test%-aw%.lua$'))
local env=setmetatable({}, {__index=function(_,k)
    assert(k~='df' and k~='dfhack' and k~='reqscript', 'unexpected game dependency: '..k)
    return _G[k]
end})
local host=assert(loadfile(root..'lua/quality-colors/host.lua','t',env))()
local id,slot,version='quality_colors','ui.item_quality','2.3.4'
local passed=0
local function test(name,fn)
    fn()
    passed=passed+1
    print('PASS '..name)
end

local function fixture()
    local aw={API=1,LIFECYCLE_API=1,COMPAT_API=1,CLAIM_API=1,COOP_API=1}
    local f={aw=aw,enabled=true,blink=true}
    function aw.register(key,spec)
        assert(key==id and not f.spec)
        f.spec=spec
        return true
    end
    function aw.check(key)
        assert(key==id and f.spec)
        return not f.blocked
    end
    function f.connect()
        f.bridge=assert(host.connect(aw,version,{
            enabled=function() return f.enabled end,
            blink=function() return f.blink end,
            enable=function(value) f.enabled=value end,
            animate=function(value) f.blink=value end,
        }))
        return f.bridge
    end
    function f.start(available,occupied)
        local m={claims=0,releases=0,features={},busy=occupied}
        if aw.COMPAT_API==1 then
            function m:canUse(key)
                assert(key=='color_ui')
                return available~=false
            end
        end
        if aw.COOP_API==1 then
            function m:feature(key,label,get,set)
                assert(type(label)=='string' and not self.features[key])
                self.features[key]={get=get,set=set}
            end
            function m:provide(key,fn)
                assert(key=='status' and not self.status)
                self.status=fn
            end
        end
        if aw.CLAIM_API==1 then
            function m:claim(key,priority,lost)
                assert(key==slot and priority==10 and not self.pending and type(lost)=='function')
                self.pending,self.claims=lost,self.claims+1
                return not self.busy,self.busy and 'other' or id
            end
            function m:owns(key)
                assert(key==slot and self.pending)
                return not self.busy
            end
            function m:release(key)
                assert(key==slot and self.pending)
                if not self.busy then self.pending(key,nil,'released') end
                self.pending,self.releases=nil,self.releases+1
                return true
            end
        end
        f.spec.lifecycle.start(m)
        return m
    end
    return f
end

test('declaration checks only the required public drawing functions',function()
    local f=fixture()
    local bridge=f.connect()
    assert(bridge.state=='registered' and not bridge.client)
    local s=f.spec
    assert(s.version==version and s.optional.anvilweave and not s.requires)
    local c=s.compatibility
    assert(not c.df and not c.dfhack and not c.profile)
    local rule=c.features.color_ui
    assert(not rule.df and not rule.dfhack and not rule.profile and not rule.plugins)
    local function unused() error('a capability probe called a drawing function') end
    local api={screen={readTile=unused,paintTile=unused,getWindowSize=unused},pen={make=unused}}
    assert(host.available(api) and #rule.lua==4)
    local seen={}
    for _,name in ipairs(rule.lua) do
        local group,field=name:match('^dfhack%.(%w+)%.(%w+)$')
        assert(not seen[name] and api[group][field]==unused)
        seen[name]=true
        api[group][field]=nil
        local ok,missing=host.available(api)
        assert(not ok and missing==name)
        api[group][field]=unused
    end
end)

test('independent AW controls, live status and explicit release',function()
    local f=fixture()
    local b=f.connect()
    local m=f.start()
    local enable,rainbow=m.features.enabled,m.features.rainbow
    assert(enable.get() and rainbow.get() and b.active and m.claims==1)
    rainbow.set(m,false)
    assert(not f.blink and not rainbow.get() and f.enabled)
    local status=m.status()
    assert(status.enabled and not status.rainbow and status.version==version and status.renderer=='active')
    enable.set(m,false)
    b.sync()
    b.sync()
    assert(not f.enabled and not b.active and not b.claimed and m.releases==1)
    assert(not m.status().enabled and m.status().renderer=='disabled')
    rainbow.set(m,true)
    assert(m.status().rainbow and not enable.get())
    enable.set(m,true)
    b.sync()
    assert(b.active and m.claims==2 and m.releases==1)
end)

test('queued claims survive preemption and resume without requesting twice',function()
    local f=fixture()
    local b=f.connect()
    local m=f.start(true,true)
    assert(not b.active and b.state=='waiting' and b.claimed)
    m.busy=false
    b.sync()
    assert(b.active and b.state=='active')
    m.busy=true
    m.pending(slot,'other','preempted')
    assert(not b.active and m.status().renderer=='waiting')
    b.sync()
    assert(not b.active and m.claims==1 and m.releases==0)
    m.busy=false
    b.sync()
    assert(b.active and m.claims==1)
    m.busy=true
    m.pending(slot,'other','preempted')
    f.enabled=false
    b.sync()
    assert(not b.active and not m.pending and m.releases==1)
end)

test('stop, failed capability probe and fresh fortress restart',function()
    local f=fixture()
    f.enabled=false
    local b=f.connect()
    local first=f.start()
    assert(first.claims==0 and not b.active)
    f.enabled=true
    b.sync()
    first.pending(slot,nil,'cleared')
    f.spec.lifecycle.stop()
    b.sync()
    assert(not b.client and not b.active and b.state=='inactive')
    local unavailable=f.start(false)
    assert(b.state=='unsupported' and not b.active and not b.client)
    assert(not next(unavailable.features) and unavailable.claims==0)
    f.spec.lifecycle.stop()
    local next_client=f.start()
    assert(b.client==next_client and next_client.claims==1 and b.active)
    f.spec.lifecycle.stop()
    assert(not b.client and not b.active)
end)

test('missing or old AW, blocked registration and optional interfaces',function()
    local function unsupported(aw)
        local b,why=host.connect(aw,version,{})
        assert(not b and why=='unsupported')
    end
    unsupported(nil)
    unsupported({API=1})
    unsupported({API=2,register=error})
    local old=fixture()
    old.aw.LIFECYCLE_API,old.aw.COMPAT_API,old.aw.check=nil,nil,nil
    assert(old.connect().active and not old.spec.lifecycle and not old.spec.compatibility)
    local blocked=fixture()
    blocked.blocked=true
    assert(not blocked.connect().active and blocked.bridge.state=='blocked')
    local partial=fixture()
    partial.aw.CLAIM_API,partial.aw.COOP_API,partial.aw.COMPAT_API=nil,nil,nil
    local b=partial.connect()
    local m=partial.start()
    b.sync()
    assert(b.active and not b.claimed and not next(m.features) and not m.status)
end)

print(('PASS %d standalone AW adapter tests'):format(passed))
