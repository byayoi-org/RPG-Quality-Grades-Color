-- White-first item quality colors, with a bright rainbow cycle for artifacts.
--@ module = true
--@ enable = true

--[====[
quality-colors
==============
Tags: adventure | embark | fort | interface | items

Color item names by quality, with animated rainbow artifact names.
Works with existing worlds. Coloring is enabled automatically.

Usage
-----
quality-colors
quality-colors help
    Show this command list. Also accepts -h or --help.
quality-colors enable
quality-colors disable
    Turn item name coloring on or off.
quality-colors status
    Show whether coloring and artifact animation are enabled.
quality-colors preview
    Open a preview of all seven quality colors.
quality-colors inspect
    Inspect the selected item or the selected unit inventory.
quality-colors palette
    List the current static colors and their RGB hex values.
quality-colors set <0..6> <RRGGBB>
    Set a grade's static color. Duplicate colors are rejected.
    Grade 6 affects artifacts only when their animation is off.
quality-colors blink on
quality-colors blink off
    Turn the artifact rainbow animation on or off.
quality-colors blink period <400..5000>
    Set the full animation cycle in milliseconds. Default: 2400.
quality-colors refresh
    Refresh the item name index if a name has not updated.
quality-colors self-test
    Check the color and name-matching rules.

Quality grades
--------------
0 Ordinary: white.          1 Well-crafted: green.
2 Finely-crafted: blue.     3 Superior: purple.
4 Exceptional: gold.        5 Masterful: red.
6 Artifact: rainbow animation; cyan when animation is off.
These are the defaults. Original books are artifacts too.

Examples
--------
quality-colors set 3 B77CFF
quality-colors blink period 2400

In the DFHack launcher, type quality-colors to read this in the Help tab.
You can also run: help quality-colors
]====]

-- Let help work even when the optional drawing modules are unavailable.
local args = {...}
if not dfhack_flags.module and not dfhack_flags.enable and
        (not args[1] or args[1] == 'help' or args[1] == '-h' or args[1] == '--help') then
    print(dfhack.script_help('quality-colors'))
    return
end

local function library(name)
    local path='internal/quality-colors/'..name
    if dfhack.findScript(path) then return reqscript(path)[name] end
    return require('quality-colors.'..name)
end
local core,host=library('core'),library('host')
local VERSION='1.1.3'
local overlay = require('plugins.overlay')
local gui = require('gui')
local widgets = require('gui.widgets')
local json = require('json')

local CONFIG_PATH = dfhack.getDFPath() .. '/dfhack-config/quality-colors.json'
local WIDGET = 'quality-colors.names'
local LABELS = {[0]='Ordinary', 'Well-crafted', 'Finely-crafted', 'Superior',
    'Exceptional', 'Masterful', 'Artifact'}
local INDEX_SCHEMA = 4

state = state or {index=core.new_index(), cursor=0, scanned=0,
    last_spans=0, last_ms=0, failures=0, enabled=true}

local function normalize_config(saved)
    local candidate = {palette=core.default_palette(), blink=true, period_ms=2400}
    if type(saved) ~= 'table' then return candidate end
    local legacy_defaults = false
    if type(saved.palette) == 'table' then
        local palette = {}
        for q=0,6 do
            local rgb = saved.palette[tostring(q)] or saved.palette[q]
            palette[q] = rgb
        end
        if core.validate_palette(palette) then
            legacy_defaults = core.is_legacy_default_palette(palette)
            if not legacy_defaults then
                for q=0,6 do candidate.palette[q] = {table.unpack(palette[q])} end
            end
        end
    end
    if type(saved.blink) == 'boolean' then candidate.blink = saved.blink end
    local period = saved.period_ms
    if type(period) == 'number' and period%1 == 0 and period >= 400 and period <= 5000 then
        candidate.period_ms = legacy_defaults and period == 1200 and 2400 or period
    end
    return candidate
end

local function load_config()
    if dfhack.filesystem.exists(CONFIG_PATH) then
        local ok, saved = pcall(json.decode_file, CONFIG_PATH)
        if ok and type(saved) == 'table' then return normalize_config(saved) end
        dfhack.printerr('quality-colors: cannot read config; using defaults.')
    end
    return normalize_config(nil)
end

config = config and normalize_config(config) or load_config()

