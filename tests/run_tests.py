"""
Runs Buffy's offline tests: python tests/run_tests.py

Run it from a copy of Buffy installed in Ashita (<Ashita>/addons/buffy), because the
tests use Ashita's own libraries. They need a LuaJIT DLL that matches Python (usually
64-bit). Set LUA51 to its path if none is found.
"""

import ctypes
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.dirname(HERE)
GAME = os.path.dirname(os.path.dirname(ADDON))

STEAM = r"C:\Program Files (x86)\Steam\steamapps\common"
LUA_DLLS = [
    os.environ.get("LUA51", ""),
    r"C:\Program Files\HexChat\lua51.dll",
    STEAM + r"\Noita\lua51.dll",
    STEAM + r"\Balatro\lua51.dll",
]


def load_lua():
    for path in filter(os.path.exists, LUA_DLLS):
        try:
            lua = ctypes.CDLL(path)
        except OSError:
            continue  # Built for the other of 32 or 64 bit.
        lua.luaL_newstate.restype = ctypes.c_void_p
        lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
        lua.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        lua.luaL_loadfile.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        lua.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]
        lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
        lua.lua_tolstring.restype = ctypes.c_char_p
        return lua
    sys.exit("No usable LuaJIT DLL was found. Set LUA51 to the path of one.")


def main():
    lua = load_lua()
    state = lua.luaL_newstate()
    lua.luaL_openlibs(state)

    # Settings are written to a temporary folder instead of the real config folder.
    with tempfile.TemporaryDirectory() as temp:
        paths = "GAME = [[%s]]; ADDON = [[%s]]; TEMP = [[%s]]" % (GAME, ADDON, temp)
        test = os.path.join(HERE, "test_buffy.lua")
        failed = (
            lua.luaL_loadstring(state, paths.replace("\\", "/").encode())
            or lua.lua_pcall(state, 0, 0, 0)
            or lua.luaL_loadfile(state, test.encode())
            or lua.lua_pcall(state, 0, 0, 0)
        )
    if failed:
        print("FAILED: " + lua.lua_tolstring(state, -1, None).decode("utf-8", "replace"))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
