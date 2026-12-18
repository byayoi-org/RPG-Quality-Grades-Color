-- Pure Lua matching and RGB operations. No game state is modified here.
--@ module = true
local M = {}
local MARKERS = { [45]=1, [43]=2, [42]=3, [240]=4, [15]=5 }
local NON_WORD = { [15]=true, [174]=true, [175]=true, [240]=true }
local DEFAULTS = {
    [0]={243,244,246}, [1]={74,222,128}, [2]={96,165,250},
    [3]={192,132,252}, [4]={251,191,36}, [5]={248,113,113},
    [6]={34,211,238},
}
local LEGACY_DEFAULTS = {
    [0]={156,163,175}, [1]={243,244,246}, [2]={74,222,128},
    [3]={96,165,250}, [4]={192,132,252}, [5]={251,191,36},
    [6]={248,113,113},
}

function M.default_palette()
    local out = {}
    for q=0,6 do out[q] = {table.unpack(DEFAULTS[q])} end
    return out
end

function M.is_legacy_default_palette(palette)
    if type(palette) ~= 'table' then return false end
    for q=0,6 do
        local rgb = palette[q]
        if type(rgb) ~= 'table' or #rgb ~= 3 then return false end
        for channel=1,3 do if rgb[channel] ~= LEGACY_DEFAULTS[q][channel] then return false end end
    end
    return true
end

function M.validate_palette(palette)
    if type(palette) ~= 'table' then return nil, 'Palette must be a table of seven RGB colors.' end
    local seen = {}
    for q=0,6 do
        local rgb = palette[q]
        if type(rgb) ~= 'table' or #rgb ~= 3 then
            return nil, 'Each of the seven qualities needs three RGB values.'
        end
        for _,v in ipairs(rgb) do
            if type(v) ~= 'number' or v % 1 ~= 0 or v < 0 or v > 255 then
                return nil, 'RGB values must be integers between 0 and 255.'
            end
        end
        local key = ('%d,%d,%d'):format(table.unpack(rgb))
        if seen[key] then return nil, 'Every quality must have a different color.' end
        seen[key] = true
    end
    return true
end

function M.quality_of(item)
    if item.flags and item.flags.artifact then return 6 end
    local q = tonumber(item:getQuality()) or 0
    if q < 0 or q > 6 then return 0 end
    return math.floor(q)
end

function M.new_index()
    return {trie={}, names={}, count=0, revision=0}
end

function M.add_name(index, name, quality)
    if type(name) ~= 'string' or #name < 3 or quality < 0 or quality > 6 then return end
    local node = index.trie
    name = name:lower()
    for i=1,#name do
        local b = name:byte(i)
        node[b] = node[b] or {}
        node = node[b]
    end
    if node.quality == nil then
        node.quality = quality
        index.names[name] = quality
        index.count = index.count + 1
        index.revision = index.revision + 1
    elseif node.quality ~= false and node.quality ~= quality then
        node.quality = false -- ambiguous names must never guess a quality
        index.names[name] = false
        index.revision = index.revision + 1
    end
end

local function is_word(byte)
    return byte and not NON_WORD[byte] and
        (byte >= 128 or byte >= 48 and byte <= 57 or
         byte >= 65 and byte <= 90 or byte >= 97 and byte <= 122 or byte == 95)
end

local function has_letters(text)
    for i=1,#text do
        local b = text:byte(i)
        if b >= 65 and b <= 90 or b >= 97 and b <= 122 or
            b >= 128 and not NON_WORD[b] then return true end
    end
    return false
end

local function contains_inner_pair(text)
    for i=1,#text-2 do
        local b = text:byte(i)
        if MARKERS[b] then
            local j = text:find(string.char(b), i+2, true)
            if j and has_letters(text:sub(i+1,j-1)) then return true end
        end
    end
    return false
end

