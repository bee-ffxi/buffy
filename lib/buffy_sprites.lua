-- Draws the game's own status icons. Based on PartyBuffs by Thorny.
local ffi  = require('ffi');
local d3d8 = require('d3d8');
local device = d3d8.get_device();

local ICON_PIXELS = 32;

local sprite_ptr = ffi.new('ID3DXSprite*[1]');
if (ffi.C.D3DXCreateSprite(device, sprite_ptr) ~= ffi.C.S_OK) then
    error('Failed to create the sprite object.');
end
local sprite   = d3d8.gc_safe_release(ffi.cast('ID3DXSprite*', sprite_ptr[0]));
local rect     = ffi.new('RECT', { 0, 0, ICON_PIXELS, ICON_PIXELS, });
local position = ffi.new('D3DXVECTOR2', { 0, 0, });
local scale    = ffi.new('D3DXVECTOR2', { 1.0, 1.0, });

local textures = {};

local function load_texture(id)
    local icon = AshitaCore:GetResourceManager():GetStatusIconById(id);
    if (icon == nil) then
        return nil;
    end
    local ptr = ffi.new('IDirect3DTexture8*[1]');
    if (ffi.C.D3DXCreateTextureFromFileInMemoryEx(device, icon.Bitmap, icon.ImageSize, 0xFFFFFFFF, 0xFFFFFFFF, 1, 0,
        ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, ffi.C.D3DX_DEFAULT, ffi.C.D3DX_DEFAULT, 0xFF000000, nil, nil, ptr) ~= ffi.C.S_OK) then
        return nil;
    end
    return d3d8.gc_safe_release(ffi.cast('IDirect3DTexture8*', ptr[0]));
end

local sprites = {};

function sprites.begin()
    sprite:Begin();
end

-- color is 0xAARRGGBB, multiplied with the icon.
function sprites.draw(buff, x, y, size, color)
    if (textures[buff] == nil) then
        -- false marks an icon that failed to load, so it is not retried every frame.
        textures[buff] = load_texture(buff) or false;
    end
    if (not textures[buff]) then
        return;
    end
    scale.x = size / ICON_PIXELS;
    scale.y = scale.x;
    position.x = x;
    position.y = y;
    sprite:Draw(textures[buff], rect, scale, nil, 0.0, position, color);
end

function sprites.finish()
    sprite:End();
end

return sprites;
