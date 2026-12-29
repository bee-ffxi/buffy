addon.name      = 'buffy';
addon.author    = 'Bee, based on PartyBuffs by Thorny';
addon.version   = '1.1';
addon.desc      = 'Party and alliance buffs and distances beside the party list, with a window to customize them.';
addon.link      = 'https://github.com/ThornyFFXI/MiscAshita4';

require('common');
local chat     = require('chat');
local scaling  = require('scaling');
local settings = require('settings');

local config  = require('lib.buffy_config');
local filters = require('lib.buffy_filters');
local guess   = require('lib.buffy_guess');
local member  = require('lib.buffy_member');
local sprites = require('lib.buffy_sprites');

local defaults = T{
    buffs = T{
        size       = 10,
        spacing    = 0,
        x          = 0,
        y          = 0,
        grow_right = false,
        show_self  = true,
    },
    distance = T{
        show          = true,
        attached      = true,
        x             = 0,
        y             = 0,
        font_family   = 'Courier',
        font_height   = 8,
        bold          = true,
        color         = 0xFFFF0000,
        outline       = false,
        outline_color = 0xFF000000,
    },
    alliance = T{
        show_buffs    = false,
        show_distance = false,
        size          = 10,
        font_height   = 8,
        x             = 0,
        y             = 0,
    },
    exclusions = T{},
    priority   = T{},
};

local SAVE_DELAY = 0.5;

local screen = {
    w  = scaling.window.w,
    h  = scaling.window.h,
    sx = scaling.scaled.w,
    sy = scaling.scaled.h,
};

-- The settings library fills in sections missing from an older file with the defaults
-- themselves, not a copy. Give it its own defaults, and copy any section it shared, so
-- that changing a setting never changes a default.
local library_defaults = defaults:copy(true);
local function own_sections(loaded)
    for name, section in pairs(library_defaults) do
        if (rawequal(loaded[name], section)) then
            loaded[name] = section:copy(true);
        end
    end
    return loaded;
end

local cfg = own_sections(settings.load(library_defaults));
local members = {};
local last_change = nil;

local function restyle()
    for _, m in ipairs(members) do
        m:restyle(cfg, screen);
    end
end

-- Applies a change now, and saves shortly after the last one so that dragging a
-- slider does not write the file every frame.
local function changed()
    restyle();
    last_change = os.clock();
end

local function save()
    last_change = nil;
    settings.save();
end

local function reset_look()
    cfg.buffs = defaults.buffs:copy(true);
    cfg.distance = defaults.distance:copy(true);
    for _, key in ipairs({ 'size', 'font_height', 'x', 'y' }) do
        cfg.alliance[key] = defaults.alliance[key];
    end
end

local function say(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

local function show_help()
    say('/buffy - Open or close the settings window.');
    say('/buffy self - Show or hide your own buffs.');
    say('/buffy distance - Show or hide distances.');
    say('/buffy hide [add/remove] [buff name] - Never show a buff.');
    say('/buffy hide default - Hide the usual list of unimportant buffs. Replaces your current list.');
    say('/buffy first [add/remove] [buff name] - Show a buff ahead of the others.');
    say('/buffy reset - Reset sizes, positions and fonts. Keeps your hidden and first lists.');
end

local function edit_filter(list, list_name, action, buff)
    if (buff == '') or (action ~= 'add' and action ~= 'remove') then
        show_help();
        return;
    end
    local id, name = filters.find_buff(buff);
    if (id == nil) then
        say(('No buff is named "%s".'):format(buff));
    elseif (action == 'add') then
        say((filters.add(list, id) and '%s added to the %s list.' or '%s was already on the %s list.'):format(name, list_name));
    else
        say((filters.remove(list, id) and '%s removed from the %s list.' or '%s was not on the %s list.'):format(name, list_name));
    end
    changed();
end

settings.register('settings', 'settings_update', function (new_settings)
    cfg = own_sections(new_settings);
    restyle();
end);

ashita.events.register('load', 'load_cb', function ()
    for i = 0, 17 do
        members[#members + 1] = member.new(i);
    end
    restyle();
end);

ashita.events.register('unload', 'unload_cb', function ()
    if (last_change ~= nil) then
        save();
    end
    for _, m in ipairs(members) do
        m:destroy();
    end
end);

ashita.events.register('command', 'command_cb', function (e)
    local args = e.command:args();
    if (#args == 0 or args[1]:lower() ~= '/buffy') then
        return;
    end
    e.blocked = true;

    local command = (args[2] or ''):lower();
    local action = (args[3] or ''):lower();
    -- Everything after the action, so names with spaces work without quotes.
    local buff = table.concat(args, ' ', 4);

    if (command == '') then
        config.is_open[1] = not config.is_open[1];
    elseif (command == 'self') then
        cfg.buffs.show_self = not cfg.buffs.show_self;
        say('Your own buffs are now ' .. (cfg.buffs.show_self and 'shown.' or 'hidden.'));
        changed();
    elseif (command == 'distance') then
        cfg.distance.show = not cfg.distance.show;
        say('Distances are now ' .. (cfg.distance.show and 'shown.' or 'hidden.'));
        changed();
    elseif (command == 'hide' and action == 'default') then
        cfg.exclusions = T(filters.default_exclusions):copy();
        say('The hidden list was replaced with the default one.');
        changed();
    elseif (command == 'hide') then
        edit_filter(cfg.exclusions, 'hidden', action, buff);
    elseif (command == 'first') then
        edit_filter(cfg.priority, 'shown first', action, buff);
    elseif (command == 'reset') then
        reset_look();
        say('Sizes, positions and fonts were reset.');
        changed();
    else
        show_help();
    end
end);

ashita.events.register('packet_in', 'packet_in_cb', guess.packet_in);

ashita.events.register('d3d_present', 'd3d_present_cb', function ()
    if (config.render(cfg, screen, reset_look)) then
        changed();
    end

    local preview = config.get_preview();
    sprites.begin();
    for _, m in ipairs(members) do
        m:render(cfg, screen, preview);
    end
    sprites.finish();

    if (last_change ~= nil and (os.clock() - last_change) > SAVE_DELAY) then
        save();
    end
end);
