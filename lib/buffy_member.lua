-- One party or alliance member's row of buffs and distance number. Based on PartyBuffs by Thorny.
local fonts   = require('fonts');
local filters = require('lib.buffy_filters');
local guess   = require('lib.buffy_guess');
local layout  = require('lib.buffy_layout');
local sprites = require('lib.buffy_sprites');

local NO_BUFF = 255;
local SOLID = 0xFFFFFFFF;
local DIMMED = 0x90FFFFFF; -- For guessed buffs.

local function read_own_buffs()
    local buffs = {};
    local icons = AshitaCore:GetMemoryManager():GetPlayer():GetStatusIcons();
    for i = 1, 32 do
        if (icons[i] == NO_BUFF) then
            break;
        end
        buffs[#buffs + 1] = icons[i];
    end
    return buffs;
end

-- The client only keeps buffs for the five other members of your own party.
local function read_party_buffs(server_id)
    local buffs = {};
    local base = ashita.memory.read_uint32(AshitaCore:GetPointerManager():Get('party.statusicons'));
    if (base == 0) then
        return buffs;
    end

    local party = AshitaCore:GetMemoryManager():GetParty();
    for i = 0, 4 do
        if (party:GetStatusIconsServerId(i) == server_id) then
            local entry = base + (0x30 * i);
            for j = 0, 31 do
                -- Eight low bits per buff, plus two high bits packed four buffs to a byte.
                local high = ashita.memory.read_uint8(entry + 0x08 + math.floor(j / 4));
                high = bit.band(bit.rshift(high, (j % 4) * 2), 0x03);
                local buff = (high * 256) + ashita.memory.read_uint8(entry + 0x10 + j);
                if (buff == NO_BUFF) then
                    break;
                end
                buffs[#buffs + 1] = buff;
            end
            break;
        end
    end
    return buffs;
end

-- nil if the member is too far away for the game to have drawn them.
local function read_distance(index)
    local target = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(index);
    local entity = AshitaCore:GetMemoryManager():GetEntity();
    local flags = entity:GetRenderFlags0(target);
    if (bit.band(flags, 0x200) == 0x200) and (bit.band(flags, 0x4000) == 0) then
        return math.sqrt(entity:GetDistance(target));
    end
    return nil;
end

local member = {};
member.__index = member;

function member.new(index)
    return setmetatable({
        index = index,
        is_self = (index == 0),
        is_alliance = layout.is_alliance(index),
        font = fonts.new({ visible = false, can_focus = false, locked = true, lockedz = true }),
    }, member);
end

function member:destroy()
    self.font:destroy();
end

-- Called when settings change, not every frame.
function member:restyle(cfg, screen)
    local d = cfg.distance;
    local height = self.is_alliance and cfg.alliance.font_height or d.font_height;
    self.font.font_family     = d.font_family;
    self.font.font_height     = math.max(1, math.floor(height * screen.sy));
    self.font.bold            = d.bold;
    self.font.color           = d.color;
    self.font.color_outline   = d.outline_color;

    -- Right justify is also one of the draw flags, and setting right_justified to the
    -- value it already has does not put a cleared flag back. So set both.
    local right = not (d.attached and cfg.buffs.grow_right);
    self.font.right_justified = right;
    self.font.draw_flags = bit.bor(
        right and FontDrawFlags.RightJustified or FontDrawFlags.None,
        d.outline and FontDrawFlags.Outlined or FontDrawFlags.None);
end

function member:wants_buffs(cfg)
    if (self.is_alliance) then
        return cfg.alliance.show_buffs;
    end
    return (not self.is_self) or cfg.buffs.show_self;
end

function member:wants_distance(cfg)
    if (self.is_alliance) then
        return cfg.alliance.show_distance;
    end
    return (not self.is_self) and cfg.distance.show;
end

function member:read_buffs(party)
    if (self.is_self) then
        return read_own_buffs();
    end
    local id = party:GetMemberServerId(self.index);
    if (self.is_alliance) then
        if (party:GetMemberHPPercent(self.index) == 0) then
            guess.clear(id);
        end
        return guess.get(id);
    end
    return read_party_buffs(id);
end

-- Draws the icons and places the distance text. Returns whether the text should show.
function member:draw(cfg, screen, preview)
    local party = AshitaCore:GetMemoryManager():GetParty();

    local present = (preview ~= nil)
        or (party:GetMemberIsActive(self.index) ~= 0 and party:GetMemberZone(self.index) == party:GetMemberZone(0));
    if (not present) then
        return false;
    end

    local party_count = preview and preview.party_count or party:GetAlliancePartyMemberCount1();

    local buffs = {};
    if (self:wants_buffs(cfg)) then
        if (preview ~= nil) then
            buffs = self.is_alliance and preview.alliance_buffs or preview.buffs;
        else
            buffs = self:read_buffs(party);
        end
        buffs = filters.apply(buffs, cfg.exclusions, cfg.priority);

        local row = layout.icons(cfg, screen, self.index, party_count, #buffs);
        for i, buff in ipairs(buffs) do
            sprites.draw(buff, row.x + ((i - 1) * row.step), row.y, row.size, self.is_alliance and DIMMED or SOLID);
        end
    end

    if (not self:wants_distance(cfg)) then
        return false;
    end
    local distance;
    if (preview ~= nil) then
        distance = preview.distances[self.index];
    else
        distance = read_distance(self.index);
    end
    if (distance == nil) then
        return false;
    end
    local x, y = layout.distance(cfg, screen, self.index, party_count, #buffs);
    self.font.position_x = x;
    self.font.position_y = y;
    self.font.text = ('%.1f'):format(distance);
    return true;
end

-- preview: nil for real data, or { party_count, buffs, alliance_buffs, distances }.
function member:render(cfg, screen, preview)
    self.font.visible = self:draw(cfg, screen, preview);
end

return member;
