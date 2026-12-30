"""runs the Windows helper against a fake Blizzard. you need powershell 7 (pwsh). windows only
does the scheduling part, so that isn't in here"""
import base64, email.utils, http.server, json, os, pathlib, shutil, subprocess, sys, tempfile, threading, time, zipfile
import xml.dom.minidom

tools = pathlib.Path(__file__).parent.parent / "SweatyGuildAccountant_Data" / "Tools"
pwsh = os.environ.get("PWSH") or shutil.which("pwsh")
if not pwsh:
    sys.exit("pwsh not found")

blizzard = {"t": 0, "houses": {}, "asked": []}


class Fake(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def answer(self, status, body=b"", **headers):
        self.send_response(status)
        for name, value in headers.items():
            self.send_header(name.replace("_", "-"), value)
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        self.rfile.read(int(self.headers["Content-Length"]))
        good = self.headers["Authorization"] == "Basic " + base64.b64encode(b"id:right").decode()
        self.answer(200 if good else 401, b'{"access_token":"token"}' if good else b"{}", Content_Type="application/json")

    def do_GET(self):
        blizzard["asked"].append(self.path)
        made = email.utils.formatdate(blizzard["t"], usegmt=True)
        if self.headers.get("If-Modified-Since") == made:
            return self.answer(304)
        house = self.path.split("?")[0].split("/auctions/")[1]
        body = json.dumps({"auctions": blizzard["houses"].get(house, [])}).encode()
        self.answer(200, body, Last_Modified=made, Content_Type="application/json")


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fake)
threading.Thread(target=server.serve_forever, daemon=True).start()
url = f"http://127.0.0.1:{server.server_port}"

root = pathlib.Path(tempfile.mkdtemp())
addons, saved = root / "AddOns", root / "WTF" / "Account" / "ME" / "SavedVariables"
data = addons / "SweatyGuildAccountant_Data"
spares = [addons / f"SweatyGuildAccountant_Data{i}" for i in range(1, 4)]
old = [addons / f"SweatyGuildAccountant_Data{i}" for i in range(4, 9)]
out = root / "Documents" / "Sweaty Guild Accountant"
for folder in (data, addons / "SweatyGuildAccountant_Database", saved, out.parent, *old):
    folder.mkdir(parents=True)
for file in ("SweatyGuildAccountant_Data.toc", "Data.lua", "Status.lua"):
    shutil.copy(tools.parent / file, data)


def settings(**keys):
    lines = "".join(f'["{name}"] = {json.dumps(value)},\n' for name, value in keys.items())
    (saved / "SweatyGuildAccountant_Data.lua").write_text("\nSweatyGuildAccountantKeys = {\n" + lines + "}\n")


def run():
    r = subprocess.run([pwsh, "-NoProfile", "-File", tools / "auction-data.ps1", "-StateFolder", root / "state", "-DataFolder", data,
                        "-WtfFolder", root / "WTF", "-TokenUrl", url + "/token", "-ApiUrl", url], capture_output=True, text=True,
                       env={**os.environ, "HOME": str(root)})
    status = (data / "Status.lua").read_text()
    for key in ("right", "wrong"):
        assert key not in r.stdout + r.stderr + status, "a key got printed"
    return r.stdout + status


def expect(text, *parts):
    for part in parts:
        assert part in text, f"no {part!r} in:\n{text}"


def stack(id, item, qty, price, left="VERY_LONG"):
    return {"id": id, "item": {"id": item}, "quantity": qty, "unit_price": price, "time_left": left}


def gear(id, item, price, bonus=()):
    return {"id": id, "item": {"id": item, "bonus_lists": list(bonus)}, "quantity": 1, "buyout": price, "time_left": "VERY_LONG"}


