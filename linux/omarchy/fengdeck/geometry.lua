-- Logical coordinates. Card size depends on work area, never on card count.
local M = {}
local function round(n) return math.floor(n + 0.5) end

function M.work_area(m)
    local w, h = m.width, m.height
    if (m.transform or 0) % 2 == 1 then w, h = h, w end
    local r = m.reserved or {}
    local l, t, rr, b = r.left or 0, r.top or 0, r.right or 0, r.bottom or 0
    return {
        x = m.x + l, y = m.y + t,
        w = round(w / m.scale - l - rr),
        h = round(h / m.scale - t - b),
    }
end

function M.slots(area, n)
    local margin = math.min(8, math.floor(math.min(area.w, area.h) * 0.012))
    local u, v = area.w - 2 * margin, area.h - 2 * margin
    -- Keep the front card near the lower-right work-area edge. Only the
    -- top/left stack strips consume space; size never depends on window count.
    local dx = math.floor(math.min(42, u * 0.04))
    local dy = math.floor(math.min(58, v * 0.07))
    local w, h = u - dx, v - dy
    local intervals = math.min(math.max(0, n-1), 3)
    local step_x = math.min(14, dx / math.max(1, intervals))
    local step_y = math.min(28, dy / math.max(1, intervals))
    local x = area.x + margin + dx - intervals * step_x
    local y = area.y + margin + dy - intervals * step_y
    local slots = {}
    for i=1,n do
        local p = math.max(0, intervals - (n-i))
        slots[i] = {x=round(x+p*step_x), y=round(y+p*step_y), w=w, h=h}
    end
    return slots
end

return M
