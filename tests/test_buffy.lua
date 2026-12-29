-- Runs the whole addon against a fake Ashita, using the real sugar and settings libraries.
package.path = table.concat({ GAME .. '/addons/libs/?.lua', GAME .. '/addons/libs/?/init.lua', ADDON .. '/?.lua', package.path }, ';');

local checks = 0;
local function eq(actual, expected, what)
    checks = checks + 1;
    if (actual ~= expected) then
        error(('%s: expected %s, got %s'):format(what, tostring(expected), tostring(actual)), 2);
    end
end

---------------------------------------------------------------- fake Ashita
bit = require('bit');
addon = { name = 'buffy' };
local handlers, now = {}, 100;
os.clock = function () return now; end

local BUFFS = { [33] = 'Haste', [36] = 'Blink', [37] = 'Stoneskin', [40] = 'Protect', [41] = 'Shell', [580] = 'Test High' };
local party = { active = 3, zone = {}, ids = { [0] = 100, 101, 102 }, alliance = {}, hpp = {}, rendered = true };
local memory = {};
local BASE = 0x1000;

local function set_buffs(slot, id, buffs)
    local entry = BASE + (0x30 * slot);
    memory[entry] = id;
    for j = 0, 31 do
        local buff = buffs[j + 1] or 255;
        local at = entry + 8 + math.floor(j / 4);
        memory[at] = (memory[at] or 0) + (math.floor(buff / 256) * (4 ^ (j % 4)));
        memory[entry + 16 + j] = buff % 256;
    end
end
-- Slots are deliberately in a different order from the party list.
set_buffs(0, 102, { 40, 41, 33, 580 });
set_buffs(1, 101, { 37 });

local own = {};
for i = 1, 32 do own[i] = 255; end
own[1], own[2] = 40, 33;

