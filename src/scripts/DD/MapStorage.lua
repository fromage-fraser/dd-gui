-- Defining these helpers opens no files. All paths are relative to this profile.

local lfs = require "lfs"
local root = getMudletHomeDir():gsub("\\", "/") .. "/DD4Maps"
local base = root .. "/v2"
local store = {}
DD_GUI.MapStorage = store

-- On Windows symlinkattributes can return the last lock error for a
-- missing file. Confirm absence with stat before treating a path as new.
local function mode(path)
        local kind = lfs.symlinkattributes(path, "mode")
        if kind then return kind end
        local actual,err,code = lfs.attributes(path,"mode")
        if actual or code~=2 then error(err or ("Cannot inspect " .. path)) end
end

-- A trial can meet a server from before character maps. Keep the shared
-- mapper available there only while this profile has never switched.
function store.legacyAllowed()
        if mode(root) then return false end
        local owner = getMapUserData("dd_gui.map_owner")
        return not owner or owner == ""
end

local function directory(path)
        if not mode(path) then
                local ok, err = lfs.mkdir(path)
                assert(ok or mode(path) == "directory", "Cannot create " .. path .. " " .. tostring(err))
        end
        assert(mode(path) == "directory", "Cannot open map directory " .. path)
        return path
end

local function present(path)
        local kind = mode(path)
        assert(not kind or kind == "directory", "Unexpected map path " .. path)
        return kind ~= nil
end

local function replaceName(from, to)
        local ok, err = os.rename(from, to)
        assert(ok, "Cannot rename map file to " .. to .. " (" .. tostring(err) .. ")")
end

local function lock(dir)
        local path = dir .. "/writer"
        local kind = mode(path)
        assert(not kind or kind=="file", "Invalid map lock")
        local file = assert(io.open(path,"a+b"))
        if not lfs.lock(file,"w",0,1) then
                file:close()
                error("Cannot lock this map. Check for another open profile.")
        end
        return file
end

local function unlock(file)
        if file then
                lfs.unlock(file,0,1)
                file:close()
        end
end

function store.close(slot)
        if not slot then return end
        unlock(slot.oldLock)
        unlock(slot.lock)
        slot.lock, slot.oldLock = nil, nil
end

function store.token(value)
        return type(value) == "string" and #value == 32 and not value:find("[^0-9a-f]")
end

