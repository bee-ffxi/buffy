-- The /buffy window, the preview party, and the boxes you drag to move things.
local imgui   = require('imgui');
local filters = require('lib.buffy_filters');
local layout  = require('lib.buffy_layout');

local FONTS = {
    'Arial', 'Calibri', 'Comic Sans MS', 'Consolas', 'Courier', 'Courier New', 'Impact',
    'Segoe UI', 'Tahoma', 'Trebuchet MS', 'Verdana',
};

-- Protect, Shell, Haste, Refresh, Regen, Blink, Stoneskin, Phalanx.
local PREVIEW = {
    party_count = 6,
    buffs = { 40, 41, 33, 43, 42, 36, 37, 116 },
    alliance_buffs = { 33, 40, 41, 43, 116 },
    distances = { 3.4, 7.9, 12.6, 18.2, 20.7, 5.1, 6.8, 9.3, 14.0, 17.7, 21.9, 4.2, 8.8, 10.5, 13.1, 19.6, 24.3 },
};

-- Text is not measured, so boxes around it are only roughly its size: this many times the
-- font size tall, and twice that wide.
local TEXT_LINE = 1.6;

local POSITION_RANGE = 200;

local HANDLE_FLAGS = bit.bor(ImGuiWindowFlags_NoDecoration, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoSavedSettings,
    ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoBringToFrontOnFocus, ImGuiWindowFlags_NoNav);

local config = {
    is_open = { false },
    preview = { true },
};
local buff_input = { '' };
local filter_message = '';

-- The preview party if it should be showing, otherwise nil.
function config.get_preview()
    return (config.is_open[1] and config.preview[1]) and PREVIEW or nil;
end

local function preview_count(cfg, buffs)
    return #filters.apply(buffs, cfg.exclusions, cfg.priority);
end

-- Widgets. Each returns true if the user changed the value.
local function checkbox(label, t, key)
    local v = { t[key] };
    if (imgui.Checkbox(label, v)) then
        t[key] = v[1];
        return true;
    end
    return false;
end

local function slider(label, t, key, min, max)
    local v = { t[key] };
    if (imgui.SliderInt(label, v, min, max)) then
        -- Ctrl+click typing can go past the ends of the slider.
        t[key] = math.max(min, math.min(max, v[1]));
        return true;
    end
    return false;
end

-- The sliders cover a short range so they stay precise. Typing a number or dragging the
-- boxes in the preview can go further.
local function position(t)
    local changed = false;
    for _, axis in ipairs({ 'x', 'y' }) do
        local v = { math.floor(t[axis] + 0.5) };
        if (imgui.SliderInt('Position ' .. axis:upper(), v, -POSITION_RANGE, POSITION_RANGE)) then
            t[axis] = v[1];
            changed = true;
        end
    end
    return changed;
end

local function color(label, t, key)
    local v = layout.color_to_floats(t[key]);
    if (imgui.ColorEdit4(label, v)) then
        t[key] = layout.floats_to_color(v);
        return true;
    end
    return false;
end

local function buffs_tab(cfg)
    local b = cfg.buffs;
    local changed = slider('Icon size', b, 'size', 6, 64);
    changed = slider('Spacing', b, 'spacing', 0, 20) or changed;
    changed = position(b) or changed;
    imgui.ShowHelp('Pixels from the default spot beside the party list.');
    changed = checkbox('Grow to the right', b, 'grow_right') or changed;
    imgui.ShowHelp('Off: extra buffs extend left, away from the party list. On: they extend right.');
    changed = checkbox('Show my own buffs', b, 'show_self') or changed;
    return changed;
end

