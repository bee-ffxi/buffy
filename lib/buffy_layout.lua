-- Where things go on screen. Pure math, no Ashita calls, so it can be tested offline.
local layout = {};

-- The vanilla lists, in menu units measured from the bottom right of the window.
-- Your party grows up from the bottom. The alliance lists have fixed tops.
local LIST_LEFT = 135;
local PARTY_BOTTOM = 42;
local PARTY_ROW = 20;
local ALLIANCE_TOPS = { 396, 294 };
local ALLIANCE_ROW = 16;

-- Gap in pixels between the icons and an attached distance number.
local DISTANCE_GAP = 5;
-- The number sits slightly above the top of its row so it lines up with the name.
local DISTANCE_RISE = 2;

-- Members 0-5 are your party, 6-11 the top alliance list, and 12-17 the one below it.
function layout.is_alliance(index)
    return index >= 6;
end

-- Where a member's row meets the edge of the list.
-- screen: { w, h, sx, sy }, the window size and the menu-to-window scale.
local function row_origin(cfg, screen, index, party_count)
    local x = screen.w - (LIST_LEFT * screen.sx);
    if (layout.is_alliance(index)) then
        local up = ALLIANCE_TOPS[math.floor(index / 6)] - ((index % 6) * ALLIANCE_ROW);
        return x + cfg.alliance.x, screen.h - (up * screen.sy) + cfg.alliance.y;
    end
    local up = PARTY_BOTTOM + ((party_count - 1 - index) * PARTY_ROW);
    return x, screen.h - (up * screen.sy);
end

function layout.icons(cfg, screen, index, party_count, count)
    local b = cfg.buffs;
    local x, y = row_origin(cfg, screen, index, party_count);
    local size = b.size;
    if (layout.is_alliance(index)) then
        size = cfg.alliance.size;
    else
        x, y = x + b.x, y + b.y;
    end

    local width = (count > 0) and ((count * size) + ((count - 1) * b.spacing)) or 0;
    if (not b.grow_right) then
        x = x - width;
    end
    return { x = x, y = y, w = width, size = size, step = size + b.spacing };
end

-- Returns x, y and whether x is the right edge (true) or left edge (false) of the text.
function layout.distance(cfg, screen, index, party_count, count)
    local d = cfg.distance;

    if (not d.attached) then
        local x, y = row_origin(cfg, screen, index, party_count);
        return x - DISTANCE_GAP + d.x, y - DISTANCE_RISE + d.y, true;
    end

    local row = layout.icons(cfg, screen, index, party_count, count);
    local y = row.y - DISTANCE_RISE + d.y;
    if (cfg.buffs.grow_right) then
        return row.x + row.w + DISTANCE_GAP + d.x, y, false;
    end
    return row.x - DISTANCE_GAP + d.x, y, true;
end

-- Attaches or detaches the distance number without it jumping on screen,
-- judged by a row that is showing `count` icons.
function layout.set_attached(cfg, screen, attached, count)
    local d = cfg.distance;
    local x1, y1 = layout.distance(cfg, screen, 0, 1, count);
    d.attached = attached;
    local x2, y2 = layout.distance(cfg, screen, 0, 1, count);
    d.x = d.x + (x1 - x2);
    d.y = d.y + (y1 - y2);
end

-- 0xAARRGGBB <-> { r, g, b, a } floats. Plain arithmetic, because bit ops return
-- negative numbers for opaque colors.
function layout.color_to_floats(c)
    return {
        (math.floor(c / 0x10000) % 256) / 255,
        (math.floor(c / 0x100) % 256) / 255,
        (c % 256) / 255,
        (math.floor(c / 0x1000000) % 256) / 255,
    };
end

function layout.floats_to_color(f)
    local function byte(v)
        return math.floor((math.max(0, math.min(1, v)) * 255) + 0.5);
    end
    return (byte(f[4]) * 0x1000000) + (byte(f[1]) * 0x10000) + (byte(f[2]) * 0x100) + byte(f[3]);
end

return layout;
