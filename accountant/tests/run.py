"""runs the addon in lua 5.1 against a fake game. you need: pip install lupa"""
import pathlib, sys
from lupa import lua51

here = pathlib.Path(__file__).parent
addon = here.parent / "SweatyGuildAccountant"
lua = lua51.LuaRuntime(unpack_returned_tuples=True)
lua.globals().TEST_DIR = str(here)
lua.globals().ADDON_DIR = str(addon)
lua.globals().EXPORT_TO = sys.argv[1] if len(sys.argv) > 1 else None
lua.globals().REAL_DATA = sys.argv[2] if len(sys.argv) > 2 else None
lua.execute((here / "scenarios.lua").read_text())
