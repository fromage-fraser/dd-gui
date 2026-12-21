-- Defining these helpers opens no files. All paths are relative to this profile.

local lfs = require "lfs"
local home = getMudletHomeDir():gsub("\\", "/")
local root = home.."/DD4Maps"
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

-- An optional short Windows alias must point to the very same profile.
-- Qt can write Unicode paths that the Lua file library cannot enumerate.
local located,storageHome
local function location()
        if located then return end
        local path = home
        local alias = os.getenv("DD4_MAP_SHORT_HOME")
        if alias and alias~="" then
                alias=alias:gsub("\\","/"):gsub("/+$","")
                assert(alias:match("^[A-Za-z]:/") and not alias:find("[\128-\255]") and
                        lfs.attributes(alias,"mode")=="directory","Check DD4_MAP_SHORT_HOME")
                local name="/dd"..tostring(getEpoch()):gsub("%D","")
                local temp=alias..name
                assert(lfs.mkdir(temp),"Cannot test the profile alias")
                local ok=saveMap(home..name.."/check.dat")
                local file=temp.."/check.dat"
                local match=ok and mode(file)=="file" and #read(file)>0
                if match then assert(os.remove(file)) end
                assert(lfs.rmdir(temp))
                assert(match,"The short path does not point to this Mudlet profile")
                path=alias
        end
        local ok,normal,short = pcall(function()
                assert(lfs.attributes(path,"mode")=="directory")
                local found,compact=false,false
                for name in lfs.dir(path) do
                        if name=="DD4Maps" or (package.config:sub(1,1)=="\\" and name:lower()=="dd4maps") then found=true end
                        if name:lower()==".dm" then compact=true end
                end
                return found,compact
        end)
        assert(ok,"Cannot read this profile name. Try a short Windows alias with DD4_MAP_SHORT_HOME.")
        assert(not (normal and short),"Two map folders found. Check DD4Maps and .dm before retrying.")
        local compact=short or (not normal and package.config:sub(1,1)=="\\" and #path>214)
        root=path..(compact and "/.dm" or "/DD4Maps")
        base=root.."/v2"
        if compact and short then
                assert(present(root) and mode(root.."/dd4")=="file" and read(root.."/dd4")=="DD4Maps",
                        "Unrecognised short map folder")
        end
        storageHome=path
        located=true
end

-- A trial can meet a server from before character maps. Keep the shared
-- mapper available there only while this profile has never switched.
function store.legacyAllowed()
        location()
        if mode(root) then return false end
        local owner = getMapUserData("dd_gui.map_owner")
        return not owner or owner == ""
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
        location()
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
        location()
        directory(root)
        if root:sub(-4)=="/.dm" and not mode(root.."/dd4") then write(root.."/dd4","DD4Maps") end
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

-- Keep the choice beside the slot. Rolling the map back mustn't undo it.
function store.disabled(id)
        location()
        if not mode(base) then return false end
        local owner=id.world.."/"..id.character
        for name in lfs.dir(base) do
                local n=name:match("^(%d+)%.done$")
                if n and numbered(n) and read(base.."/"..name)==ownerRecord({owner=owner}) then
                        local path=base.."/"..n.."/off"
                        if not mode(path) then return false end
                        assert(read(path)==ownerRecord({owner=owner}))
                        return true
                end
        end
        return false
end

function store.preference(slot,off)
        assert(slot and slot.path and not slot.starting)
        identityFile(slot)
        local path=slot.path.."/off"
        if mode(path) then
                assert(read(path)==ownerRecord(slot))
                if not off then assert(os.remove(path)) end
        elseif off then
                local tmp=slot.path.."/off.tmp"
                write(tmp,ownerRecord(slot))
                assert(os.rename(tmp,path))
        end
end

-- Keep the exact shared file, independent of any edits still in memory.
-- Never replace a first backup or turn a failed copy into a new map.
function store.original(slot)
        if not slot.starting then return end
        local dst=root.."/original.dat"
        if mode(dst) then
                local saved=read(dst)
                assert(read(root.."/original.ok")==fingerprint(saved),"Check the original map backup")
                return dst
        end
        assert(not mode(root.."/original.ok"),"Original backup missing")
        for _,dir in ipairs({"","/DD_GUI/maps","/DD_GUI_Content/maps"}) do
                local src=storageHome..dir.."/dragons_domain_mapper.dat"
                if mode(src) then
                        local data=read(src)
                        local tmp=root.."/original.tmp"
                        if mode(tmp) then assert(os.remove(tmp)) end
                        write(tmp,data)
                        assert(read(src)==data)
                        assert(os.rename(tmp,dst))
                        write(root.."/original.ok",fingerprint(data))
                        assert(read(dst)==data)
                        return dst
                end
        end
end

local function unpackChange(slot, name, data)
        local check, body = data:match("^([%x%-]+)\n(.*)$")
        assert(check and fingerprint(body) == check, "Damaged area update")
        local record = yajl.to_value(body)
        assert(record.version == 1 and record.generation == name and record.owner == slot.owner,
                "Area update belongs to another map")
        return record.data
end

-- The receipt is still the commit point. Write the proposed number first,
-- so losing the last directory AND its receipt cannot look like a clean save.
local function packRecord(slot,value)
        local body = yajl.to_string({owner=slot.owner, data=value})
        return fingerprint(body).."\n"..body
end

local function unpackRecord(slot,bytes)
        local sum,body = bytes:match("^([%x%-]+)\n(.*)$")
        assert(sum and sum==fingerprint(body),"Damaged map history record")
        local record = yajl.to_value(body)
        assert(record.owner==slot.owner and type(record.data)=="table","Wrong map history owner")
        return record.data
end

local function readHead(slot,path,exact)
        local file = path.."/head"
        if not mode(file) then
                file = file..".old"
                if not mode(file) then return 0,0 end
        end
        local v = unpackRecord(slot,read(file))
        assert(v.journal==(path~=slot.path) and v.before>=0 and v.before<v.id,"Invalid map index")
        if exact then return 0,v.id end
        local entry = path.."/"..number(v.id)
        assert(present(entry),"Missing final map record "..number(v.id))
        local sealed = mode(entry..".ok")
        if sealed then
                assert(read(entry..".ok")==v.check,"Final map receipt has changed")
                return v.id,v.id
        end
        assert(mode(entry.."/pending") and read(entry.."/pending")==v.check,
                "Missing final map receipt "..number(v.id))
        return v.before,v.id
end

local function commit(slot,path,name,previous,publish)
        identityFile(slot)
        local file = path.."/head"
        local pending = path.."/"..name.."/pending"
        local bytes = packRecord(slot,{id=tonumber(name),before=previous,
                journal=path~=slot.path,check=read(pending)})
        -- Keep a failed attempt inside its own reservation.
        local tmp = path.."/"..name.."/next"
        write(tmp,bytes)
        if mode(file) then
                local prior = file..".old"
                if mode(prior) then
                        unpackRecord(slot,read(prior))
                        assert(os.remove(prior))
                end
                unpackRecord(slot,read(file))
                replaceName(file,prior)
        end
        replaceName(tmp,file)
        assert(read(file)==bytes)
        publish()
end

local function cut(slot)
        local r = slot.areas.recovery
        return r and r.floor or 0
end

local function history(slot,mark,apply)
        local path = slot.path.."/u"
        local all,last = generations(path)
        local floor = cut(slot)
        local expected,reserved = readHead(slot,path,floor>0)
        if reserved>floor and floor>0 then expected,reserved=readHead(slot,path) end
        local tip = tonumber(all[#all]) or 0
        assert(expected<=floor or tip>=expected,"Missing committed map update")
        assert(mark<=math.max(tip,floor),"Incomplete map history")
        if tip>floor and tip==mark then manifest(path,number(tip)) end
        for _,name in ipairs(all) do
                if tonumber(name)>mark then
                        local record = unpackChange(slot,name,manifest(path,name))
                        assert(record.previous==mark,"Missing committed map update")
                        if apply then apply(record,tonumber(name)) end
                        mark = tonumber(name)
                end
        end
        return mark,math.max(last,reserved,floor)
end

-- Remove only the files whose contents we checked. If Mudlet exits halfway
-- through, finish this one entry before enumerating the directory next time.
local saveFiles = {"native.dat","personal.json","areas.json","manifest.json"}
local function parts(journal)
        return journal and {"manifest.json"} or saveFiles
end

local function finishCut(slot)
        local file = slot.path.."/retire"
        if not mode(file) then return end
        identityFile(slot)
        local item = unpackRecord(slot,read(file))
        local path = item.journal and slot.path.."/u" or slot.path
        local id = number(item.id)
        local dir = path.."/"..id
        assert(present(path))
        local allowed = {}
        for _,name in ipairs(parts(item.journal)) do allowed[name]=true end
        if present(dir) then
                for name in lfs.dir(dir) do
                        assert(name=="." or name==".." or allowed[name],"Unexpected file in map save")
                end
        end
        local files = {}
        local function check(name,key)
                if mode(name) then
                        assert(fingerprint(read(name))==item.checks[key],"Map changed during cleanup")
                        files[#files+1] = name
                end
        end
        for _,name in ipairs(parts(item.journal)) do check(dir.."/"..name,name) end
        check(dir..".ok","receipt")
        for _,name in ipairs(files) do assert(os.remove(name)) end
        if present(dir) then assert(lfs.rmdir(dir)) end
        assert(os.remove(file))
end

local function retire(slot,id,journal)
        identityFile(slot)
        local path = journal and slot.path.."/u" or slot.path
        local dir = path.."/"..id
        local bytes = manifest(path,id)
        if journal then unpackChange(slot,id,bytes) else verify(slot,id,path,bytes) end
        local checks = {receipt=fingerprint(read(dir..".ok"))}
        for _,name in ipairs(parts(journal)) do checks[name]=fingerprint(read(dir.."/"..name)) end
        local allowed={}
        for _,name in ipairs(parts(journal)) do allowed[name]=true end
        for name in lfs.dir(dir) do
                assert(name=="." or name==".." or allowed[name],"Unexpected file in old map save")
        end
        local tmp = slot.path.."/retiring"
        if mode(tmp) then
                unpackRecord(slot,read(tmp))
                assert(os.remove(tmp))
        end
        write(tmp,packRecord(slot,{journal=journal,id=tonumber(id),checks=checks}))
        assert(not mode(slot.path.."/retire"))
        replaceName(tmp,slot.path.."/retire")
        finishCut(slot)
end

-- Only inspect native files during activation, after preserving any resident
-- map and before loading the player's current view. Never switch maps on a walk.
local function prepare(slot,all)
        local count = #all
        if count<3 then return end
        local recovery = slot.areas.recovery or {}
        local first = recovery.first or 1
        local oldest,prior = 0,0
        if tonumber(all[count-2])<first then return end
        local updates=generations(slot.path.."/u")
        if count==3 or tonumber(all[count-3])<first then
                local _,a=verify(slot,all[count-2],slot.path,manifest(slot.path,all[count-2]))
                local needed=false
                for i=1,#updates-1 do
                        local id=tonumber(updates[i])
                        if id>cut(slot) and id<=(a.through or 0) then needed=true break end
                end
                if not needed then return end
        end
        for i=count-2,count do
                local name = all[i]
                if tonumber(name)<first then return end
                local bytes = manifest(slot.path,name)
                local _,areas = verify(slot,name,slot.path,bytes)
                local size = yajl.to_value(bytes).data.rooms
                if not size then return end  -- keep earlier trial saves until three replacements exist
                local mark = areas.through or 0
                assert(mark>=prior and mark>=cut(slot),"Checkpoints disagree on update order")
                if i==count-2 then oldest=mark end
                prior=mark
                assert(loadMap(native(slot.path.."/"..name)) and getMapUserData(key)==slot.owner and
                        getMapUserData(generationKey)==name and getMapUserData(startedKey)=="1" and
                        table.size(getRooms())==size and size>0,"Cannot verify map "..name)
        end
        -- Later saves must sit on this same chain, including across unused numbers.
        local seen = {[oldest]=true}
        local tip = history(slot,oldest,function(_,id) seen[id]=true end)
        for i=count-1,count do
                local name=all[i]
                local _,areas=verify(slot,name,slot.path,manifest(slot.path,name))
                assert(seen[areas.through or 0],"Save is outside this update chain")
        end
        local todo = {}
        local anchor,reserved=readHead(slot,slot.path.."/u",true)
        if reserved>cut(slot) then anchor=readHead(slot,slot.path.."/u") end
        for i=1,count-3 do
                if tonumber(all[i])>=first then todo[#todo+1]={all[i],false} end
        end
        -- Keep a real top entry even if it is folded into all three saves.
        -- Older GUIs use that number to allocate their next update.
        for _,name in ipairs(updates) do
                local id=tonumber(name)
                if id>cut(slot) and id~=anchor and id<=oldest and id<tip then todo[#todo+1]={name,true} end
        end
        if #todo>0 then slot.todo,slot.cursor=todo,1 end
end

function store.clean(slot,limit)
        if not slot.todo then return false end
        assert(store.matches(slot) and slot.lock,"Map changed before cleanup")
        for i=1,limit do
                local item = slot.todo[slot.cursor]
                if not item then slot.todo=nil return false end
                retire(slot,item[1],item[2])
                slot.cursor=slot.cursor+1
        end
        return true
end

-- Keep personal room data in the companion file too. Native saves remain
-- authoritative for arbitrary artwork, aliases and locally drawn rooms.
local function roomKey(id,notes)
        local area = notes["dd_gui.map.area"] or notes["dd_gui.map.source"]
        local gen = notes["dd_gui.map.generation"] or notes["dd_gui.map.version"]
        if area and gen then return area.."/"..gen end
        if id>=3700 and id<=3737 and id~=3727 and getMapUserData("dd_gui.mud_school_vnums")=="1" then
                return "school/1"
        end
end

local function preferences()
        local choices = {}
        for id in pairs(getRooms()) do
                local notes = getAllRoomUserData(id)
                local k = roomKey(id,notes)
                if k then
                        local saved = {}
                        for name,value in pairs(notes) do
                                if not name:match("^dd_gui%.map%.") then saved[name]=value end
                        end
                        choices[tostring(id)]={key=k,notes=saved,weight=getRoomWeight(id),locked=roomLocked(id)}
                end
        end
        return choices
end

local function applyChoices(choices)
        local applied,missed=0,0
        for name,v in pairs(choices) do
                missed=missed+1
                local id=tonumber(name)
                if id and roomExists(id) then
                        local notes=getAllRoomUserData(id)
                        if v.key==roomKey(id,notes) then
                                for field in pairs(notes) do
                                        if not field:match("^dd_gui%.map%.") and not v.notes[field] then
                                                clearRoomUserDataItem(id,field)
                                        end
                                end
                                for field,value in pairs(v.notes) do
                                        assert(not field:match("^dd_gui%.map%."))
                                        assert(setRoomUserData(id,field,value))
                                end
                                setRoomWeight(id,v.weight)
                                lockRoom(id,v.locked)
                                applied,missed=applied+1,missed-1
                        end
                end
        end
        return applied,missed
end

local function companion(slot,name)
        local bytes=manifest(slot.path,name)
        local record=yajl.to_value(bytes)
        local data=read(slot.path.."/"..name.."/areas.json")
        assert(record.owner==slot.owner and record.generation==name and
                record.data["areas.json"]==fingerprint(data),"Cannot verify later personal changes")
        local v=yajl.to_value(data)
        assert(v.owner==slot.owner and v.generation==name and v.version==1)
        return v.data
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

-- Remember expanded-area access even when restoring an older save.
function store.requireAccess(slot)
        if not slot.path then return end
        if slot.accessChecked then slot.areas.accessRequired=true return end
        identityFile(slot)
        local file=slot.path.."/access"
        if not mode(file) then write(file,ownerRecord(slot)) end
        assert(read(file)==ownerRecord(slot),"Map access marker changed")
        slot.areas.accessRequired,slot.accessChecked=true,true
end

function store.load(slot,recovery)
        if slot.path then
                -- P05 rehearsal. Retirement is confined to the launcher's
                -- disposable profile until the rollout review.
                local testHome=os.getenv("DD4_MAP_TEST_HOME")
                local cleanup=testHome and testHome:gsub("\\","/")==home
                if cleanup then finishCut(slot)
                else assert(not mode(slot.path.."/retire"),"Incomplete test cleanup") end
                local all,last = generations(slot.path)
                local catchup = type(recovery)=="table"
                local expected,reserved = readHead(slot,slot.path,recovery and not catchup)
                assert((recovery and not catchup) or (tonumber(all[#all]) or 0)>=expected,"Missing final checkpoint")
                slot.last = math.max(last,reserved)
                slot.top = tonumber(all[#all]) or 0
                if #all>0 then slot.legacy = nil end
                if slot.legacy then all = generations(slot.legacy,true) end
                local name = all[#all]
                if recovery then
                        assert(not slot.legacy,"Finish the earlier migration before recovery")
                        slot.exact = not catchup
                        if catchup then recovery=recovery.name end
                        slot.recovering = recovery
                        local found = false
                        for _,id in ipairs(all) do if id==recovery then found=true end end
                        assert(found,"Choose a complete generation for this character")
                        name = recovery
                end
                if name then
                        local path = slot.legacy or slot.path
                        slot.personal,slot.areas = verify(slot,name,path,manifest(path,name,slot.legacy))
                        slot.areas.choices=nil
                        if slot.areas.accessRequired then store.requireAccess(slot) end
                        slot.file,slot.generation = native(path.."/"..name),name
                        if mode(slot.path.."/access") then
                                assert(read(slot.path.."/access")==ownerRecord(slot),"Invalid area access marker")
                                slot.areas.accessRequired=true
                        end
                        if catchup then
                                slot.later = companion(slot,all[#all])
                                assert(not slot.later.recovery or tonumber(name)>=slot.later.recovery.first,
                                        "That save belongs to an earlier recovery. Use exact rollback.")
                                slot.areas.accessRequired = slot.areas.accessRequired or slot.later.accessRequired
                        elseif cleanup and not recovery and not slot.legacy and not slot.starting then
                                local ok,reason=pcall(prepare,slot,all)
                                if not ok then slot.cleanupWarning=tostring(reason) end
                        end
                        store.restore(slot)
                        local size=yajl.to_value(manifest(path,name,slot.legacy)).data.rooms
                        assert(not size or size==table.size(getRooms()),"Native map room count changed")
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
        local checks = {["native.dat"]=fingerprint(read(file)),rooms=table.size(getRooms())}
        local snapshot={choices=preferences()}
        for k,v in pairs(slot.areas) do snapshot[k]=v end
        for _,part in ipairs({"personal","areas"}) do
                local item = part..".json"
                local data = yajl.to_string(envelope(slot,name,part=="areas" and snapshot or slot[part]))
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
        commit(slot,slot.path,name,slot.top or 0,publish)
        slot.top,slot.changes=tonumber(name),0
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
        if slot.recovering then
                -- Protect every earlier file in place, even when a damaged
                -- checkpoint is the reason the player requested a rollback.
                local floor=slot.sequence
                if slot.exact then
                        local dir=reserve(slot.path.."/u",floor)
                        floor=floor+1
                        write(dir.."/reset",packRecord(slot,{from=slot.recovering}))
                        slot.areas.through,slot.sequence=floor,floor
                else
                        floor=slot.areas.through or 0
                end
                slot.areas.recovery={first=slot.last+1,from=slot.recovering,floor=floor,exact=slot.exact}
                checkpoint(slot,true)
                slot.recovering,slot.later,slot.exact=nil,nil,nil
        end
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

function store.replay(slot,recovery,apply)
        if not slot.path then return end
        local mark = slot.areas.through or 0
        if slot.legacy then
                local path = slot.legacy.."/updates"
                if present(path) then
                        local all,last = generations(path,true)
                        assert(mark<=last,"Incomplete legacy history")
                        for _,name in ipairs(all) do
                                if tonumber(name)>mark then apply(unpackChange(slot,name,manifest(path,name,true))) end
                        end
                else assert(mark==0,"Missing legacy updates") end
                return
        end
        if slot.exact then
                local _,last = generations(slot.path.."/u")
                local _,reserved=readHead(slot,slot.path.."/u",true)
                slot.sequence=math.max(last,reserved)
                return
        end
        local choices = slot.later
        if choices and not choices.choices then slot.oldChoices=true end
        local function restoreChoices()
                if choices and (choices.through or 0)==mark then
                        slot.applied,slot.missed=applyChoices(choices.choices or {})
                        slot.areas.retained=choices.retained
                        slot.areas.accessRequired=slot.areas.accessRequired or choices.accessRequired
                        choices=nil
                end
        end
        restoreChoices()
        local tip,last = history(slot,mark,function(record,id)
                apply(record)
                mark=id
                restoreChoices()
        end)
        assert(not choices,"Personal changes refer to a different history")
        slot.sequence,slot.areas.through=last,tip
        slot.changes=0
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
                assert(store.matches(slot) and (slot.areas.through or 0)==change.previous,
                        "Map changed during the update")
                commit(slot,path,name,change.previous,publish)
                slot.areas.through = tonumber(name)
                slot.changes = (slot.changes or 0)+1
        end
end

function store.backups(identity,current)
        local slot = current or store.open(identity)
        local ok,result = pcall(function()
                assert(slot.path and slot.lock and not slot.starting,"No saved character map here")
                identityFile(slot)
                local lines = {}
                local all = generations(slot.path)
                local readable,latest=pcall(companion,slot,all[#all])
                local frontier=readable and latest.recovery
                for i=#all,1,-1 do
                        local name = all[i]
                        local valid,areas = pcall(function()
                                local _,a=verify(slot,name,slot.path,manifest(slot.path,name))
                                return a
                        end)
                        local text = "damaged save"
                        if valid then
                                local can,tip=pcall(history,{owner=slot.owner,path=slot.path,areas=areas},areas.through or 0)
                                if not readable or (frontier and tonumber(name)<frontier.first) then can=false end
                                text = "through "..(areas.through or 0)..(can and
                                        (", linked to "..tip) or ", exact recovery only")
                        end
                        lines[#lines+1]=name.."  "..text
                end
                return table.concat(lines,"\n").."\nNative maps are checked when opened.\n"
        end)
        if not current then store.close(slot) end
        assert(ok,result)
        return result
end
