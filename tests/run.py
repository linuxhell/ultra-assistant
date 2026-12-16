"""Runs the Ultra Assistant tests in Lua 5.1 (the Lua version of ESO), outside the game.

    pip install lupa
    python3 tests/run.py

Loads tests/stubs.lua (simulated game API), then the add-on files in the order of the manifest,
fires EVENT_ADD_ON_LOADED and runs tests/tests.lua. Also checks that the add-on creates no globals
besides its own table, its saved variables and its strings.
"""
import os
import re
import sys

import lupa.lua51 as lua51

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDON = os.path.join(ROOT, "UltraAssistant")


def main():
    runtime = lua51.LuaRuntime(unpack_returned_tuples=True)
    if runtime.eval("_VERSION") != "Lua 5.1":
        sys.exit("needs Lua 5.1")
    runtime.execute(open(os.path.join(ROOT, "tests", "stubs.lua"), encoding="utf-8").read())

    # reading a global that does not exist is an error (catches typos and names the game does not have);
    # only optional add-ons may be missing
    runtime.execute("""
        local optional = { FCOIS = true, LibCharacterKnowledge = true, TamrielTradeCentrePrice = true, TamrielTradeCentre = true, LibLazyCrafting = true }
        setmetatable(_G, { __index = function(_, name)
            if optional[name] then return nil end
            error("unknown global: " .. tostring(name), 2)
        end })
    """)

    globals_before = set(runtime.eval("(function() local t = {} for k in pairs(_G) do t[#t + 1] = k end return t end)()").values())

    manifest = open(os.path.join(ADDON, "UltraAssistant.txt"), encoding="utf-8").read().splitlines()
    for line in manifest:
        line = line.strip()
        if not line or line.startswith("#") or line.startswith(";") or not line.endswith(".lua"):
            continue
        path = os.path.join(ADDON, line)
        source = open(path, encoding="utf-8").read()
        runtime.execute(compile_chunk(runtime, source, line))

    runtime.execute("T.Fire(EVENT_ADD_ON_LOADED, 'OtherAddOn') T.Fire(EVENT_ADD_ON_LOADED, 'UltraAssistant')")

    globals_after = set(runtime.eval("(function() local t = {} for k in pairs(_G) do t[#t + 1] = k end return t end)()").values())
    new_globals = sorted(g for g in globals_after - globals_before
                         if not re.match(r"^SI_(ULTRAASSISTANT|BINDING_NAME_ULTRAASSISTANT)_", g))
    allowed = ["UltraAssistant", "UltraAssistantSavedVariables"]
    if new_globals != allowed:
        print("FAIL unexpected globals:", [g for g in new_globals if g not in allowed])
        sys.exit(1)
    print("globals ok:", ", ".join(new_globals))

    runtime.execute(open(os.path.join(ROOT, "tests", "tests.lua"), encoding="utf-8").read())


def compile_chunk(runtime, source, name):
    # load() gives the file name in error messages, like the game does
    loader = runtime.eval("function(source, name) local f, err = loadstring(source, '@' .. name) if not f then error(err) end return f end")
    runtime.globals()["__chunk"] = loader(source, name)
    return "__chunk() __chunk = nil"


if __name__ == "__main__":
    main()