local function marker_spans(text)
    local out = {}
    for i=1,#text-3 do
        local b = text:byte(i)
        local quality = MARKERS[b]
        if quality then
            local j = text:find(string.char(b), i+2, true)
            local bounded = j and not is_word(text:byte(i-1)) and not is_word(text:byte(j+1))
            if j and not bounded then
                -- DF wear wraps the entire decorated description in x / X / XX.
                local wear = text:sub(1,i-1):match('([xX]+)$')
                bounded = wear and #wear <= 2 and text:sub(j+1,j+#wear) == wear and
                    not is_word(text:byte(i-#wear-1)) and not is_word(text:byte(j+#wear+1))
            end
            if j and j-i <= 240 and bounded then
                local inside = text:sub(i+1,j-1)
                local plain = inside:gsub('[%z\1-\31]', ''):lower()
                if has_letters(inside) and not contains_inner_pair(inside) and
                    not inside:find(string.char(174),1,true) and
                    not inside:find(string.char(175),1,true) and
                    plain ~= 'paused' and plain ~= 'unpaused' and plain ~= 'trained' then
                    out[#out+1] = {first=i, last=j, quality=quality, marker=true}
                end
            end
        end
    end
    return out
end

-- Offsets are inclusive byte positions in one row of game text (CP437).
function M.find_spans(text, index, options)
    options = options or {}
    local exact, blocked, lower = {}, {}, text:lower()
    local i = 1
    while i <= #text do
        local node = index and index.trie
        local best
        if node and not is_word(text:byte(i-1)) then
            for j=i,#text do
                node = node[lower:byte(j)]
                if not node then break end
                if node.quality ~= nil and not is_word(text:byte(j+1)) then
                    -- A longer ambiguous name also blocks shorter matches.
                    best = {first=i, last=j, quality=node.quality}
                end
            end
        end
        if best then
            if best.quality ~= false then exact[#exact+1] = best
            else blocked[#blocked+1] = best end
            i = best.last + 1
        else
            i = i + 1
        end
    end
    if options.markers == false then return exact end
    for _,span in ipairs(marker_spans(text)) do
        local overlap = false
        for _,ambiguous in ipairs(blocked) do
            if span.first <= ambiguous.last and span.last >= ambiguous.first then
                overlap = true
                break
            end
        end
        if not overlap then
            for _,existing in ipairs(exact) do
                if span.first <= existing.last and span.last >= existing.first then
                    overlap = true
                    -- A true item match wins over improvement/wear symbols.
                    if span.first <= existing.first and span.last >= existing.last and
                        existing.quality == span.quality then
                        existing.first, existing.last = span.first, span.last
                    elseif existing.quality == 0 and span.first < existing.first and
                        span.last > existing.last and
                        not text:sub(span.first,span.last):find(string.char(174),1,true) then
                        if options.require_index then
                            existing.quality = false
                        else
                            existing.quality = span.quality
                            existing.first,existing.last = span.first,span.last
                        end
                    end
                    break
                end
            end
        end
        if not overlap and not options.require_index then exact[#exact+1] = span end
    end
    if options.require_index then
        local count = 0
        for _,span in ipairs(exact) do
            if span.quality ~= false then count=count+1; exact[count]=span end
        end
        for j=count+1,#exact do exact[j]=nil end
    end
    table.sort(exact, function(a,b) return a.first < b.first end)
    return exact
end

function M.artifact_color(_static_rgb, now_ms, period_ms)
    -- Animated artifacts have their own bright HSV cycle. The configurable
    -- artifact palette color is used only while animation is switched off.
    local phase = (now_ms % period_ms)/period_ms
    local hue = (0.5+phase)%1
    local value = 0.78+0.22*(1-math.cos(2*math.pi*phase))/2
    local hs = hue*6
    local sector = math.floor(hs)
    local fraction = hs-sector
    local p = value*(1-0.8)
    local q = value*(1-0.8*fraction)
    local t = value*(1-0.8*(1-fraction))
    local r,g,b
    if sector == 0 then r,g,b = value,t,p
    elseif sector == 1 then r,g,b = q,value,p
    elseif sector == 2 then r,g,b = p,value,t
    elseif sector == 3 then r,g,b = p,q,value
    elseif sector == 4 then r,g,b = t,p,value
    else r,g,b = value,p,q end
    return {math.floor(r*255+0.5),math.floor(g*255+0.5),math.floor(b*255+0.5)}
end

-- reqscript returns the script environment; require returns this return value.
if dfhack_flags then core = M end
return M