local function distance_tab(cfg, screen)
    local d = cfg.distance;
    local changed = checkbox('Show distance', d, 'show');

    local attached = { d.attached };
    if (imgui.Checkbox('Follow the buffs', attached)) then
        layout.set_attached(cfg, screen, attached[1], preview_count(cfg, PREVIEW.buffs));
        changed = true;
    end
    imgui.ShowHelp('On: the number sits at the end of the icons and moves with them. Off: it stays in its own fixed column.');

    changed = position(d) or changed;
    changed = slider('Text size', d, 'font_height', 4, 48) or changed;
    if (imgui.BeginCombo('Font', d.font_family)) then
        for _, name in ipairs(FONTS) do
            if (imgui.Selectable(name, name == d.font_family)) then
                d.font_family = name;
                changed = true;
            end
        end
        imgui.EndCombo();
    end
    changed = checkbox('Bold', d, 'bold') or changed;
    changed = color('Color', d, 'color') or changed;
    changed = checkbox('Outline', d, 'outline') or changed;
    if (d.outline) then
        changed = color('Outline color', d, 'outline_color') or changed;
    end
    return changed;
end

local function alliance_tab(cfg)
    local a = cfg.alliance;
    local changed = checkbox('Show alliance buffs (guessed)', a, 'show_buffs');
    imgui.ShowHelp('The game does not send these, so Buffy watches for Haste, Refresh, Protect, Shell and Phalanx being cast'
        .. ' and starts a timer. It misses anything cast before you were in range, and an icon can stay up a while after the'
        .. ' buff is gone. Your Filters apply here too.');
    changed = checkbox('Show alliance distance', a, 'show_distance') or changed;
    changed = slider('Icon size', a, 'size', 6, 64) or changed;
    changed = slider('Text size', a, 'font_height', 4, 48) or changed;
    changed = position(a) or changed;
    imgui.ShowHelp('Moves the alliance buffs and distances together. Everything else follows the Buffs and Distance tabs.');
    return changed;
end

local function filter_list(title, list)
    imgui.Text(('%s (%d)'):format(title, #list));
    local removed = nil;
    if (imgui.BeginChild(title, { 0, 110 }, ImGuiChildFlags_Borders)) then
        for i, id in ipairs(list) do
            if (imgui.SmallButton(('x##%s%d'):format(title, id))) then
                removed = i;
            end
            imgui.SameLine();
            imgui.TextUnformatted(filters.buff_name(id));
        end
    end
    imgui.EndChild();
    if (removed ~= nil) then
        table.remove(list, removed);
        return true;
    end
    return false;
end

local function filters_tab(cfg)
    local target = nil;
    imgui.InputText('Buff name', buff_input, 64);
    if (imgui.Button('Hide it')) then
        target = cfg.exclusions;
    end
    imgui.SameLine();
    if (imgui.Button('Show it first')) then
        target = cfg.priority;
    end

    local changed = false;
    if (target ~= nil) then
        local id, name = filters.find_buff(buff_input[1]);
        if (id == nil) then
            filter_message = ('No buff is named "%s".'):format(buff_input[1]);
        elseif (filters.add(target, id)) then
            filter_message = ('Added %s.'):format(name);
            buff_input[1] = '';
            changed = true;
        else
            filter_message = ('%s is already on that list.'):format(name);
        end
    end
    imgui.TextUnformatted(filter_message);

    changed = filter_list('Hidden', cfg.exclusions) or changed;
    changed = filter_list('Shown first', cfg.priority) or changed;
    return changed;
end

-- A see-through box over part of the preview. Dragging it changes t.x and t.y.
local function drag_handle(id, tooltip, x, y, w, h, t)
    local changed = false;
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Always);
    imgui.SetNextWindowSize({ w, h }, ImGuiCond_Always);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 0, 0 });
    imgui.PushStyleVar(ImGuiStyleVar_WindowMinSize, { 1, 1 });
    imgui.PushStyleColor(ImGuiCol_WindowBg, { 0.3, 0.6, 1.0, 0.2 });
    if (imgui.Begin('##buffy_' .. id, nil, HANDLE_FLAGS)) then
        imgui.InvisibleButton('##grab', { w, h });
        if (imgui.IsItemActive()) then
            local delta = imgui.GetIO().MouseDelta;
            if (delta.x ~= 0 or delta.y ~= 0) then
                t.x = t.x + delta.x;
                t.y = t.y + delta.y;
                changed = true;
            end
        elseif (imgui.IsItemHovered()) then
            imgui.SetTooltip(tooltip);
        end
    end
    imgui.End();
    imgui.PopStyleColor(1);
    imgui.PopStyleVar(2);
    return changed;