local party_mgr = {
    GetMemberIsActive = function (_, i) return (i < party.active or party.alliance[i]) and 1 or 0; end,
    GetMemberHPPercent = function (_, i) return party.hpp[i] or 100; end,
    GetMemberZone = function (_, i) return party.zone[i] or 1; end,
    GetMemberServerId = function (_, i) return party.ids[i] or party.alliance[i] or 0; end,
    GetMemberTargetIndex = function (_, i) return i; end,
    GetAlliancePartyMemberCount1 = function () return party.active; end,
    GetStatusIconsServerId = function (_, i) return memory[BASE + (0x30 * i)] or 0; end,
};
local mem_mgr = {
    GetParty = function () return party_mgr; end,
    GetPlayer = function () return { GetStatusIcons = function () return own; end, GetLoginStatus = function () return 0; end }; end,
    GetEntity = function () return {
        GetRenderFlags0 = function () return party.rendered and 0x200 or 0; end,
        GetDistance = function (_, i) return (i * 10) ^ 2; end,
    }; end,
};
AshitaCore = {
    GetMemoryManager = function () return mem_mgr; end,
    GetPointerManager = function () return { Get = function () return 1; end }; end,
    GetResourceManager = function () return { GetString = function (_, _, id) return BUFFS[id]; end }; end,
    GetInstallPath = function () return TEMP; end,
};
ashita = {
    events = { register = function (event, alias, fn) handlers[event] = handlers[event] or {}; handlers[event][alias] = fn; end },
    memory = {
        read_uint32 = function () return BASE; end,
        read_uint8 = function (at) return memory[at] or 0; end,
    },
    -- Bits are read lowest first, as the game packs them.
    bits = { unpack_be = function (data, byte, offset, count)
        local value = 0;
        for i = 0, count - 1 do
            local at = (byte * 8) + offset + i;
            value = value + (math.floor(data[math.floor(at / 8)] / (2 ^ (at % 8))) % 2) * (2 ^ i);
        end
        return value;
    end },
    fs = {
        exists = function (path) local f = io.open((path:gsub('\\', '/'))); if (f) then f:close(); end return f ~= nil; end,
        create_dir = function (path) os.execute(('mkdir "%s" 2>nul'):format((path:gsub('/', '\\')))); end,
    },
};
struct = { unpack = function (format, data, at)
    local sizes, values = { L = 4, H = 2 }, {};
    for kind in format:gmatch('.') do
        local value = 0;
        for i = 0, sizes[kind] - 1 do value = value + data:byte(at + i) * (256 ^ i); end
        values[#values + 1] = value;
        at = at + sizes[kind];
    end
    return unpack(values);
end };
FontDrawFlags = { None = 0, RightJustified = 8, Outlined = 16 };

package.preload['common'] = function () require('sugar'); switch = require('switch'); return true; end
package.preload['chat'] = function () local id = function (s) return s; end; return { header = id, message = id, warning = id, error = id }; end
package.preload['scaling'] = function () return { window = { w = 1920, h = 1080 }, scaled = { w = 1, h = 1 } }; end

local font_objects = {};
package.preload['fonts'] = function ()
    -- Like Ashita's: right_justified lives in draw_flags too, and setting it to the
    -- value it already has does nothing, even if draw_flags was overwritten since.
    local mt = {
        __index = function (f, k) return rawget(f, 'values')[k]; end,
        __newindex = function (f, k, v)
            local values = rawget(f, 'values');
            if (k == 'right_justified' and v ~= values[k]) then
                values.draw_flags = v and bit.bor(values.draw_flags, 8) or bit.band(values.draw_flags, bit.bnot(8));
            end
            values[k] = v;
        end,
    };
    return { new = function ()
        local f = setmetatable({ values = { draw_flags = 0, right_justified = false } }, mt);
        f.destroy = function (self) self.destroyed = true; end;
        font_objects[#font_objects + 1] = f;
        return f;
    end };
end

local drawn = {};
package.preload['lib.buffy_sprites'] = function ()
    return {
        begin = function () drawn = {}; end,
        draw = function (buff, x, y, size, color) drawn[#drawn + 1] = { buff = buff, x = x, y = y, size = size, color = color }; end,
        finish = function () end,
    };
end

-- Fake imgui. script[label] is what the user does to that widget this frame.
local script, stack = {}, {};
local io_state = { MouseDelta = { x = 0, y = 0 } };
local active_window;
local function widget(label, v)
    local action = script[label];
    if (action == nil) then return false; end
    if (type(action) == 'table') then
        for i, value in ipairs(action) do v[i] = value; end
    end
    return true;
end
local function open(kind) stack[#stack + 1] = kind; end
local function close(kind) eq(table.remove(stack), kind, 'imgui nesting'); end
package.preload['imgui'] = function ()
    local i = {
        Begin = function (name) open('window'); active_window = name; return true; end,
        End = function () close('window'); end,
        BeginTabBar = function () open('tabbar'); return true; end, EndTabBar = function () close('tabbar'); end,
        BeginTabItem = function () open('tab'); return true; end, EndTabItem = function () close('tab'); end,
        BeginChild = function () open('child'); return true; end, EndChild = function () close('child'); end,
        BeginCombo = function () open('combo'); return true; end, EndCombo = function () close('combo'); end,
        PushStyleVar = function () open('var'); end, PopStyleVar = function (n) for _ = 1, n do close('var'); end end,
        PushStyleColor = function () open('color'); end, PopStyleColor = function (n) for _ = 1, n do close('color'); end end,
        Checkbox = widget, SliderInt = widget, ColorEdit4 = widget, InputText = widget,
        Button = widget, SmallButton = widget, Selectable = widget,
        IsItemActive = function () return script['drag ' .. active_window] ~= nil; end,
        IsItemHovered = function () return true; end,
        GetIO = function () return io_state; end,
    };
    for _, name in ipairs({ 'SetNextWindowPos', 'SetNextWindowSize', 'InvisibleButton', 'SetTooltip', 'ShowHelp', 'Text', 'TextDisabled', 'TextUnformatted', 'SameLine', 'Separator' }) do
        i[name] = function () end;
    end
    return i;
end
-- The real ImGui constants, and an error for any that do not exist.
for line in io.lines(GAME .. '/addons/libs/imgui.lua') do
    if (line:match('^ImGui[%w_]+%s*=')) then
        assert(loadstring(line))();
    end
end
setmetatable(_G, { __index = function (_, k)
    if (type(k) == 'string' and k:match('^ImGui')) then error('no such ImGui constant: ' .. k, 2); end
end });

-- Ashita rejects imgui calls whose argument types are wrong, so check every call
-- against the signatures in its annotations.
local signatures, params = {}, {};
for line in io.lines(GAME .. '/addons/libs/annotations/SDK/IGuiManager.lua') do
    local optional, kind = line:match('^%-%-%-@param%s+[%w_]+(%??)%s+(%S+)');
    local name = line:match('^function IGuiManager%.([%w_]+)');
    if (kind) then
        params[#params + 1] = { kind = kind:match('^ImGui') and 'number' or kind, optional = optional == '?' };
    elseif (name) then
        signatures[name] = signatures[name] or {};
        table.insert(signatures[name], params);
        params = {};
    elseif (not line:match('^%-%-%-')) then
        params = {};
    end
end
local function accepts(signature, count, args)
    if (count > #signature) then return false; end
    for i, p in ipairs(signature) do
        if not ((args[i] == nil and p.optional) or type(args[i]) == p.kind) then return false; end
    end
    return true;
end
local fake_imgui = package.preload['imgui'];
package.preload['imgui'] = function ()
    local checked = {};
    for name, fn in pairs(fake_imgui()) do
        assert(signatures[name], 'imgui has no function ' .. name);
        checked[name] = function (...)
            for _, signature in ipairs(signatures[name]) do
                if (accepts(signature, select('#', ...), { ... })) then return fn(...); end
            end
            error('wrong argument types for imgui.' .. name, 2);
        end;
    end
    return checked;
end

---------------------------------------------------------------- helpers
local real_print, messages = print, {};
print = function (s) messages[#messages + 1] = s; end

dofile(ADDON .. '/buffy.lua');
local settings = require('settings');
local layout = require('lib.buffy_layout');

local function frame(actions)
    script = actions or {};
    handlers.d3d_present.d3d_present_cb();
    eq(#stack, 0, 'imgui stack is balanced');
end
local function command(text)
    local e = { command = text, blocked = false };
    handlers.command.command_cb(e);
    return e.blocked;
end
local function cfg() return settings.get(); end
local function saved() return loadfile(TEMP .. '/config/addons/buffy/defaults/settings.lua')(); end
local function row(y)
    local ids = {};
    for _, d in ipairs(drawn) do if (d.y == y) then ids[#ids + 1] = d.buff; end end
    return table.concat(ids, ',');
end

---------------------------------------------------------------- tests
handlers.load.load_cb();
eq(#font_objects, 18, 'one font object per alliance member');

-- Out of the box, everything lands exactly where PartyBuffs put it.
frame();
local function original(index, count, size)
    local y = (1080 - 42) - (((party.active - 1) - index) * 20);
    return (1920 - 135) - (count * size), y;
end
local x, y = original(2, 4, 10);
eq(row(y), '40,41,33,580', 'party buffs, including an id over 255');
eq(drawn[#drawn - 3].x, x, 'matches PartyBuffs x');
eq(font_objects[3].position_x, x - 5, 'distance matches PartyBuffs x');
eq(font_objects[3].position_y, y - 2, 'distance matches PartyBuffs y');
eq(font_objects[3].text, '20.0', 'distance text');
eq(font_objects[3].draw_flags, 8, 'distance is right justified');
eq(row(select(2, original(0, 2, 10))), '40,33', 'own buffs');
eq(font_objects[1].visible, false, 'no distance for yourself');
eq(font_objects[4].visible, false, 'no distance for an empty slot');

-- Other zones and undrawn members.
party.zone[1] = 2; frame();
eq(row(select(2, original(1, 1, 20))), '', 'member in another zone is hidden');
eq(font_objects[2].visible, false, 'and so is their distance');
party.zone[1] = nil; party.rendered = false; frame();
eq(font_objects[2].visible, false, 'no distance when the member is not drawn');
party.rendered = true;

-- Commands.
eq(command('/pb self'), false, '/pb is left alone');
eq(command('/buffy hide add Protect'), true, '/buffy is ours');
command('/buffy hide add test high');
command('/buffy first add shell');
command('/buffy first add haste');
frame();
eq(row(y), '41,33', 'hidden and first lists');
command('/buffy hide remove test high');
frame();
eq(row(y), '41,33,580', 'multi-word names');
for _, text in ipairs({ '/buffy hide', '/buffy hide add', '/buffy first bogus Haste', '/buffy hide add Nonsense', '/buffy what' }) do
    eq(command(text), true, text);
end

-- Saving waits until changes stop.
now = now + 0.1; frame();
eq(saved().priority[1], nil, 'not saved yet');
now = now + 1; frame();
eq(saved().priority[1], 41, 'saved after a pause');

-- The window: preview, sliders, dragging.
command('/buffy'); frame();
eq(row(1080 - 42 - 100), '41,33,43,42,36,37,116', 'preview shows a full party');
frame({ ['Icon size'] = { 500 }, ['Spacing'] = { 3 }, ['Text size'] = { 16 }, ['Tahoma'] = true, ['Outline'] = { true } });
eq(cfg().buffs.size, 64, 'size is clamped');
frame({ ['Icon size'] = { 30 } });
eq(drawn[2].x - drawn[1].x, 33, 'size and spacing change the step');
eq(font_objects[2].font_height, 16, 'text size applies at once');
eq(font_objects[2].font_family, 'Tahoma', 'font applies at once');
eq(font_objects[2].draw_flags, 24, 'outline applies at once, and the text stays right justified');

local fx, fy, ix, iy = font_objects[6].position_x, font_objects[6].position_y, drawn[#drawn].x, drawn[#drawn].y;
io_state.MouseDelta = { x = -15, y = 4 };
frame({ ['drag ##buffy_buffs'] = true });
eq(drawn[#drawn].x, ix - 15, 'dragging moves the buffs'); eq(drawn[#drawn].y, iy + 4, 'in y too');
eq(font_objects[6].position_x, fx - 15, 'an attached distance goes along'); eq(font_objects[6].position_y, fy + 4, 'in y too');
frame({ ['drag ##buffy_distance'] = true });
eq(font_objects[6].position_x, fx - 30, 'dragging the distance moves it'); eq(drawn[#drawn].x, ix - 15, 'but not the buffs');

local old_y = cfg().buffs.y;
frame({ ['Position X'] = { -350 } });
eq(cfg().buffs.x, -350, 'a typed position can go past the slider'); eq(cfg().buffs.y, old_y, 'and leaves the other axis alone');
eq(drawn[#drawn].x, ix - 350, 'and moves the buffs');
frame({ ['Position X'] = { -15 } }); cfg().distance.x = -15;
frame();

frame({ ['Follow the buffs'] = { false } });
eq(cfg().distance.attached, false, 'detached');
eq(font_objects[6].position_x, fx - 30, 'detaching does not make it jump'); eq(font_objects[6].position_y, fy + 8, 'in y too');
frame({ ['drag ##buffy_buffs'] = true });
eq(font_objects[6].position_x, fx - 30, 'a detached distance stays put');
frame({ ['Follow the buffs'] = { true } });
eq(font_objects[6].position_x, fx - 30, 'attaching does not make it jump either');

frame({ ['Grow to the right'] = { true } });
eq(drawn[1].x, 1920 - 135 + cfg().buffs.x, 'growing right starts at the anchor');
eq(font_objects[6].draw_flags, 16, 'and the distance flips to the other end');

-- Filters tab.
frame({ ['Buff name'] = { 'blink' }, ['Hide it'] = true });
eq(cfg().exclusions[2], 36, 'hide from the window');
frame({ ['x##Hidden36'] = true });
eq(#cfg().exclusions, 1, 'remove from the window');

-- Reset keeps filters and does not damage the defaults.
frame({ ['Reset look and position'] = true });
eq(cfg().buffs.size, 10, 'reset size'); eq(cfg().distance.font_family, 'Courier', 'reset font'); eq(cfg().buffs.show_self, true, 'reset own buffs');
eq(#cfg().priority, 2, 'filters are kept');
cfg().buffs.size = 33; command('/buffy reset');
eq(cfg().buffs.size, 10, 'a second reset still works');
command('/buffy hide default');
eq(#cfg().exclusions > 200, true, 'default hidden list'); eq(cfg().exclusions[1], 34, 'starts as it did in PartyBuffs');
command('/buffy hide remove Blink');
frame({ ['Preview a full party'] = { false } });
eq(row(y), '41,33,40,580', 'turning preview off shows the real party');

---------------------------------------------------------------- alliance
-- targets: { { id, { param, message, extra_param, extra_message, spikes } , ... }, ... }
local function action(kind, id, targets)
    local bits = {};
    local function put(value, count)
        for i = 0, count - 1 do bits[#bits + 1] = math.floor(value / (2 ^ i)) % 2; end
    end
    put(0, 40); put(7, 32); put(#targets, 6); put(0, 4); put(kind, 4); put(id, 17); put(0, 15); put(0, 32);
    for _, target in ipairs(targets) do
        put(target[1], 32); put(#target - 1, 4);
        for i = 2, #target do
            local a = target[i];
            put(31, 5); put(4095, 12); put(127, 7); put(7, 3); put(a[1], 17); put(a[2], 10); put(2 ^ 31 - 1, 31);
            put(a[4] and 1 or 0, 1);
            if (a[4]) then put(1023, 10); put(a[3], 17); put(a[4], 10); end
            put(a[5] and 1 or 0, 1);
            if (a[5]) then put(2 ^ 34 - 1, 34); end
        end
    end
    local data = {};
    for i = 0, math.ceil(#bits / 8) - 1 do
        data[i] = 0;
        for b = 0, 7 do data[i] = data[i] + (bits[(i * 8) + b + 1] or 0) * (2 ^ b); end
    end
    handlers.packet_in.packet_in_cb({ id = 0x028, data_raw = data });
end
local function message(target, param, id)
    local function le(v, n) local s = ''; for _ = 1, n do s = s .. string.char(v % 256); v = math.floor(v / 256); end return s; end
    handlers.packet_in.packet_in_cb({ id = 0x029, data = le(0, 4) .. le(7, 4) .. le(target, 4) .. le(param, 4) .. le(0, 8) .. le(id, 2) .. le(0, 2) });
end
command('/buffy reset');
cfg().exclusions, cfg().priority = T{}, T{};
local A, B = 0x01234567, 0x0089ABCD;
party.alliance[6], party.alliance[17] = A, B;
local y6, y17 = 1080 - 396, 1080 - 294 + 80;
frame({ ['Preview a full party'] = { false } });

action(4, 57, { { A, { 33, 230 } } });
frame();
eq(row(y6), '', 'nothing is shown until it is turned on');
eq(font_objects[7].visible, false, 'distances too');
frame({ ['Show alliance buffs (guessed)'] = { true }, ['Show alliance distance'] = { true } });
eq(row(y6), '33', 'a buff seen earlier shows up');
eq(drawn[#drawn].x, 1920 - 135 - 10, 'beside the alliance list'); eq(drawn[#drawn].color, 0x90FFFFFF, 'dimmed');
eq(drawn[1].color, 0xFFFFFFFF, 'real buffs are not dimmed');
eq(font_objects[7].text, '60.0', 'alliance distance'); eq(font_objects[7].visible, true, 'is visible');
eq(font_objects[7].position_x, 1920 - 135 - 10 - 5, 'left of the icons'); eq(font_objects[7].position_y, y6 - 2, 'on its row');
eq(font_objects[18].position_x, 1920 - 135 - 5, 'against the list with no icons'); eq(font_objects[18].position_y, y17 - 2, 'last row');

-- Two targets, with an added effect and spikes to step over.
action(4, 128, { { A, { 40, 230, 5, 160, true }, { 41, 230 } }, { B, { 40, 266 } } });
frame(); eq(row(y6), '33,40,41', 'several results on one target'); eq(row(y17), '40', 'and a second target');
action(4, 4, { { A, { 43, 2 } }, { B, { 5, 230 } } }); action(1, 0, { { A, { 43, 230 } } });
frame(); eq(row(y6), '33,40,41', 'damage and other actions are ignored'); eq(row(y17), '40', 'untracked buffs too');
command('/buffy hide add protect'); frame(); eq(row(y6), '33,41', 'filters apply'); command('/buffy hide remove protect');

-- Endings.
message(A, 41, 206); frame(); eq(row(y6), '33,40', 'a wear-off message removes it');
message(A, 40, 6); frame(); eq(row(y6), '33,40', 'other messages do not');
action(11, 9, { { A, { 40, 159 } } }); frame(); eq(row(y6), '33', 'a dispel removes it');
action(4, 9, { { B, { 3, 2, 40, 168 } } }); frame(); eq(row(y17), '', 'as does an additional effect dispel');
now = now + 179; frame(); eq(row(y6), '33', 'haste lasts');
now = now + 2; frame(); eq(row(y6), '', 'then times out');
action(4, 106, { { A, { 116, 230 } } }); action(4, 107, { { B, { 116, 230 } } });
now = now + 200; frame(); eq(row(y6) .. '|' .. row(y17), '|116', 'Phalanx II lasts longer');
handlers.packet_in.packet_in_cb({ id = 0x00A }); frame(); eq(row(y17), '116', 'zoning keeps buffs');
party.hpp[17] = 0; frame(); party.hpp[17] = nil; frame(); eq(row(y17), '', 'dying clears them');
action(4, 57, { { A, { 33, 230 } } }); party.zone[6] = 9; frame();
eq(row(y6), '', 'hidden in another zone'); eq(font_objects[7].visible, false, 'with no distance'); party.zone[6] = nil;

-- Preview, sizes, and dragging.
frame({ ['Preview a full party'] = { true } }); frame();
eq(row(y17), '33,40,41,43,116', 'preview includes the alliance');
local ax, px, tx = drawn[#drawn].x, drawn[1].x, font_objects[18].position_x;
io_state.MouseDelta = { x = -7, y = 3 };
frame({ ['drag ##buffy_alliance'] = true });
eq(drawn[#drawn].x, ax - 7, 'the alliance moves'); eq(drawn[#drawn].y, y17 + 3, 'in y too');
eq(font_objects[18].position_x, tx - 7, 'with its distances'); eq(drawn[1].x, px, 'but the party does not');
frame({ ['drag ##buffy_buffs'] = true });
eq(drawn[#drawn].x, ax - 7, 'and moving the party leaves the alliance alone');
frame({ ['Icon size'] = { 14 }, ['Text size'] = { 11 } });
eq(drawn[#drawn].size, 14, 'alliance icon size'); eq(font_objects[18].font_height, 11, 'alliance text size');
command('/buffy reset');
eq(cfg().alliance.size, 10, 'reset covers the alliance'); eq(cfg().alliance.x, 0, 'and its position');
eq(cfg().alliance.show_buffs, true, 'but not the checkboxes');

-- A settings file from before the alliance section existed.
local path = TEMP .. '/config/addons/buffy/defaults/settings.lua';
local file = io.open(path, 'w');
file:write('return T{ buffs = T{ size = 12 }, distance = T{}, exclusions = T{ 40 }, priority = T{} };'); file:close();
settings.reload();
eq(cfg().buffs.size, 12, 'an older file keeps its settings'); eq(cfg().alliance.show_buffs, false, 'and gains the new ones');
cfg().alliance.size = 40; command('/buffy reset');
eq(cfg().alliance.size, 10, 'without tying them to the defaults');
settings.reload(); cfg().alliance.show_buffs = true;
file = io.open(path, 'w'); file:write('return T{};'); file:close();
settings.reload(); eq(cfg().alliance.show_buffs, false, 'or to another character');

-- Colors survive the trip through imgui.
for _, c in ipairs({ 0xFFFF0000, 0x00000000, 0xFFFFFFFF, 0x80123456 }) do
    eq(layout.floats_to_color(layout.color_to_floats(c)), c, 'color round trip');
end

-- A pending change is saved on unload.
command('/buffy self');
handlers.unload.unload_cb();
eq(saved().buffs.show_self, false, 'saved on unload');
eq(font_objects[6].destroyed, true, 'fonts are destroyed');

print = real_print;
print(('OK: %d checks passed'):format(checks));
