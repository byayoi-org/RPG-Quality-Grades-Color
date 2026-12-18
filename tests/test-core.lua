-- From the repository root, run lua tests/test-core.lua
local core = ...
if not core then
    if dfhack and dfhack.findScript('internal/quality-colors/core') then
        core = reqscript('internal/quality-colors/core').core
    elseif dfhack then
        core = require('quality-colors.core')
    else
        core = dofile('lua/quality-colors/core.lua')
    end
end

local passed, failed = 0, 0
local function eq(actual, expected, message)
    assert(actual == expected, (message or 'values differ') ..
        ': expected ' .. tostring(expected) .. ', got ' .. tostring(actual))
end

local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback)
    if ok then
        passed = passed + 1
        print('PASS ' .. name)
    else
        failed = failed + 1
        print('FAIL ' .. name .. '\n' .. err)
    end
end

local function index_of(entries)
    local index = core.new_index()
    for _, entry in ipairs(entries or {}) do
        core.add_name(index, entry[1], entry[2])
    end
    return index
end

local function spans(text, index, options)
    return core.find_spans(text, index or core.new_index(), options or {markers=true})
end

local function one_span(text, index, quality, needle, options)
    local found = spans(text, index, options)
    eq(#found, 1, 'number of matches in ' .. text)
    local span = found[1]
    eq(span.quality, quality, 'quality in ' .. text)
    assert(span.first >= 1 and span.last <= #text and span.last >= span.first,
        'span must use valid, inclusive Lua byte offsets')
    if needle then
        local start_at, end_at = text:find(needle, 1, true)
        assert(start_at, 'invalid test fixture')
        assert(span.first <= start_at and span.last >= end_at,
            'span must contain the complete item name')
    end
    return span
end

local markers = {'-', '+', '*', string.char(240), string.char(15)}
local left_imp, right_imp = string.char(174), string.char(175)

test('seven distinct palette colors', function()
    local palette = core.default_palette()
    local expected={'243,244,246','74,222,128','96,165,250','192,132,252',
        '251,191,36','248,113,113','34,211,238'}
    local seen = {}
    for quality=0,6 do
        local rgb = palette[quality]
        assert(type(rgb) == 'table', 'missing quality ' .. quality)
        for channel=1,3 do
            local value = rgb[channel]
            assert(type(value) == 'number' and value % 1 == 0 and
                value >= 0 and value <= 255, 'invalid RGB channel')
        end
        local key = table.concat(rgb, ',')
        eq(key,expected[quality+1],'white-first RPG grade '..quality)
        assert(not seen[key], 'qualities must have different colors')
        seen[key] = true
    end
    eq(core.validate_palette(palette), true, 'default palette validation')
end)

test('integer and floating-point representations cannot hide duplicate colors', function()
    local palette=core.default_palette()
    palette[1]={palette[0][1]+0.0,palette[0][2]+0.0,palette[0][3]+0.0}
    eq(core.validate_palette(palette),nil,'numerically identical RGB must be rejected')
end)

test('duplicate palette colors are rejected', function()
    local palette = core.default_palette()
    palette[6] = {palette[0][1], palette[0][2], palette[0][3]}
    local valid, err = core.validate_palette(palette)
    eq(valid, nil)
    assert(type(err) == 'string' and #err > 0, 'validation must explain the error')
end)

test('artifact rainbow follows HSV reference samples and never flashes black', function()
    local palette = core.default_palette()
    local period = 2400
    local first = core.artifact_color(palette[6], 0, period)
    local repeated = core.artifact_color(palette[6], period, period)
    eq(table.concat(first, ','), '40,199,199','HSV cyan starting phase')
    eq(table.concat(first, ','), table.concat(repeated, ','), 'rainbow periodicity')
    for _,sample in ipairs{{600,'136,45,227'},{1200,'255,51,51'},
        {1800,'136,227,45'},{-600,'136,227,45'}} do
        eq(table.concat(core.artifact_color(palette[6],sample[1],period),','),sample[2],'HSV reference')
    end
    local dominant,distinct={},{}
    for elapsed=0,period-1 do
        local rgb = core.artifact_color(palette[6], elapsed, period)
        distinct[table.concat(rgb,',')]=true
        local high,low=math.max(table.unpack(rgb)),math.min(table.unpack(rgb))
        assert(high>=199 and low>=39 and high-low>=150,'rainbow must remain bright and colorful')
        for channel=1,3 do if rgb[channel]==high then dominant[channel]=true end end
        for channel=1,3 do
            assert(rgb[channel]%1==0 and rgb[channel]>0 and rgb[channel]<=255)
        end
    end
    assert(dominant[1] and dominant[2] and dominant[3],'rainbow must cycle through all primary hues')
    local count=0; for _ in pairs(distinct) do count=count+1 end
    assert(count>100,'rainbow must contain many distinct colors')
    for elapsed=0,period,16 do
        local a=core.artifact_color(palette[6],elapsed,period)
        local b=core.artifact_color(palette[6],elapsed+16,period)
        for channel=1,3 do assert(math.abs(a[channel]-b[channel])<=14,'default cycle must change smoothly') end
    end
end)

test('rainbow animation is independent of the static artifact palette',function()
    eq(table.concat(core.artifact_color({1,2,3},600,2400),','),
        table.concat(core.artifact_color({250,240,230},600,2400),','))
    local palette = core.default_palette()
    core.artifact_color(palette[6], 600, 2400)
    eq(table.concat(palette[6], ','), '34,211,238', 'static color must not be mutated')
end)

test('every ordinary quality and Artifact enum is recognized', function()
    for quality=0,6 do
        local item = {flags={artifact=false}, getQuality=function() return quality end}
        eq(core.quality_of(item), quality)
    end
end)

test('artifact flag overrides base craftsmanship', function()
    for quality=0,5 do
        local item = {flags={artifact=true}, getQuality=function() return quality end}
        eq(core.quality_of(item), 6)
    end
end)

test('same quality duplicates retain the name', function()
    local index = index_of{{'iron sword', 3}, {'iron sword', 3}}
    one_span('iron sword', index, 3, 'iron sword', {markers=false})
end)

test('ambiguous names do not silently acquire another quality', function()
    for _, entries in ipairs{
        {{'iron sword', 0}, {'iron sword', 5}},
        {{'iron sword', 5}, {'iron sword', 0}},
        {{'iron sword', 0}, {'iron sword', 5}, {'iron sword', 5}},
    } do
        eq(#spans('iron sword', index_of(entries), {markers=false}), 0)
    end
end)

test('repeated ambiguous aliases do not invalidate the render cache', function()
    local index = index_of{{'iron sword', 0}, {'iron sword', 5}}
    local revision = index.revision
    assert(type(revision) == 'number', 'index must expose a revision counter')
    for _, quality in ipairs{0, 5, 0, 5} do
        core.add_name(index, 'iron sword', quality)
        eq(index.revision, revision, 'unchanged ambiguity must retain its revision')
    end
    eq(#spans('iron sword', index, {markers=false}), 0)
end)

test('all grades retain CP437 names and byte positions in a mixed row', function()
    local index, labels = core.new_index(), {}
    for quality=0,6 do
        local name = 'Item '..string.char(128+quality)..' name '..quality
        labels[#labels+1] = name
        core.add_name(index, name, quality)
        core.add_name(index, name:lower(), quality)
    end
    eq(index.count, 7)
    eq(index.revision, 7)
    local row = table.concat(labels, ' | ')
    local found = spans(row, index, {require_index=true})
    eq(#found, 7)
    for i,hit in ipairs(found) do
        eq(hit.quality, i-1)
        eq(row:sub(hit.first, hit.last), labels[i])
    end
end)

test('a newly ambiguous alias only invalidates its own match', function()
    local index = index_of{{'The Iron Legend',6},{'ordinary iron anvil',0}}
    local row = 'The Iron Legend | ordinary iron anvil'
    local before = spans(row,index,{require_index=true})
    eq(#before,2)
    core.add_name(index,'THE IRON LEGEND',5)
    core.add_name(index,'the iron legend',6)
    eq(index.count,2)
    eq(index.revision,3)
    eq(before[1].quality,6,'previously returned spans remain unchanged')
    one_span(row,index,0,'ordinary iron anvil',{require_index=true})
end)

test('ambiguous long names block marker-only fallback too', function()
    local index = index_of{{'iron sword',0},{'iron sword named Dawn',0},
        {'iron sword named Dawn',6}}
    for _,text in ipairs{'iron sword named Dawn','*iron sword named Dawn*',
        'x*iron sword named Dawn*x'} do
        eq(#spans(text,index),0,'ambiguous descriptions must never guess quality: '..text)
    end
    one_span('iron sword',index,0,'iron sword',{require_index=true})
end)

test('independent indexes cannot leak names or ambiguity across worlds', function()
    local a = index_of{{'ruby crown',6},{'iron sword',0}}
    local b = index_of{{'ruby crown',3},{'ruby crown',4}}
    local row = 'ruby crown | iron sword'
    eq(#spans(row,a,{require_index=true}),2)
    eq(#spans(row,b,{require_index=true}),0)
    one_span('ruby crown',a,6,'ruby crown',{require_index=true})
end)

test('short and missing names leave the index unchanged', function()
    local index = core.new_index()
    for _,invalid in ipairs{'', 'a', 'ab', false} do
        core.add_name(index, invalid, 3)
    end
    core.add_name(index,nil,2)
    eq(index.count,0)
    eq(index.revision,0)
end)

test('out-of-range craftsmanship falls back to ordinary', function()
    for _,value in ipairs{-1, 7, 'unknown'} do
        eq(core.quality_of{getQuality=function() return value end}, 0)
    end
end)

test('explicit craftsmanship marks override an ordinary alias', function()
    local index = index_of{{'iron sword', 0}}
    one_span('*iron sword*', index, 3, 'iron sword')
end)

test('indexed names respect complete word boundaries', function()
    local index = index_of{{'iron sword', 2}}
    one_span('(iron sword),', index, 2, 'iron sword', {markers=false})
    for _, text in ipairs{'myiron sword', 'iron swordfish', 'iron swords'} do
        eq(#spans(text, index, {markers=false}), 0, 'word boundary: ' .. text)
    end
end)

test('ordinary names can be identified without quality marks', function()
    one_span('ordinary iron anvil', index_of{{'ordinary iron anvil', 0}},
        0, 'ordinary iron anvil', {markers=false})
end)

test('all five CP437 quality marker pairs are recognized', function()
    for quality, mark in ipairs(markers) do
        local text = mark .. 'silver goblet' .. mark
        one_span(text, nil, quality, 'silver goblet')
    end
end)

test('animal training statuses are not marker-only item qualities', function()
    for _,mark in ipairs(markers) do
        for _,word in ipairs{'Trained','TRAINED','trained'} do
            eq(#spans(mark..word..mark),0,'non-item training status')
        end
    end
    one_span('*Trained*',index_of{{'*Trained*',6}},6,'Trained')
end)

test('improvement quality does not replace the inner item quality', function()
    local text = markers[5] .. left_imp .. '-iron sword-' .. right_imp .. markers[5]
    one_span(text, nil, 1, 'iron sword')
end)

test('wear and ordinary decorations do not introduce extra qualities', function()
    local item = '*copper axe*'
    for _, text in ipairs{
        '{' .. item .. '}',
        '(' .. item .. ')',
        'x' .. item .. 'x',
        'X' .. item .. 'X',
        'XX' .. item .. 'XX',
        left_imp .. item .. right_imp,
        string.char(17) .. item .. string.char(16),
    } do
        one_span(text, nil, 3, 'copper axe')
    end
end)

test('numeric ranges are not item names', function()
    eq(#spans('-10-'), 0)
    eq(#spans('temperature -10- degrees'), 0)
end)

test('markers can be disabled', function()
    eq(#spans('*silver goblet*', nil, {markers=false}), 0)
end)

test('live fallback requires item evidence for a material-quality wrapper', function()
    local name='cave spider silk dress'
    local wrapped=string.char(240)..name..string.char(240)
    local options={require_index=true}
    local index=core.new_index()
    eq(#spans(wrapped,index,options),0)
    core.add_name(index,name,0)
    eq(#spans(wrapped,index,options),0)
    core.add_name(index,wrapped,1)
    one_span(wrapped,index,1,wrapped,options)
end)

test('multiple items on one row keep their respective qualities', function()
    local text = 'iron anvil | +silver goblet+ | ' .. markers[5] ..
        'steel axe' .. markers[5] .. ' | The Burning Star'
    local index = index_of{{'iron anvil', 0}, {'The Burning Star', 6}}
    local found = spans(text, index)
    eq(#found, 4)
    local qualities = {0, 2, 5, 6}
    for position, span in ipairs(found) do
        eq(span.quality, qualities[position], 'mixed-row quality')
        if position > 1 then
            assert(found[position-1].last < span.first, 'matches must not overlap')
        end
    end
end)

test('name spans use byte offsets with non-ASCII prefixes', function()
    local prefix = string.char(195, 169) .. ' '
    local text = prefix .. 'iron sword'
    local span = one_span(text, index_of{{'iron sword', 2}}, 2,
        'iron sword', {markers=false})
    eq(span.first, #prefix + 1)
    eq(span.last, #text)
end)

test('only complete indexed item names are selected beside unrelated text', function()
    local index = index_of{{'iron anvil',0},{'ruby crown',6}}
    local row = 'Buy iron anvil | ruby crown   120'
    local options = {require_index=true}
    local found = spans(row,index,options)
    eq(#found,2)
    eq(row:sub(found[1].first,found[1].last),'iron anvil')
    eq(row:sub(found[2].first,found[2].last),'ruby crown')
    eq(#spans('Buy iron anv... | ruby cr...',index,options),0)
    eq(#spans('Buy *unrelated text* 120',index,options),0)
end)

test('fresh matches cannot inherit edits to earlier spans', function()
    local index = index_of{{'ruby crown',6}}
    local first = one_span('ruby crown',index,6)
    first.quality,first.first,first.last = 0,3,4
    local next_hit = one_span('ruby crown',index,6)
    eq(next_hit.first,1)
    eq(next_hit.last,10)
end)

print(('Quality Colors core: %d passed, %d failed'):format(passed, failed))
assert(failed == 0, ('Quality Colors core regression failures: %d'):format(failed))
return {passed=passed, failed=failed}