try:
    expect(run(), "No keys yet", "start it again")
    assert all((spare / f"{spare.name}.toc").exists() and (spare / "Data.lua").exists() for spare in spares)
    settings(clientId="id", secret="right")
    said = run()
    expect(said, "Which auction house?")
    assert "start it again" not in said, "the folders were there already"
    assert not blizzard["asked"], "asked before it knew the house"
    settings(clientId="id", secret="wrong", faction=114, neutral=117)
    expect(run(), "didn't accept the keys")
    print("ok    says what's missing")

    settings(clientId="id", secret="right", faction=114, neutral=117)
    now = int(time.time()) - 7200
    blizzard["t"] = now
    blizzard["houses"] = {"114/commodities": [stack(1, 10, 20, 100), stack(2, 10, 5, 90), stack(3, 10, 7, 200), stack(4, 10, 3, 80, "SHORT")],
                          "114": [gear(5, 20, 9000, (7, 3)), gear(6, 21, 50)], "117": [gear(9, 20, 30000, (7, 3))]}
    run()
    expect((data / "Data.lua").read_text(), f"[114] = {{ t = {now}", f"[117] = {{ t = {now}", '["10"]="80,35,0,0"', '["20+3+7"]="9000,1,0,0"', '["20+3+7"]="30000,1,0,0"')
    assert all("/114" in path or "/117" in path for path in blizzard["asked"]), blizzard["asked"]
    assert all("namespace=dynamic-forever-us" in path for path in blizzard["asked"]), blizzard["asked"]
    print("ok    writes the lowest price and how many are listed, for your houses")

    # an hour later: 8 bought from a stack, the 5 cheap ones and the sword gone. the 7 dear
    # ones were cancelled, and the short one just ran out
    blizzard["t"] = now + 3600
    blizzard["houses"] = {"114/commodities": [stack(1, 10, 12, 100)], "114": [gear(6, 21, 50)], "117": [gear(9, 20, 30000, (7, 3))]}
    run()
    text = (data / "Data.lua").read_text()
    expect(text, '["10"]="100,12,13,60"', '["20+3+7"]="0,0,1,60"')
    print("ok    counts what sold, not what was cancelled or ran out")

    assert all((spare / "Data.lua").read_text() == text for spare in spares)
    assert not [folder for folder in old if folder.exists()], "there were eight up to 1.0.6"
    toc = (spares[2] / "SweatyGuildAccountant_Data3.toc").read_text()
    expect(toc, "Interface: 16001", "auction data 3\n", "LoadOnDemand: 1\n## Dependencies: SweatyGuildAccountant\n", "\nData.lua\nStatus.lua")
    assert "SavedVariables" not in toc, "the keys belong to the first one"
    assert not list((addons / "SweatyGuildAccountant_Database").iterdir()), "wrote in somebody else's folder"
    expect(run(), "No newer copy yet")
    assert (data / "Data.lua").read_text() == text
    print("ok    copies for the button, and leaves the data alone without a newer one")

    # it used to call them faction and neutral. those numbers carry on, next to the house of a new character
    state = root / "state"
    for kind in ("items", "commodities"):
        (state / f"114-{kind}.tsv").rename(state / f"faction-{kind}.tsv")
        (state / f"117-{kind}.tsv").rename(state / f"neutral-{kind}.tsv")
    sales = (state / "sales.tsv").read_text()
    (state / "sales.tsv").write_text(sales.replace("\t114-", "\tfaction-").replace("\t117-", "\tneutral-"))
    settings(clientId="id", secret="right", faction=114, neutral=117, houses="124")
    blizzard["t"], blizzard["asked"] = now + 7200, []
    blizzard["houses"] = {"114/commodities": [stack(1, 10, 10, 100)], "124/commodities": [stack(11, 10, 3, 700)]}
    run()
    faction, neutral, new = (data / "Data.lua").read_text().split("] = {")[1:]
    expect(faction, '["10"]="100,10,15,120"')
    expect(neutral, '["20+3+7"]="0,0,1,120"')
    expect(new, f"t = {now + 7200}", '["10"]="700,3,0,0"', "feed.houses[114], feed.houses[117]")
    assert len(blizzard["asked"]) == 6 and not list(state.glob("faction*")) and "faction" not in (state / "sales.tsv").read_text()
    print("ok    one more character's auction house, and the sales so far stay")

    # a second WoW account: no keys of its own, and played last
    other = root / "WTF" / "Account" / "OTHER" / "SavedVariables"
    other.mkdir(parents=True)
    (other / "SweatyGuildAccountant_Data.lua").write_text('\nSweatyGuildAccountantKeys = {\n["region"] = "us",\n["houses"] = "110 114",\n}\n')
    os.utime(other / "SweatyGuildAccountant_Data.lua", (time.time() + 60,) * 2)
    blizzard["t"], blizzard["asked"] = now + 10800, []
    expect(run(), "Fetched a newer copy")
    assert {path.split("?")[0].split("/auctions/")[1].split("/")[0] for path in blizzard["asked"]} == {"110", "114", "117", "124"}, blizzard["asked"]
    print("ok    two WoW accounts: the keys of the one, the auction houses of both")

    # the lua tests save a made up ledger where you tell them to
    subprocess.run([sys.executable, pathlib.Path(__file__).parent / "run.py", saved / "SweatyGuildAccountant.lua"], check=True, capture_output=True)
    # and your own ledger used to be in the guild's folder
    mine = out / "Everything (private)"
    (out / "Old Guild").mkdir(parents=True)
    for name in ("My personal ledger.xlsx", "My personal ledger (other account).xlsx", "Old Guild guild ledger.xlsx"):
        (out / "Old Guild" / name).write_text(name)
    r = subprocess.run([pwsh, "-NoProfile", "-File", tools / "export-ledger.ps1", "-WtfFolder", root / "WTF", "-OutFolder", out], capture_output=True, text=True)
    assert r.returncode == 0, r.stdout + r.stderr
    assert (mine / "My personal ledger, Old Guild (other account).xlsx").read_text() == "My personal ledger (other account).xlsx"
    (mine / "My personal ledger, Old Guild (other account).xlsx").unlink()
    (mine / "My personal ledger, Old Guild.xlsx").unlink()
    assert [f.name for f in (out / "Old Guild").iterdir()] == ["Old Guild guild ledger.xlsx"]
    shutil.rmtree(out / "Old Guild")
    books = list(out.glob("*/*.xlsx"))
    assert sorted(f"{b.parent.name}/{b.name}" for b in books) == [
        "Everything (private)/My personal ledger, Test Guild.xlsx", "Test Guild/Test Guild guild ledger.xlsx"], list(out.rglob("*"))
    total, = mine.glob("Backups/*.txt")
    assert total.read_text().startswith("SweatyGuildAccountant:")
    backup, = out.glob("Test Guild/Backups/*, 10 rows.txt")
    assert backup.read_text().startswith("SweatyGuildAccountant:")
    assert len(list(out.glob("Test Guild/*.txt"))) == 3 and not list(out.glob("*.*")), list(out.rglob("*"))
    saves = saved / "SweatyGuildAccountant.lua", other / "SweatyGuildAccountant.lua"
    saves[1].write_text(saves[0].read_text().replace("Test Guild", "Other Guild"))
    export = [pwsh, "-NoProfile", "-File", tools / "export-ledger.ps1", "-WtfFolder", root / "WTF", "-OutFolder", out]
    subprocess.run(export, check=True, capture_output=True)
    assert len(list(out.glob("Test Guild/*.*"))) == 4 and len(list(out.glob("Other Guild/*.*"))) == 4, list(out.rglob("*"))
    shutil.copy(*saves)
    subprocess.run(export, check=True, capture_output=True)
    assert (out / "Test Guild" / "Test Guild guild ledger (other account).xlsx").exists() and len(list(out.glob("Test Guild/*.*"))) == 8
    assert (mine / "My personal ledger, Test Guild (other account).xlsx").exists() and len(list(mine.glob("Backups/*"))) == 2
    assert len(list(out.glob("Test Guild/Backups/*"))) == 2, "one of each"
    print("ok    two WoW accounts: both get their spreadsheets, also in the same guild")

    # the last one of a day, for the last 5 days. the ones of the other account have their own 5
    keep, hers = out / "Test Guild" / "Backups", [f.name for f in out.glob("Test Guild/Backups/*account*")]
    was = sorted(f.name for f in keep.iterdir())
    assert len(was) == 2 and len(hers) == 1 and was[0] > "2005", was
    for day in range(1, 8):
        for rows, minute in ((9, 1), (10, 3), (8, 2)):
            for account in ("", " (other account)"):
                file = keep / f"2004-01-0{day}, {rows} rows{account}.txt"
                file.write_text("old")
                os.utime(file, (1073000000 + day * 86400 + minute * 60,) * 2)
    (keep / "2003-01-01, before the raid.txt").write_text("somebody's own")
    subprocess.run(export, check=True, capture_output=True)
    assert sorted(f.name for f in keep.iterdir()) == sorted(was + ["2003-01-01, before the raid.txt"] + [
        f"2004-01-0{day}, 10 rows{account}.txt" for day in range(4, 8) for account in ("", " (other account)")]), list(keep.iterdir())
    for file in keep.glob("200[34]*"):
        file.unlink()
    print("ok    old backups go away, nothing else does")

    # the game gets told how old the last backup is, also when there's nothing new to write
    made = int(backup.stat().st_mtime)
    assert made < time.time() - 86400, "when the game saved it, not when we did"
    for _ in range(2):
        run()
        expect((data / "Status.lua").read_text(), "FeedStatus = {", f'SweatyGuildAccountantBackups = {{ ["Everything (private)"] = {made}, ["Other Guild"] = {made}, ["Test Guild"] = {made} }}')
    assert (spares[0] / "Status.lua").read_text() == (data / "Status.lua").read_text()
    print("ok    backups, and how old they are")
    cells = ""
    for book in books:
        with zipfile.ZipFile(book) as z:
            assert z.testzip() is None
            for name in z.namelist():
                if name.endswith(".xml"):
                    xml.dom.minidom.parseString(z.read(name))
                    cells += z.read(name).decode()
    expect(cells, "Copper Ore", "Blade &lt;1&gt;")
    assert "not this" not in cells
    print("ok    turns the ledger into two spreadsheets, the guild's and your own, each in its own folder")

    # only windows can schedule, so skip that line
    stop = f"function Unregister-ScheduledTask {{}}; & '{tools / 'auction-data.ps1'}' -Remove -StateFolder '{root / 'state'}' -DataFolder '{data}'"
    subprocess.run([pwsh, "-NoProfile", "-Command", stop], check=True, capture_output=True)
    assert sorted(f.name for f in addons.iterdir()) == ["SweatyGuildAccountant_Data", "SweatyGuildAccountant_Database"]
    assert not (root / "state").exists() and (data / "Data.lua").read_text() == "-- Turned off.\n"
    print("ok    stops, and takes its folders along")
finally:
    server.shutdown()
    shutil.rmtree(root)
