-- FengDeck. Uses only public Hyprland 0.56 Lua configuration interfaces.
local root = debug.getinfo(1, "S").source:sub(2):match("^(.*)/[^/]+$") or "."
local geometry = dofile(root .. "/geometry.lua")
local TAG = "fengdeck_owned_v1"
local M = {tag = TAG}
local decks, pending = {}, {}
local installed, queued, running = false, false, false
local options
local function id(w) return w and w.stable_id end
local function wid(w) return w and w.workspace and w.workspace.id end
local function marked(w)
    for _, t in ipairs(w.tags or {}) do if t == TAG then return true end end
    return false
end
local function tag(w, sign)
    return hl.dispatch(hl.dsp.window.tag({window=w, tag=sign .. TAG}))
end
local function float(w, action)
    return hl.dispatch(hl.dsp.window.float({window=w, action=action}))
end
local function z(w, mode)
    return hl.dispatch(hl.dsp.window.alter_zorder({window=w, mode=mode}))
end
local function resize(w, x, y)
    return hl.dispatch(hl.dsp.window.resize({window=w, x=x, y=y}))
end
local function move(w, x, y)
    return hl.dispatch(hl.dsp.window.move({window=w, x=x, y=y}))
end
local function notify(s)
    if options and options.notify then
        hl.notification.create({text="Cascade · " .. s, timeout=2600})
    end
end

local function eligible(w)
    return w.mapped and not w.hidden and w.accepts_input and not w.pinned
        and not w.group and not w.swallowing and w.fullscreen == 0
        and (not options.filter or options.filter(w))
end

local function remove(a, x)
    for i=#a,1,-1 do if a[i]==x then table.remove(a,i) end end