local function focus_matches(...)
    local roots={...}
    local focus = dfhack.gui.getCurFocus and dfhack.gui.getCurFocus()
    local function matches(path)
        if type(path) ~= 'string' then return false end
        for _,root in ipairs(roots) do
            if path == root or path:find(root..'/',1,true) == 1 then return true end
        end
        return false
    end
    if type(focus) ~= 'table' then return matches(focus) end
    for _,path in ipairs(focus) do
        if matches(path) then return true end
    end
    return false
end

local function embark_screen()
    -- Check the underlying DF screen too: a DFHack popup can hide its focus.
    local screen=dfhack.gui.getDFViewscreen and dfhack.gui.getDFViewscreen(true)
    for _,name in ipairs{'viewscreen_choose_start_sitest','viewscreen_setupdwarfgamest'} do
        local kind=df[name]
        if screen and kind and kind:is_instance(screen) then return true end
    end
    return focus_matches('choose_start_site','setupdwarfgame')
end

local function map_context()
    -- Loading a world for embark does not load a playable map and need not
    -- produce SC_MAP_UNLOADED. Resource names are not item identities.
    return not state.map_unloaded and dfhack.isMapLoaded() and not embark_screen()
end

local function save_config(candidate)
    local saved = {palette={}, blink=candidate.blink, period_ms=candidate.period_ms}
    for q=0,6 do saved.palette[tostring(q)] = candidate.palette[q] end
    -- json.encode_file does not check late write/close errors. Verify the
    -- complete write before changing runtime settings. This is checked I/O,
    -- not an atomic file replacement; a failed disk write may damage the file.
    local ok,result = pcall(function()
        local contents = json.encode(saved)
        assert(type(contents) == 'string','JSON encoder did not return text.')
        local file,err = io.open(CONFIG_PATH,'wb')
        if not file then error(err or 'Could not open the configuration file.') end
        local wrote,value,write_error = pcall(file.write,file,contents)
        local closed,close_value,close_error = pcall(file.close,file)
        if not wrote or not value then error(write_error or value or 'Could not write the configuration file.') end
        if not closed or not close_value then error(close_error or close_value or 'Could not close the configuration file.') end
        local reader,read_error = io.open(CONFIG_PATH,'rb')
        if not reader then error(read_error or 'Could not reopen the configuration file.') end
        local read,actual,read_error = pcall(reader.read,reader,'*a')
        local finished,finish_value,finish_error = pcall(reader.close,reader)
        if not read or not actual then error(read_error or actual or 'Could not read back the configuration file.') end
        if not finished or not finish_value then error(finish_error or finish_value or 'Could not close the configuration check.') end
        if actual ~= contents then error('The configuration read-back does not match the saved text.') end
    end)
    if not ok then qerror('Cannot save quality-colors configuration: '..tostring(result)) end
    config = candidate
end

local function reset_index()
    state.index, state.cursor, state.scanned, state.artifact_cursor = core.new_index(), 0, 0, 0
    state.item_qualities = {}
end

local function clear_render_cache()
    state.render_cache = {}
    state.last_spans=0
end

local function fortress()
    return dfhack.isMapLoaded() and dfhack.world and dfhack.world.isFortressMode()
end

local function enable(value)
    if not overlay.get_state().db[WIDGET] then overlay.rescan() end
    overlay.overlay_command({value and 'enable' or 'disable',WIDGET},true)
    state.enabled=overlay.isOverlayEnabled(WIDGET)
    dfhack.screen.invalidate()
    assert(state.enabled==value,'Overlay did not change state')
end

local function animate(value)
    local candidate=normalize_config(config)
    candidate.blink=value
    save_config(candidate)
    dfhack.screen.invalidate()
end

local function connect()
    if not dfhack.findScript('anvilweave') then state.integration='standalone';return end
    local ok,aw=pcall(reqscript,'anvilweave')
    if not ok then state.integration='unavailable';return end
    if state.bridge and state.aw==aw and state.version==VERSION then return end
    local success,bridge,reason=pcall(host.connect,aw,VERSION,{
        enabled=function() return state.enabled end,enable=enable,
        blink=function() return config.blink end,animate=animate,
    })
    if not success then
        state.integration='registration failed'
        dfhack.printerr('quality-colors: '..tostring(bridge))
        return
    end
    state.aw,state.bridge,state.version=aw,bridge,VERSION
    state.integration=reason or 'registered'
