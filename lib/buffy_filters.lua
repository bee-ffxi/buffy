-- Hidden buffs (settings.exclusions) and buffs shown first (settings.priority).
local filters = {};

-- The same preset PartyBuffs used for '/pb exclusion default'.
filters.default_exclusions = {
    34, 35, 38, 56, 57, 58, 59, 60, 62, 65, 68, 72, 73, 74, 75, 76, 77, 78, 79, 87, 90, 91, 92, 93,
    94, 95, 96, 97, 98, 99, 114, 115, 117, 118, 127, 143, 150, 151, 152, 155, 157, 158, 159, 160,
    161, 162, 171, 172, 176, 187, 188, 190, 191, 229, 230, 232, 235, 236, 237, 238, 239, 240, 241,
    242, 243, 249, 250, 252, 253, 254, 256, 257, 258, 260, 261, 262, 263, 264, 266, 267, 268, 269,
    270, 271, 272, 273, 274, 276, 277, 278, 279, 280, 281, 282, 284, 285, 287, 288, 289, 290, 292,
    293, 294, 295, 296, 297, 298, 300, 301, 302, 303, 304, 305, 306, 307, 308, 340, 341, 342, 343,
    345, 346, 349, 350, 351, 352, 353, 354, 355, 357, 358, 359, 360, 361, 362, 363, 364, 365, 366,
    367, 368, 369, 371, 375, 381, 382, 383, 384, 385, 386, 387, 388, 389, 390, 391, 392, 393, 394,
    395, 396, 397, 398, 399, 400, 401, 402, 405, 406, 407, 408, 409, 410, 411, 412, 413, 414, 415,
    416, 422, 423, 424, 425, 426, 427, 428, 429, 430, 431, 432, 433, 434, 435, 436, 438, 439, 440,
    441, 442, 443, 447, 448, 449, 450, 451, 452, 456, 457, 460, 461, 462, 463, 464, 465, 466, 467,
    468, 469, 470, 472, 474, 475, 476, 478, 479, 480, 481, 482, 483, 484, 486, 487, 488, 489, 510,
    511, 512, 523, 524, 525, 526, 527, 528, 529, 530, 532, 576, 577, 578, 579, 585, 605, 606, 607,
    608, 609, 610, 611, 613, 614, 615, 616,
};

function filters.index_of(list, id)
    for i, v in ipairs(list) do
        if (v == id) then
            return i;
        end
    end
    return nil;
end

-- Both return false if there was nothing to change.
function filters.add(list, id)
    if (filters.index_of(list, id) ~= nil) then
        return false;
    end
    list[#list + 1] = id;
    return true;
end

function filters.remove(list, id)
    local i = filters.index_of(list, id);
    if (i == nil) then
        return false;
    end
    table.remove(list, i);
    return true;
end

-- Priority buffs first, in the order they were listed, then the rest minus exclusions.
function filters.apply(buffs, exclusions, priority)
    local out = {};
    for _, id in ipairs(priority) do
        for _, buff in ipairs(buffs) do
            if (buff == id) then
                out[#out + 1] = buff;
            end
        end
    end
    for _, buff in ipairs(buffs) do
        if (filters.index_of(priority, buff) == nil and filters.index_of(exclusions, buff) == nil) then
            out[#out + 1] = buff;
        end
    end
    return out;
end

function filters.buff_name(id)
    local name = AshitaCore:GetResourceManager():GetString('buffs.names', id);
    return (name ~= nil and name ~= '') and name or ('Buff #%d'):format(id);
end

-- Finds a buff by name, ignoring case. Returns id, name.
function filters.find_buff(text)
    local resources = AshitaCore:GetResourceManager();
    local wanted = text:lower();
    for i = 1, 1024 do
        local name = resources:GetString('buffs.names', i);
        if (name ~= nil and name:lower() == wanted) then
            return i, name;
        end
    end
    return nil;
end

return filters;