end
local function promote(deck, x)
    if deck.depth[#deck.depth] ~= x then
        remove(deck.depth, x)
        deck.depth[#deck.depth+1] = x
    end
end
local function restore(w)
    local x = id(w)
    if not x or not w.mapped then return true end
    if w.fullscreen ~= 0 or w.pinned or w.group then
        pending[x] = true
        return false
    end
    if w.floating then float(w, "unset") end
    if w.floating then pending[x] = true; return false end
    tag(w, "-")
    pending[x] = nil
    return true
end

local function collect()
    local all = {}
    for _, w in ipairs(hl.get_windows()) do if w.mapped and id(w) then all[id(w)] = w end end
    return all
end

local function sync()
    local all = collect()
    local active = hl.get_active_window()
    for x in pairs(pending) do
        if all[x] then restore(all[x]) else pending[x] = nil end
    end
    -- Reconcile departures before admissions. A card carried into another
    -- running deck stays floating, avoiding a transient tile and extra resize.
    local transfers = {}
    for wsid, deck in pairs(decks) do
        for _, x in ipairs(deck.ring) do
            local w = all[x]
            if not w or wid(w) ~= wsid then
                transfers[#transfers+1] = {source=deck, id=x, w=w}
            end
        end
    end
    for _, t in ipairs(transfers) do
        local deck, x, w = t.source, t.id, t.w
        local destination = w and decks[wid(w)]
        local state = deck.cards[x]
        deck.cards[x] = nil
        remove(deck.depth, x)
        remove(deck.ring, x)
        if destination then
            destination.cards[x] = state
            destination.ring[#destination.ring+1] = x
            table.insert(destination.depth, 1, x)
            if eligible(w) and w.floating then z(w, "bottom") end
        elseif w then
            restore(w)
        end
    end

    for wsid, deck in pairs(decks) do
        local additions = {}
        local monitor
        for x, w in pairs(all) do
            if wid(w) == wsid then
                monitor = w.monitor or monitor
                if not deck.cards[x] and not pending[x] and not w.floating and eligible(w) then
                    additions[#additions+1] = x
                end
            end
        end
        table.sort(additions, function(a,b) return tostring(a)<tostring(b) end)
        for _, x in ipairs(additions) do
            local w = all[x]
            tag(w, "+")
            if marked(w) then
                float(w, "set")
                if w.floating then
                    deck.cards[x] = {}
                    deck.ring[#deck.ring+1] = x
                    table.insert(deck.depth, 1, x)
                    z(w, "bottom")
                else
                    tag(w, "-")
                end
            end
        end

        local ax = id(active)
        if wid(active) == wsid and ax and deck.cards[ax] and eligible(active) then
            promote(deck, ax)
            z(active, "top")
        end
        if monitor then
            local order = {}
            for _, x in ipairs(deck.depth) do
                if eligible(all[x]) and all[x].floating then order[#order+1] = x end
            end
            for i, box in ipairs(geometry.slots(geometry.work_area(monitor), #order)) do
                local x = order[i]
                local w, state = all[x], deck.cards[x]
                if state.w ~= box.w or state.h ~= box.h then
                    if w.size.x ~= box.w or w.size.y ~= box.h then resize(w, box.w, box.h) end
                    state.w, state.h = box.w, box.h
                end
                if w.at.x ~= box.x or w.at.y ~= box.y then move(w, box.x, box.y) end
            end
        end
    end
end

local function flush()
    queued = false
    if running then return end
    running = true
    local ok, err = pcall(sync)
    running = false
    if not ok then print("FengDeck: " .. tostring(err)) end
end
local function later()
    if next(decks) == nil and next(pending) == nil then return end
    if queued or running then return end
    queued = true
    hl.timer(flush, {timeout=16, type="oneshot"})
end
local function current()
    local s = hl.get_active_special_workspace()
    if s and s.id then return nil end
    local w = hl.get_active_workspace()
    if w and not w.special then return w.id end
end

function M.active(wsid)
    wsid = wsid or current()
    return wsid ~= nil and decks[wsid] ~= nil
end

function M.start()
    local wsid = current()
    if not wsid then return false end
    if decks[wsid] then return true end
    decks[wsid] = {cards={}, ring={}, depth={}}
    flush()
    notify("on")
    return true
end
function M.stop(wsid)
    wsid = wsid or current()
    if not wsid or not decks[wsid] then return 0 end
    local deck, all = decks[wsid], collect()
    decks[wsid] = nil
    local count = 0
    for _, x in ipairs(deck.ring) do
        if all[x] and not restore(all[x]) then count = count + 1 end
    end
    notify(count > 0 and "off · waiting for fullscreen, pin or group to end" or "off")
    return count
end
function M.stop_all()
    local ids, blocked = {}, 0
    for wsid in pairs(decks) do ids[#ids+1] = wsid end
    for _, wsid in ipairs(ids) do blocked = blocked + M.stop(wsid) end
    return blocked
end
function M.recover()
    M.stop_all()
    local blocked = 0
    for _, w in pairs(collect()) do
        if marked(w) and not restore(w) then blocked = blocked + 1 end
    end
    return blocked
end
function M.toggle()
    local wsid = current()
    if not wsid then return false end
    if decks[wsid] then M.stop(wsid); return false end
    return M.start()
end
function M.cycle(direction)
    local wsid = current()
    local deck = wsid and decks[wsid]
    if not deck then return false end
    local all, ring = collect(), {}
    for _, w in pairs(all) do
        if wid(w)==wsid and w.fullscreen ~= 0 then return false end
    end
    local active = hl.get_active_window()
    local ax, index = id(active), nil
    for _, x in ipairs(deck.ring) do
        if all[x] and wid(all[x]) == wsid and eligible(all[x]) then
            ring[#ring+1]=x
            if x==ax then index=#ring end
        end
    end
    if #ring == 0 then return false end
    local back = direction == -1
    local n = index and ((index - 1 + (back and -1 or 1)) % #ring + 1)
      or (back and #ring or 1)
    local w = all[ring[n]]
    hl.dispatch(hl.dsp.focus({window=w}))
    if id(hl.get_active_window()) ~= ring[n] then return false end
    z(w, "top")
    later()
    return true
end
function M.status()
    local slots = 0
    for _ in pairs(decks) do slots = slots + 1 end
    local delayed = 0
    for _ in pairs(pending) do delayed = delayed + 1 end
    return slots, delayed
end

function M.setup(opts)
    if installed then return M end
    installed, options = true, opts or {}
    -- Hovering a card must not promote it even on focus-follows-mouse setups.
    -- A normal click still goes through the compositor's native input path.
    hl.window_rule({name="fengdeck-input", match={tag=TAG},
        no_follow_mouse=true, focus_on_activate=false})
    for _, event in ipairs({"window.open","window.close","window.destroy","window.active",
        "window.move_to_workspace","window.fullscreen","window.pin","workspace.active",
        "workspace.move_to_monitor","monitor.layout_changed"}) do
        hl.on(event, later)
    end
    hl.on("workspace.removed", function(w) if w and w.id then decks[w.id]=nil end end)
    -- 0.56.2 has no config.unload event. The static ownership tag is a recovery
    -- marker across reload, provided this module is still included.
    hl.on("config.reloaded", function()
        if next(decks) == nil then M.recover() end
    end)
    local keys = options.keys or {}
    if keys.toggle then hl.bind(keys.toggle, function() M.toggle() end) end
    if keys.next then hl.bind(keys.next, function() M.cycle(1) end) end
    if keys.prev then hl.bind(keys.prev, function() M.cycle(-1) end) end
    return M
end

return M
