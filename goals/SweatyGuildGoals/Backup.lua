-- a backup is text: one guild, or everything
local _, ns = ...

local BACKUP = "SweatyGuildGoals:"
local LEFT_OUT = { undo = true, undoAll = true, debug = true }

function ns.Pack(t)
  local C = C_EncodingUtil
  return C.EncodeBase64(C.CompressString(C.SerializeCBOR(t)))
end
function ns.Unpack(text)
  local ok, t = pcall(function()
    local C = C_EncodingUtil
    return C.DeserializeCBOR(C.DecompressString(C.DecodeBase64(text)))
  end)
  return ok and type(t) == "table" and t or nil
end

function ns.BackupText(name)
  local backup = { version = ns.db.version, t = time(), by = ns.Me() }
  if name then
    backup.guild, backup.books = name, CopyTable(ns.db.guilds[name])
    backup.books.canEdit = nil -- that's about you
  else
    backup.all = {}
    for key, value in pairs(ns.db) do if not LEFT_OUT[key] then backup.all[key] = value end end
  end
  return BACKUP .. ns.Pack(backup)
end

function ns.ReadBackup(text)
  local code = text:gsub("%s", ""):match(BACKUP .. "([%w+/=]+)")
  local backup = code and ns.Unpack(code)
  if not backup or not backup.books and not backup.all or backup.version > ns.db.version then return nil end
  if backup.books then ns.FillGuild(backup.books) end
  return backup
end

-- what it has for one guild, as we'd save it now
function ns.BooksIn(backup, name)
  if backup.guild == name then return backup.books end
  local guild = backup.all and backup.all.guilds[name]
  if not guild then return nil end
  guild = CopyTable(guild)
  ns.FillGuild(guild)
  return guild
end

-- lines from chat and the guild bank you'd lose, because they aren't in there
function ns.NotInBackup(backup)
  local function Count(guild)
    local count = {}
    local function Add(...)
      local line = strjoin("|", tostringall(...))
      count[line] = (count[line] or 0) + 1
    end
    for _, gift in ipairs(guild and guild.gifts or {}) do Add(gift.t, gift.who, gift.item, gift.qty, gift.copper) end
    for tab, lines in pairs(guild and guild.log or {}) do
      for _, line in ipairs(lines) do Add(tab, line.kind, line.who, line.item, line.qty, line.copper) end
    end
    for _, line in ipairs(guild and guild.told or {}) do Add("told", line.who, line.item, line.qty, line.copper) end
    return count
  end
  local n = 0
  for name, guild in pairs(ns.db.guilds) do
    if backup.all or name == backup.guild then
      local there = Count(backup.all and backup.all.guilds[name] or backup.books)
      for line, times in pairs(Count(guild)) do n = n + math.max(0, times - (there[line] or 0)) end
    end
  end
  return n
end

-- into the same table, the minimap button holds on to its part
local function Overwrite(t, from)
  for k in pairs(t) do if from[k] == nil then t[k] = nil end end
  for k, v in pairs(from) do
    if type(v) == "table" and type(t[k]) == "table" then Overwrite(t[k], v) else t[k] = v end
  end
end

-- what you had goes in undo. the guild info has to follow the backup, if you can edit that
function ns.PutBack(backup)
  local db, back = ns.db, {}
  if backup.all then
    local settings = db.settings
    db.undoAll = { t = time(), text = ns.BackupText() }
    for key in pairs(db) do if not LEFT_OUT[key] then db[key] = nil end end
    for key, value in pairs(backup.all) do db[key] = value end
    Overwrite(settings, backup.all.settings)
    db.settings = settings
    ns.FillSave()
    for _, guild in pairs(db.guilds) do back[#back + 1] = guild end
  else
    local was, guild = db.guilds[backup.guild], backup.books
    if was then db.undo[backup.guild] = { t = time(), text = ns.BackupText(backup.guild) } end
    guild.canEdit = was and was.canEdit
    db.guilds[backup.guild], back[1] = guild, guild
  end
  for _, guild in ipairs(back) do
    for _, goal in ipairs(guild.canEdit and guild.goals or {}) do if not goal.over then goal.live = nil end end
  end
  ns.Log("restored %s of %s, %s", backup.guild or "everything", date("%m-%d %H:%M", backup.t), backup.by)
  C_GuildInfo.GuildRoster()
  ns.Changed()
end
