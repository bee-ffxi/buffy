-- Guesses alliance members' buffs. The server never sends them, so this watches spells
-- land and starts a timer.
--
-- A buff cast before you were in range is missed. When a buff ends, the server tells only
-- its owner and its caster, so buffs you cast end on time and the rest wait for the timer
-- unless a dispel is seen.
local guess = {};

-- Buff id -> seconds it normally lasts. Only these are tracked.
local DURATIONS = {
    [33]  = 180,  -- Haste
    [40]  = 1800, -- Protect
    [41]  = 1800, -- Shell
    [43]  = 150,  -- Refresh
    [116] = 180,  -- Phalanx
};
local PHALANX_II = { spell = 107, duration = 240 };

local PACKET_ZONE    = 0x00A;
local PACKET_ACTION  = 0x028;
local PACKET_MESSAGE = 0x029;

-- Action types worth reading: finished spells, mob skills, and pet abilities (Hastega).
local TYPE_SPELL = 4;
local ACTION_TYPES = { [TYPE_SPELL] = true, [11] = true, [13] = true };

-- Messages whose number is the buff that was gained or lost.
local GAINED = { [186] = true, [205] = true, [230] = true, [266] = true, [319] = true };
local LOST   = { [159] = true, [204] = true, [206] = true, [341] = true, [343] = true, [378] = true };
local LOST_AS_ADDITIONAL_EFFECT = 168;

-- Server id -> buff id -> os.clock() when it should wear off.
local expires = {};

local function gain(id, buff, duration)
    expires[id] = expires[id] or {};
    expires[id][buff] = os.clock() + duration;
end

local function lose(id, buff)
    if (expires[id] ~= nil) then
        expires[id][buff] = nil;
    end
end

local function read_action(data)
    local offset = 40;
    local function read(bits)
        local value = ashita.bits.unpack_be(data, 0, offset, bits);
        offset = offset + bits;
        return value;
    end

    offset = offset + 32; -- Who did it.
    local target_count = read(6);
    offset = offset + 4;
    local action_type = read(4);
    if (not ACTION_TYPES[action_type]) then
        return;
    end
    local action_id = read(17);
    offset = offset + 15 + 32;

    for _ = 1, target_count do
        local id = read(32);
        for _ = 1, read(4) do
            offset = offset + 5 + 12 + 7 + 3; -- Reaction, animation, effect, knockback.
            local param, message = read(17), read(10);
            offset = offset + 31;

            if (GAINED[message] and DURATIONS[param] ~= nil) then
                local is_phalanx_ii = (action_type == TYPE_SPELL and action_id == PHALANX_II.spell);
                gain(id, param, is_phalanx_ii and PHALANX_II.duration or DURATIONS[param]);
            elseif (LOST[message]) then
                lose(id, param);
            end

            if (read(1) == 1) then
                offset = offset + 10;
                local extra_param, extra_message = read(17), read(10);
                if (extra_message == LOST_AS_ADDITIONAL_EFFECT) then
                    lose(id, extra_param);
                end
            end
            if (read(1) == 1) then
                offset = offset + 10 + 14 + 10; -- Spikes.
            end
        end
    end
end

function guess.packet_in(e)
    if (e.id == PACKET_ACTION) then
        read_action(e.data_raw);
    elseif (e.id == PACKET_MESSAGE) then
        local id, buff = struct.unpack('LL', e.data, 0x08 + 1);
        if (LOST[struct.unpack('H', e.data, 0x18 + 1)]) then
            lose(id, buff);
        end
    elseif (e.id == PACKET_ZONE) then
        -- Buffs survive zoning, so only forget people who have nothing left.
        local now = os.clock();
        for id, buffs in pairs(expires) do
            for buff, time in pairs(buffs) do
                if (time <= now) then
                    buffs[buff] = nil;
                end
            end
            if (next(buffs) == nil) then
                expires[id] = nil;
            end
        end
    end
end

-- Dying removes everything.
function guess.clear(id)
    expires[id] = nil;
end

-- Always in the same order, so icons do not swap places as they are recast.
function guess.get(id)
    local buffs = {};
    local now = os.clock();
    for buff, time in pairs(expires[id] or {}) do
        if (time > now) then
            buffs[#buffs + 1] = buff;
        end
    end
    table.sort(buffs);
    return buffs;
end

return guess;
