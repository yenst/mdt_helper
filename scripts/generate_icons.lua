-- Run lua5.1 scripts/generate_icons.lua from the repository root.
-- Match the round-ended strokes of our other add-ons on a 16-unit grid.
-- All glyphs are white with straight alpha so the game can tint them.
local function stroke(points, width)
    local radius2 = ((width or 1.65) / 2)^2
    return function(x, y)
        for i = 1, #points - 2, 2 do
            local dx, dy = points[i+2] - points[i], points[i+3] - points[i+1]
            local u, v = x - points[i], y - points[i+1]
            local t = math.max(0, math.min(1, (u*dx + v*dy)/(dx*dx + dy*dy)))
            if (u - t*dx)^2 + (v - t*dy)^2 <= radius2 then return true end
        end
    end
end

local function circle(cx, cy, radius, hole)
    return function(x, y)
        local d = (x-cx)^2 + (y-cy)^2
        return d <= radius^2 and (not hole or d >= hole^2)
    end
end

local function eye(x, y)
    local edge = 4.65 * (1 - ((x-8)/7.6)^2)
    local dist = math.abs(y-8)
    return (edge >= dist and dist >= edge-1.6) or (x-8)^2 + (y-8)^2 < 2.1^2
end

local icons = {
    prev = {stroke({10.5, 2.75, 5.25, 8, 10.5, 13.25}, 2.3)},
    next = {stroke({5.5, 2.75, 10.75, 8, 5.5, 13.25}, 2.3)},
    collapse = {stroke({2.5, 10.5, 8, 5.25, 13.5, 10.5}, 2)},
    expand = {stroke({2.5, 5.5, 8, 10.75, 13.5, 5.5}, 2)},
    share = {stroke({12.25, 3, 3.5, 8, 12.25, 13}, 1.8),
        circle(3.5, 8, 2.55), circle(12.25, 3, 2.4), circle(12.25, 13, 2.4)},
    map = {stroke({1.5, 4, 6, 1.75, 10, 4, 14.5, 1.75, 14.5, 12, 10, 14.25, 6, 12, 1.5, 14.25, 1.5, 4}),
        stroke({6, 2, 6, 12}, 1.4), stroke({10, 4, 10, 14}, 1.4)},
    play = {function(x, y) return x >= 3.5 and x <= 14.35 and math.abs(y-8) < (14.35-x)*0.61 end},
    pause = {stroke({5, 3.25, 5, 12.75}, 3.4), stroke({11, 3.25, 11, 12.75}, 3.4)},
    pin = {function(x, y)
        if y >= 7.8 then return y <= 15.1 and math.abs(x-8) <= (15.1-y)*0.70 end
        return (x-8)^2 + (y-5.8)^2 <= 5.5^2 and (x-8)^2 + (y-5.8)^2 >= 2.15^2
    end},
    settings = {stroke({1.75, 3.25, 14.25, 3.25}), circle(5.5, 3.25, 2.05),
        stroke({1.75, 8, 14.25, 8}), circle(10.5, 8, 2.05),
        stroke({1.75, 12.75, 14.25, 12.75}), circle(5.5, 12.75, 2.05)},
    check = {stroke({2, 8.25, 6, 12.25, 14, 3.75}, 2.4)},
    boss = {stroke({3.75, 11, 1.5, 4.75, 5.5, 7, 8, 2, 10.5, 7, 14.5, 4.75, 12.25, 11, 3.75, 11}),
        stroke({4.25, 14, 11.75, 14})},
    route = {circle(3.5, 3, 2.45), circle(12.5, 13, 2.45),
        stroke({3.5, 3, 12, 3, 13.5, 4.5, 13.5, 6.5, 12, 8, 4, 8, 2.5, 9.5, 2.5, 11.5, 4, 13, 12.5, 13}, 1.85)},
    nearby = {eye},
    hidden = {function(x, y) return math.abs(x-y) > 3.2 and eye(x, y) end,
        stroke({2, 2, 14, 14}, 1.8)},
    close = {stroke({3, 3, 13, 13}, 2), stroke({13, 3, 3, 13}, 2)},
    plus = {stroke({2.5, 8, 13.5, 8}, 2), stroke({8, 2.5, 8, 13.5}, 2)},
    minus = {stroke({2.5, 8, 13.5, 8}, 2)},
    fit = {stroke({2, 5.5, 2, 2, 5.5, 2}), stroke({10.5, 2, 14, 2, 14, 5.5}),
        stroke({2, 10.5, 2, 14, 5.5, 14}), stroke({10.5, 14, 14, 14, 14, 10.5}), circle(8, 8, 1.9)},
    resize = {stroke({3, 13.5, 13.5, 3}, 2), stroke({9, 13.5, 13.5, 9}, 2)},
    warning = {stroke({8, 1.65, 15, 14, 1, 14, 8, 1.65}, 1.55),
        stroke({8, 6, 8, 9.1}, 1.8), circle(8, 11.6, 0.94)},
    tracking = {stroke({1.5, 8, 4.5, 8, 6.75, 2, 9.75, 14, 11.5, 8, 14.5, 8}, 1.8)},
}

local size, samples = 64, 4
for name, shapes in pairs(icons) do
    local f = assert(io.open("MDTHelper/Media/Icons/" .. name .. ".tga", "wb"))
    -- Uncompressed BGRA with a bottom-left origin and 8 bits of alpha.
    f:write(string.char(0,0,2, 0,0,0,0,0, 0,0,0,0, size,0,size,0,32,8))
    for y = size-1, 0, -1 do
        for x = 0, size-1 do
            local covered = 0
            for sy = 0, samples-1 do
                for sx = 0, samples-1 do
                    local u = (x + (sx + 0.5)/samples) * 16/size
                    local v = (y + (sy + 0.5)/samples) * 16/size
                    for _, shape in ipairs(shapes) do
                        if shape(u, v) then covered = covered + 1; break end
                    end
                end
            end
            f:write(string.char(255,255,255,math.floor(255*covered/samples^2 + 0.5)))
        end
    end
    assert(f:close())
end