end

local function sync()
    local b=state.bridge
    if b and b.client then
        local ok,err=pcall(b.sync)
        if not ok then
            b.active,b.state=false,'unavailable'
            state.error=tostring(err)
        end
    end
end

local function permitted()
    return not fortress() or not state.bridge or state.bridge.active
end

-- Use AW's public item snapshot on demand. Do not request detailed material
-- and position information for every item in the background scan.
local function selected_quality(item)
    local m=state.bridge and state.bridge.client
    if m and m.itemInfo and item.id~=nil then
        local ok,r=pcall(m.itemInfo,m,item.id)
        if ok and type(r)=='table' and LABELS[r.quality] then return r.quality end
    end
    return core.quality_of(item)
end

local function add_artifact_name(record, index)
    local names = {}
    if not record or not record.name or record.name.has_name == false then return names end
    index = index or state.index
    for _,translated in ipairs{false,true} do
        local name = dfhack.translation.translateName(record.name, translated)
        core.add_name(index, name, 6)
        if type(name) == 'string' and #name >= 3 then names[#names+1] = name end
    end
    return names
end

local function index_item(item, index)
    local q = core.quality_of(item)
    local key = item.id or item
    state.item_qualities = state.item_qualities or {}
    if not index and state.item_qualities[key] ~= nil and state.item_qualities[key] ~= q then
        -- The same object's old aliases are no longer evidence for a second
        -- quality. Rebuild rather than turn its unchanged book title ambiguous.
        reset_index()
        state.previous_index,state.completed_at = nil,nil
    end
    state.item_qualities[key] = q
    index = index or state.index
    if q == 6 then
        -- A named artifact's raw item description is still generic material /
        -- type text (e.g. "steel spear"). Neither the bare form nor its normal
        -- craftsmanship marks prove that another occurrence is an artifact.
        local identities = {}
        local ref = dfhack.items.getGeneralRef(item, df.general_ref_type.IS_ARTIFACT)
        if ref then identities = add_artifact_name(df.artifact_record.find(ref.artifact_id),index) end
        local title = dfhack.items.getBookTitle and dfhack.items.getBookTitle(item)
        if type(title) == 'string' and #title >= 3 then
            core.add_name(index,title,6)
            identities[#identities+1] = title
        end
        local readable = dfhack.items.getReadableDescription(item)
        if type(readable) == 'string' then
            for _,identity in ipairs(identities) do
                if readable:lower():find(identity:lower(),1,true) then
                    core.add_name(index,readable,6)
                    break
                end
            end
        end
        return
    end
    for mode=0,2 do
        core.add_name(index, dfhack.items.getDescription(item,mode,true),q)
        -- Undecorated high-quality names lose the evidence needed to distinguish
        -- them from ordinary items of the same type. Never register those aliases.
        if q == 0 then
            core.add_name(index, dfhack.items.getDescription(item,mode,false),q)
        end
    end
    core.add_name(index, dfhack.items.getReadableDescription(item),q)
end

local function index_priority_items(deadline)
    local queue,seen,units = {},{},{}
    local cursor,unit_count = 1,0
    local function time_left() return dfhack.getTickCount() < deadline end
    local function enqueue(item)
        if not item or #queue >= 150 then return end
        local key = item.id or item
        if seen[key] then return end
        seen[key] = true
        queue[#queue+1] = item
    end
    local function drain(force_first)
        while cursor <= #queue and (force_first or time_left()) do
            force_first = false
            local item = queue[cursor]
            cursor = cursor+1
            pcall(index_item,item)
            if state.previous_index then pcall(index_item,item,state.previous_index) end
            if time_left() then
                local ok,contents = pcall(dfhack.items.getContainedItems,item)
                if ok and contents then
                    for _,contained in ipairs(contents) do
                        if #queue >= 150 or not time_left() then break end
                        enqueue(contained)
                    end
                end
            end
        end
    end
    local function inventory(unit)
        if not unit or unit_count >= 64 or not time_left() then return end
        local key = unit.id or unit
        if units[key] then return end
        units[key] = true
        unit_count = unit_count+1
        for _,entry in ipairs(unit.inventory) do
            if #queue >= 150 or not time_left() then break end
            enqueue(entry.item)
            drain(false)
        end
    end
    enqueue(dfhack.gui.getSelectedItem(true))
    -- Always index the selected object itself, then budget its descendants and
    -- party inventories. Reserve the remaining update time for the world scan.
    drain(true)
    if dfhack.gui.getSelectedUnit then inventory(dfhack.gui.getSelectedUnit(true)) end
    -- A depot may contain hundreds of objects. Seed the current page while
    -- the world index is still warming up. The scroll offset is only a
    -- starting hint, never evidence for the identity or quality of a row.
    if time_left() and dfhack.gui.getSelectedBuilding and df.building_actual then
        local b=dfhack.gui.getSelectedBuilding(true)
        if b and df.building_actual:is_instance(b) then
            local items=b.contained_items
            local sheet=df.global.game.main_interface.view_sheets
            local start=math.max(0,math.floor(sheet.scroll_position_item/3))
            if start>=#items then start=0 end
            for i=start,math.min(#items-1,start+31) do
                if #queue>=150 or not time_left() then break end
                enqueue(items[i].item)
            end
            drain(false)
        end
    end
    if time_left() and dfhack.world and dfhack.world.isAdventureMode and dfhack.world.isAdventureMode() then
        inventory(dfhack.world.getAdventurer())
        -- These are historical-figure IDs, as used by DFHack's advtools/party.
        -- Never infer a template or barter item from a material name.
        local adventure = df.global.adventure
        local party = adventure and adventure.interactions
        if party then
            for _,group in ipairs{party.party_core_members,party.party_extra_members} do
                for _,id in ipairs(group) do
                    if #queue >= 150 or unit_count >= 64 or not time_left() then break end
                    local figure = df.historical_figure.find(id)
                    if figure then inventory(df.unit.find(figure.unit_id)) end
                end
            end
        end
    end
    drain(false)
end

local function scan_index()
    if not state.enabled or not dfhack.isWorldLoaded() or not map_context() then return end
    local start = dfhack.getTickCount()
    local deadline = start+3
    pcall(index_priority_items,start+1)
    local items = df.global.world.items.all
    local ok_art,artifacts=pcall(function() return df.global.world.artifacts.all end)
    if not ok_art or not artifacts then artifacts={} end
    state.artifact_cursor = state.artifact_cursor or 0
    -- World history can display named artifacts that have no local item object.
    for _=1,30 do
        if state.artifact_cursor >= #artifacts or dfhack.getTickCount() >= deadline then break end
        local ok = pcall(add_artifact_name,artifacts[state.artifact_cursor])
        if not ok then state.failures=state.failures+1 end
        state.artifact_cursor=state.artifact_cursor+1
    end
    if state.cursor >= #items and state.artifact_cursor >= #artifacts then
        if not state.completed_at then
            state.completed_at = dfhack.getTickCount()
        elseif dfhack.getTickCount()-state.completed_at > 30000 then
            -- Rebuild incrementally into a separate index, so old names remain
            -- available until the replacement has completed.
            if not state.previous_index then
                state.previous_index = state.index
                reset_index()
                state.completed_at = nil
            end
        end
    end
    local processed = 0
    while state.cursor < #items and processed < 150 and dfhack.getTickCount() < deadline do
        local item = items[state.cursor]
        state.cursor = state.cursor+1
        processed = processed+1
        if item then
            local ok = pcall(index_item,item)
            if not ok then state.failures = state.failures+1 end
            if state.previous_index then pcall(index_item,item,state.previous_index) end
        end
        if dfhack.getTickCount() >= deadline then break end
    end
    state.scanned = state.cursor
    if state.cursor >= #items and state.artifact_cursor >= #artifacts and state.previous_index then
        state.previous_index = nil
        state.completed_at = dfhack.getTickCount()
    end
end

local function update_index()
    if not permitted() then return end
    local ok,err=pcall(scan_index)
    if not ok then state.error=tostring(err);state.failures=state.failures+1 end
end

local function current_renderer()
    return df.global.enabler.renderer
end

local function render(index)
    local supported,missing=host.available(dfhack)
    if not supported then state.error='Missing '..missing;return end
    local now=dfhack.getTickCount()
    state.render_cache=state.render_cache or {}
    local ok,n=pcall(host.draw,dfhack,state.render_cache,index or state.previous_index or state.index,
        core,config,now,df.global.gps,current_renderer)
    if ok then
        state.last_spans,state.last_ms=n,dfhack.getTickCount()-now
        state.draw_error=nil
    else
        state.draw_error=tostring(n)
        clear_render_cache()
    end
end

NameColors = defclass(NameColors, overlay.OverlayWidget)
NameColors.ATTRS{
    desc='White-first item quality colors, with a bright rainbow cycle for artifacts.',
    default_enabled=true,
    viewscreens='all', fullscreen=true, frame={w=0,h=0},
    overlay_onupdate_max_freq_seconds=0.10,
}

function NameColors:overlay_onenable()
    state.enabled=true
    sync()
    dfhack.screen.invalidate()
end

function NameColors:overlay_ondisable()
    state.enabled=false
    sync()
    clear_render_cache()
    dfhack.screen.invalidate()
end

function NameColors:overlay_onupdate()
    sync()
    update_index()
end

function NameColors:onRenderFrame()
    if view or not state.enabled or not dfhack.isWorldLoaded() or not permitted() then return end
    local ok,active=pcall(map_context)
    if ok and active then render() end
end

OVERLAY_WIDGETS = {names=NameColors}

dfhack.onStateChange.quality_colors = function(code)
    if code==SC_VIEWSCREEN_CHANGED then clear_render_cache();return end
    if code==SC_WORLD_LOADED or code==SC_WORLD_UNLOADED or
        code==SC_MAP_LOADED or code==SC_MAP_UNLOADED then
        state.map_unloaded=code==SC_MAP_UNLOADED
        reset_index()
        clear_render_cache()
        state.previous_index,state.completed_at,state.error=nil,nil,nil
        if code==SC_MAP_LOADED then connect();update_index() end
    end
end

Preview = defclass(Preview, gui.ZScreenModal)
Preview.ATTRS{focus_path='quality-colors/preview'}

function Preview:init()
    self.sample_index = core.new_index()
    local names = {'iron sword','-iron sword-','+iron sword+','*iron sword*',
        string.char(240)..'iron sword'..string.char(240),
        string.char(15)..'iron sword'..string.char(15),'Uristathol, The Crimson Legend'}
    local text = {'White > green > blue > purple > gold > red.\n'..
        'Artifact: bright rainbow; blink off uses its static palette color.\n\n'}
    for q=0,6 do
        core.add_name(self.sample_index,names[q+1],q)
        text[#text+1] = ('%d  %-16s  %s\n\n'):format(q,LABELS[q],names[q+1])
    end
    text[#text+1] = '\nEsc / right click: close. No world or items are changed.'
    self:addviews{widgets.Window{
        frame={w=78,h=24,l=2,t=5}, frame_title='RPG Quality Grades (Color)', resizable=false,
        subviews={widgets.Label{frame={t=1,l=2},text=table.concat(text),text_pen=COLOR_WHITE}},
    }}
end

function Preview:onRender()
    Preview.super.onRender(self)
    render(self.sample_index)
end

function Preview:onDismiss() view = nil; clear_render_cache() end

function self_test()
    assert(core.validate_palette(config.palette))
    local index = core.new_index()
    for q=0,6 do
        local name = 'test item '..q
        core.add_name(index,name,q)
        local spans = core.find_spans(name,index,{markers=false})
        assert(#spans == 1 and spans[1].quality == q,'Missing quality '..q)
    end
    assert(core.quality_of{flags={artifact=true},getQuality=function() return 5 end} == 6)
    core.add_name(index,'ambiguous item',0)
    core.add_name(index,'ambiguous item',5)
    assert(#core.find_spans('ambiguous item',index,{markers=false}) == 0)
    local a = core.artifact_color(config.palette[6],0,2400)
    local b = core.artifact_color(config.palette[6],1200,2400)
    assert(a[1] ~= b[1] and a[1] > 0)
    print('quality-colors: self-test PASS (7 qualities, unique colors, artifact priority, ambiguity, rainbow).')
end

local function print_palette()
    for q=0,6 do
        local c = config.palette[q]
        print(('%d %-16s #%02X%02X%02X'):format(q,LABELS[q],c[1],c[2],c[3]))
    end
    print('Artifact animation uses a rainbow independently of palette 6; blink off uses its static color.')
end

local function inspect()
    if not map_context() then qerror('Select an item or unit on a loaded map.') end
    local item=dfhack.gui.getSelectedItem(true)
    local unit=not item and dfhack.gui.getSelectedUnit(true)
    local pens=host.palette(config.palette,core.default_palette())
    local function show(obj)
        local q=selected_quality(obj)
        local color=host.color(pens,q,config,dfhack.getTickCount())
        local name=dfhack.items.getReadableDescription(obj)
        dfhack.color(color)
        print(('%s  %s'):format(LABELS[q],name))
        dfhack.color(COLOR_RESET)
    end
    if item then show(item)
    elseif unit then
        for _,v in ipairs(unit.inventory) do if v.item then show(v.item) end end
    else qerror('Select an item or unit first.') end
end

local function main(args)
    local cmd = args[1] or 'status'
    if dfhack_flags.enable then cmd = dfhack_flags.enable_state and 'enable' or 'disable' end
    if cmd == 'enable' or cmd == 'disable' then
        enable(cmd=='enable')
        print('quality-colors: '..cmd..'d')
    elseif cmd == 'status' then
        local supported,missing=host.available(dfhack)
        print(('RPG Quality Grades (Color) %s | %s | AnvilWeave %s'):format(
            VERSION,state.enabled and 'enabled' or 'disabled',state.bridge and state.bridge.state or state.integration))
        print(supported and 'DFHack screen palette (16 colors)' or ('Missing '..missing))
        if state.error or state.draw_error then print(state.error or state.draw_error) end
        print(('Indexed %d items / %d names; last frame: %d matches, %d ms; indexing errors: %d'):format(
            state.scanned,state.index.count,state.last_spans,state.last_ms,state.failures))
        print(('Artifact animation: %s, %d ms cycle'):format(
            config.blink and 'rainbow (independent of palette 6)' or 'off (static palette 6)',config.period_ms))
    elseif cmd == 'inspect' then
        inspect()
    elseif cmd == 'palette' then print_palette()
    elseif cmd == 'set' then
        local q, hex = tonumber(args[2]), args[3] and args[3]:gsub('^#','')
        if not q or q%1 ~= 0 or q < 0 or q > 6 or not hex or
            #hex ~= 6 or hex:find('[^%x]') then qerror('Usage: quality-colors set <0..6> <RRGGBB>') end
        local rgb = {tonumber(hex:sub(1,2),16),tonumber(hex:sub(3,4),16),tonumber(hex:sub(5,6),16)}
        local candidate = normalize_config(config)
        candidate.palette[q] = rgb
        local ok, err = core.validate_palette(candidate.palette)
        if not ok then qerror(err) end
        save_config(candidate)
        dfhack.screen.invalidate()
        print_palette()
    elseif cmd == 'blink' then
        local candidate = normalize_config(config)
        if args[2] == 'on' or args[2] == 'off' then candidate.blink = args[2] == 'on'
        elseif args[2] == 'period' then
            local n = tonumber(args[3])
            if not n or n%1 ~= 0 or n < 400 or n > 5000 then
                qerror('Animation cycle must be an integer from 400 to 5000 ms.')
            end
            candidate.period_ms = n
        else qerror('Usage: quality-colors blink on|off|period <400..5000>') end
        save_config(candidate)
        dfhack.screen.invalidate()
        print(('Artifact animation: %s, %d ms cycle'):format(
            config.blink and 'rainbow (independent of palette 6)' or 'off (static palette 6)',config.period_ms))
    elseif cmd == 'refresh' then
        reset_index(); state.previous_index=nil; state.completed_at=nil
        update_index()
        print('quality-colors: rebuilding the item name index incrementally.')
    elseif cmd == 'preview' then
        if view then view:raise() else view=Preview{}:show() end
    elseif cmd == 'self-test' then self_test()
    else
        print('quality-colors enable|disable|status|refresh|palette|set <0..6> <RRGGBB>')
        print('quality-colors blink on|off|period <400..5000> | preview | inspect | self-test')
    end
end

-- Discard old generic artifact aliases when reloading an earlier script.
if state.index_schema ~= INDEX_SCHEMA or not state.index.names then
    reset_index()
    state.previous_index, state.completed_at = nil,nil
    state.index_schema = INDEX_SCHEMA
    clear_render_cache()
end
if overlay.get_state().db[WIDGET] then state.enabled = overlay.isOverlayEnabled(WIDGET) end
connect()

if not dfhack_flags.module then main(args) end