local function read(path)
        assert(lfs.symlinkattributes(path, "mode") == "file", "Missing map component " .. path)
        local file = assert(io.open(path, "rb"))
        local data, err = file:read("*a")
        assert(file:close())
        assert(data, err)
        assert(#data > 0 and #data == lfs.attributes(path, "size"), "Incomplete map component")
        return data
end

local function write(path, data)
        assert(not mode(path), "Map file already exists "..path)
        local file = assert(io.open(path, "wb"))
        local ok, err = file:write(data)
        local closed, closeErr = file:close()
        assert(ok, err)
        assert(closed, closeErr)
        assert(read(path) == data, "Short map write")
end

-- Adler-32 checks for accidental damage. Anyone who can edit this profile
-- can also edit the checksums.
local function fingerprint(data)
        local a, b = 1, 0
        for i = 1, #data do
                a = (a + data:byte(i)) % 65521
                b = (b + a) % 65521
        end
        return ("%d-%04x%04x"):format(#data, b, a)
end

local function native(dir)
        return dir .. "/native.dat"
end

local function number(n)
        assert(n >= 1 and n <= 99999999, "Map generation limit reached")
        return ("%08d"):format(n)
end

local function numbered(name)
        return #name == 8 and name:match("^%d+$") and tonumber(name)>0
end

-- A numbered directory can outlive a crash. Only a separate receipt
-- counts as a committed write. Keep the receipt outside that directory.
local function generations(path, legacy)
        local all, last, dirs, sealed = {}, 0, {}, {}
        for entry in lfs.dir(path) do
                local receipt = entry:match("^(%d+)%.ok$")
                if numbered(entry) then
                        assert(present(path .. "/" .. entry), "Missing save directory")
                        last = math.max(last, tonumber(entry))
                        dirs[entry] = true
                elseif receipt and numbered(receipt) and not legacy then
                        sealed[receipt] = true
                        last = math.max(last,tonumber(receipt))
                end
        end
        for name in pairs(dirs) do
                local dir = path .. "/" .. name
                if legacy then
                        if mode(dir .. "/manifest.json") then sealed[name] = true end
                elseif not sealed[name] and not mode(dir .. "/pending") and mode(dir .. "/manifest.json") then
                        -- Include the damaged entry so it cannot be skipped
                        -- silently. Explicit recovery can pick an older one.
                        sealed[name] = true
                end
        end
        for name in pairs(sealed) do all[#all+1] = name end
        table.sort(all)
        return all, last
end

local function reserve(path,last)
        local name = number(last+1)
        local dir = path .. "/" .. name
        assert(lfs.mkdir(dir))
        return dir,name
end

local function seal(path,name,data)
        local dir = path .. "/" .. name
        write(dir.."/pending",fingerprint(data))
        write(dir.."/manifest.json",data)
        return function() replaceName(dir.."/pending",path.."/"..name..".ok") end
end

local function manifest(path,name,legacy)
        local dir = path .. "/" .. name
        assert(present(dir), "Missing map directory " .. dir)
        local bytes = read(dir .. "/manifest.json")
        if not legacy then
                assert(read(path.."/"..name..".ok")==fingerprint(bytes), "Damaged map record " .. name)
        end
        return bytes
end

-- Use a reserved scratch directory. A native save alone can succeed
-- even when Lua cannot open or rename the longer journal filenames.
local function probe(path)
        local dir = directory(path.."/00000000")
        local a,b = dir.."/pending",dir.."/manifest.json"
        for _,file in ipairs({a,b}) do
                if mode(file) then
                        assert(mode(file)=="file", "Unexpected probe file "..file)
                        assert(os.remove(file))
                end
        end
        write(a,"probe")
        replaceName(a,b)
        assert(read(b)=="probe")
        assert(os.remove(b))
        assert(lfs.rmdir(dir))
end

local restored
local function capture(path)
        local scratch = path.."/capture.dat"
        assert(not mode(scratch) or mode(scratch)=="file")
        assert(saveMap(scratch), "Cannot save resident map")
        return scratch,read(scratch)
end

-- A native round trip can change the room order. Keep the exact bytes
-- of the restored view until retry so a new edit still gets its own copy.
function store.restoreResident(file)
        restored = nil
        local path = root.."/unsaved"
        local guard = lock(path)
        local ok,err = pcall(function()
                local dir = assert(file:match("^(.*)/native%.dat$"))
                local check = read(dir.."/checksum")
                assert(fingerprint(read(file))==check)
                assert(loadMap(file))
                local scratch,bytes = capture(path)
                restored = {file=file,check=check,bytes=bytes}
                assert(os.remove(scratch))
        end)
        unlock(guard)
        return ok,err
end

-- Unassigned snapshots never become character checkpoints.
function store.preserve()
        if not next(getRooms()) then return end
        local owner = getMapUserData("dd_gui.map_owner")
        if owner and owner ~= "" then return end
        directory(root)
        local path = directory(root .. "/unsaved")
        local guard = lock(path)
        local ok,result = pcall(function()
                local _,last = generations(path)
                local scratch,bytes = capture(path)
                local prior = restored
                restored = nil
                if prior and prior.bytes == bytes and fingerprint(read(prior.file))==prior.check then
                        assert(os.remove(scratch))
                        return prior.file
                end
                if last>0 then
                        local previous = path.."/"..number(last)
                        if mode(previous.."/checksum") and read(previous.."/checksum")==fingerprint(bytes)
                           and read(native(previous))==bytes then
                                assert(os.remove(scratch))
                                return native(previous)
                        end
                end
                local dir = reserve(path,last)
                replaceName(scratch,native(dir))
                assert(read(native(dir))==bytes)
                write(dir.."/pending",fingerprint(bytes))
                replaceName(dir.."/pending",dir.."/checksum")
                return native(dir)
        end)
        unlock(guard)
        assert(ok,result)
        return result
end

local function ownerRecord(slot)
        return slot.owner .. "\n" .. fingerprint(slot.owner)
end

-- A missing slot still has a record of the completed switch.
local function allocate(slot)
        local last,owners,ids,folders = 0,{},{},{}
        for entry in lfs.dir(base) do
                local id,kind = entry:match("^(%d+)%.(%a+)$")
                if id and numbered(id) and (kind=="start" or kind=="done") then
                        local data = read(base.."/"..entry)
                        local world,character,check = data:match("^(%x+)/(%x+)\n(.+)$")
                        assert(store.token(world) and store.token(character), "Unreadable map identity "..id)
                        local owner = world.."/"..character
                        assert(check==fingerprint(owner) and not ids[id] and not owners[owner],
                                "Damaged or duplicate map identity "..id)
                        owners[owner],ids[id] = id,kind
                        last = math.max(last,tonumber(id))
                elseif numbered(entry) then
                        folders[#folders+1] = entry
                end
        end
        for _,id in ipairs(folders) do
                assert(ids[id], "Missing owner for map slot "..id)
        end
        local id = owners[slot.owner]
        if not id then
                id = number(last+1)
                local tmp = base.."/new"
                if mode(tmp) then
                        assert(mode(tmp)=="file")
                        assert(os.remove(tmp))
                end
                write(tmp,ownerRecord(slot))
                replaceName(tmp,base.."/"..id..".start")
        end
        slot.path = base.."/"..id
        slot.starting = ids[id]~="done"
        if not slot.starting then assert(present(slot.path),"Missing character map "..id) end
        directory(slot.path)
        slot.lock = lock(slot.path)
        local journal = slot.path.."/u"
        if not slot.starting then assert(present(journal),"Missing map updates") end
        directory(journal)
        local ok,err = pcall(probe,journal)
        if not ok then
                error("Cannot write and rename a map update. Check permissions, space and profile path length. "..tostring(err))
        end
end

-- A v1 path can be too long for stat even though the directory exists.
-- Check the parent listing before treating this as a brand new character.
local function child(parent,name)
        for entry in lfs.dir(parent) do
                if entry==name then
                        local path = parent.."/"..name
                        assert(present(path), "Cannot open the old trial folder "..path)
                        return path
                end
        end
end

local function previousSlot(slot,identity)
        local old = child(root,"v1")
        local world = old and child(old,identity.world)
        local path = world and child(world,identity.character)
        if path then
                slot.oldLock = lock(path)
                slot.legacy = path
        end
end

function store.open(identity)
        local w,c = identity.world,identity.character
        assert(store.token(w) and store.token(c))
        local slot = {owner=w.."/"..c, personal={}, areas={}, preview=identity.mode=="preview"}
        if identity.temporary then return slot end
        directory(root)
        directory(base)
        local guard = lock(base)
        local ok,err = pcall(allocate,slot)
        unlock(guard)
        if ok and slot.starting then ok,err = pcall(previousSlot,slot,identity) end
        if not ok then store.close(slot) error(err) end
        return slot
end

local function envelope(slot, name, data)
        return {version = 1, owner = slot.owner, generation = name, data = data}
end

local function verify(slot, name, path, bytes)
        local dir = path .. "/" .. name
        local function unpackFile(file)
                local record = yajl.to_value(file)
                assert(type(record) == "table" and record.version == 1 and
                        record.owner == slot.owner and record.generation == name and
                        type(record.data) == "table", "Map owner or generation mismatch")
                return record.data
        end
        local checks = unpackFile(bytes)
        local function component(file)
                local bytes = read(dir .. "/" .. file)
                assert(checks[file] == fingerprint(bytes), "Damaged map component " .. file)
                return bytes
        end
        component("native.dat")
        return unpackFile(component("personal.json")), unpackFile(component("areas.json"))
end

local key = "dd_gui.map_owner"
local generationKey = key..".generation"
local startedKey = "dd_gui.map.started"
local liveKey = key..".loaded"
local activation = 0

-- Each saved file predates this in-memory tag. Even opening today's
-- checkpoint over unsaved edits must stop a route.
local function tagLive(slot)
        activation = activation+1
        slot.live = tostring(getEpoch()).."/"..activation.."/"..slot.generation
        assert(setMapUserData(liveKey,slot.live))
end

function store.matches(slot)
        if not slot or (slot.live and getMapUserData(liveKey)~=slot.live) then return false end
        if not slot.path then
                return getMapUserData(key)=="temporary" and getMapUserData(generationKey)==slot.generation
        end
        return slot.lock and getMapUserData(key)==slot.owner and
                getMapUserData(generationKey)==slot.generation and getMapUserData(startedKey)=="1"
end

local function identityFile(slot)
        local path = slot.path .. (slot.starting and ".start" or ".done")
        assert(read(path)==ownerRecord(slot),"Map identity changed on disk")
end

function store.restore(slot)
        assert(loadMap(slot.file),"Cannot reopen "..slot.file)
        slot.live = nil
        if slot.legacy and not getMapUserData(startedKey) then
                -- Early trial files predate the starter tag. The manifest
                -- and both native identity fields must still agree.
                assert(setMapUserData(startedKey,"1"))
        end
        assert(store.matches(slot) and next(getRooms()),"Wrong character or map generation")
        tagLive(slot)
        return true
end

function store.load(slot,recovery)
        if slot.path then
                local all,last = generations(slot.path)
                slot.last = last
                if #all>0 then slot.legacy = nil end
                if slot.legacy then all = generations(slot.legacy,true) end
                local name = all[#all]
                if recovery then
                        local found = false
                        for _,id in ipairs(all) do if id==recovery then found=true end end
                        assert(found,"Choose a complete generation for this character")
                        name = recovery
                end
                if name then
                        local path = slot.legacy or slot.path
                        slot.personal,slot.areas = verify(slot,name,path,manifest(path,name,slot.legacy))
                        slot.file,slot.generation = native(path.."/"..name),name
                        store.restore(slot)
                        return
                end
                assert(slot.starting and not slot.legacy,
                        "No complete character map. Restore the slot from backup before retrying.")
        end
        assert(loadMap(DD_GUI.package_path.."/maps/mud_school.dat"), "Cannot open Mud School")
        assert(roomExists(3700) and roomExists(3726) and not roomExists(3727) and
                table.size(getRooms())==37, "Unexpected starter map")
        assert(setMapUserData(key,slot.path and slot.owner or "temporary"))
        slot.generation = slot.path and "starting" or "temporary"
        assert(setMapUserData(generationKey,slot.generation))
        assert(setMapUserData(startedKey,"1"))
        tagLive(slot)
end

local function checkpoint(slot,first)
        local dir,name = reserve(slot.path,slot.last)
        slot.last = slot.last+1
        local file = native(dir)
        assert(setMapUserData(generationKey,name))
        assert(saveMap(file),"Cannot write "..file)
        local checks = {["native.dat"]=fingerprint(read(file))}
        for _,part in ipairs({"personal","areas"}) do
                local item = part..".json"
                local data = yajl.to_string(envelope(slot,name,slot[part]))
                write(dir.."/"..item,data)
                checks[item] = fingerprint(data)
        end
        local publish = seal(slot.path,name,yajl.to_string(envelope(slot,name,checks)))
        verify(slot,name,slot.path,read(dir.."/manifest.json"))
        if first then
                local size = table.size(getRooms())
                assert(loadMap(file),"Cannot reopen first character map")
                assert(table.size(getRooms())==size and getMapUserData(key)==slot.owner and
                        getMapUserData(generationKey)==name and getMapUserData(startedKey)=="1",
                        "The first character map didn't reopen correctly")
        end
        publish()
        slot.file,slot.generation = file,name
        tagLive(slot)
end

function store.save(slot)
        if not slot.path then return end
        assert(store.matches(slot),"Cannot verify the active map owner or generation")
        identityFile(slot)
        assert(next(getRooms()),"Refusing to checkpoint an empty character map")
        local ok,err = pcall(checkpoint,slot,false)
        if not ok then
                -- Leave unsaved work available for ddmap retry.
                if getMapUserData(key)==slot.owner then setMapUserData(generationKey,slot.generation) end
                error(err)
        end
end

-- Finish only after the drawing has replayed any earlier trial updates.
-- A crash between publication and this rename resumes the same checkpoint.
function store.finish(slot)
        if not slot.starting then return end
        identityFile(slot)
        if slot.legacy or not slot.file then
                if slot.legacy then slot.areas.through = 0 end
                slot.sequence = 0
                checkpoint(slot,true)
        end
        assert(store.matches(slot))
        replaceName(slot.path..".start",slot.path..".done")
        slot.starting,slot.legacy = false,nil
        unlock(slot.oldLock)
        slot.oldLock = nil
end

local function unpackChange(slot, name, data)
        local check, body = data:match("^([%x%-]+)\n(.*)$")
        assert(check and fingerprint(body) == check, "Damaged area update")
        local record = yajl.to_value(body)
        assert(record.version == 1 and record.generation == name and record.owner == slot.owner,
                "Area update belongs to another map")
        return record.data
end

function store.replay(slot,recovery,apply)
        if not slot.path then return end
        local path = slot.legacy and slot.legacy.."/updates" or slot.path.."/u"
        local all,last = {},0
        if present(path) then all,last = generations(path,slot.legacy) end
        slot.sequence = last
        local mark = slot.areas.through or 0
        if not recovery then
                assert(mark<=last, "Incomplete map history")
                for _,name in ipairs(all) do
                        if tonumber(name)>mark then
                                local record = unpackChange(slot,name,manifest(path,name,slot.legacy))
                                if not slot.legacy then
                                        assert(record.previous==mark,"Missing committed map update")
                                end
                                apply(record)
                                mark = tonumber(name)
                        end
                end
        end
        slot.areas.through = recovery and last or mark
end

function store.stage(slot,change)
        if not slot.path then return function() end end
        assert(store.matches(slot),"Wrong map owner or generation")
        identityFile(slot)
        local path = slot.path.."/u"
        local dir,name = reserve(path,slot.sequence)
        slot.sequence = slot.sequence+1
        change.previous = slot.areas.through or 0
        local body = yajl.to_string(envelope(slot,name,change))
        local publish = seal(path,name,fingerprint(body).."\n"..body)
        unpackChange(slot,name,read(dir.."/manifest.json"))
        return function()
                assert(store.matches(slot),"Map changed during the update")
                publish()
                slot.areas.through = tonumber(name)
        end
end
