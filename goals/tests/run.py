"""runs the addon in lua 5.1 against a fake game. you need: pip install lupa"""
import pathlib
from lupa import lua51

here = pathlib.Path(__file__).parent
lua = lua51.LuaRuntime(unpack_returned_tuples=True)
lua.globals().TEST_DIR = str(here)
lua.globals().ADDON_DIR = str(here.parent / "SweatyGuildGoals")
lua.execute((here / "scenarios.lua").read_text())