end

-- One box around both alliance lists, covering whichever of icons and numbers are on.
local function alliance_handle(cfg, screen)
    local a = cfg.alliance;
    if (not a.show_buffs and not a.show_distance) then
        return false;
    end

    local count = a.show_buffs and preview_count(cfg, PREVIEW.alliance_buffs) or 0;
    local top = layout.icons(cfg, screen, 6, PREVIEW.party_count, count);
    local bottom = layout.icons(cfg, screen, 17, PREVIEW.party_count, count);
    local left, right, height = top.x, top.x + top.w, a.size;
    if (a.show_distance) then
        local line = a.font_height * screen.sy * TEXT_LINE;
        local x, _, right_edge = layout.distance(cfg, screen, 6, PREVIEW.party_count, count);
        left = math.min(left, right_edge and (x - (line * 2)) or x);
        right = math.max(right, right_edge and x or (x + (line * 2)));
        height = math.max(height, line);
    end
    return drag_handle('alliance', 'Drag to move the alliance buffs and distances', left, top.y,
        math.max(right - left, 20), (bottom.y - top.y) + height, a);
end

local function drag_handles(cfg, screen)
    local count = preview_count(cfg, PREVIEW.buffs);
    local last = PREVIEW.party_count - 1;

    local top = layout.icons(cfg, screen, cfg.buffs.show_self and 0 or 1, PREVIEW.party_count, count);
    local bottom = layout.icons(cfg, screen, last, PREVIEW.party_count, count);
    local changed = drag_handle('buffs', 'Drag to move the buffs', top.x, top.y,
        math.max(top.w, 20), (bottom.y - top.y) + cfg.buffs.size, cfg.buffs);

    if (cfg.distance.show) then
        local line = cfg.distance.font_height * screen.sy * TEXT_LINE;
        local w = line * 2;
        local x, y1, right_edge = layout.distance(cfg, screen, 1, PREVIEW.party_count, count);
        local _, y2 = layout.distance(cfg, screen, last, PREVIEW.party_count, count);
        changed = drag_handle('distance', 'Drag to move the distance numbers', right_edge and (x - w) or x, y1,
            w, (y2 - y1) + line, cfg.distance) or changed;
    end
    return alliance_handle(cfg, screen) or changed;
end

-- on_reset puts the look back to default. Returns true if any setting changed.
function config.render(cfg, screen, on_reset)
    if (not config.is_open[1]) then
        return false;
    end

    local changed = false;
    if (config.get_preview() ~= nil) then
        changed = drag_handles(cfg, screen);
    end

    if (imgui.Begin('Buffy', config.is_open, ImGuiWindowFlags_AlwaysAutoResize)) then
        imgui.Checkbox('Preview a full party', config.preview);
        imgui.ShowHelp('Shows a pretend party, and alliance if you turned that on. Drag the blue boxes to move things.');

        imgui.TextDisabled('Ctrl+click any slider to type a number.');

        if (imgui.BeginTabBar('##buffy_tabs')) then
            if (imgui.BeginTabItem('Buffs')) then
                changed = buffs_tab(cfg) or changed;
                imgui.EndTabItem();
            end
            if (imgui.BeginTabItem('Distance')) then
                changed = distance_tab(cfg, screen) or changed;
                imgui.EndTabItem();
            end
            if (imgui.BeginTabItem('Alliance')) then
                changed = alliance_tab(cfg) or changed;
                imgui.EndTabItem();
            end
            if (imgui.BeginTabItem('Filters')) then
                changed = filters_tab(cfg) or changed;
                imgui.EndTabItem();
            end
            imgui.EndTabBar();
        end

        imgui.Separator();
        if (imgui.Button('Reset look and position')) then
            on_reset();
            changed = true;
        end
        imgui.ShowHelp('Resets the Buffs and Distance tabs, and the alliance sizes and position. Your filters are kept.');
    end
    imgui.End();

    return changed;
end

return config;
