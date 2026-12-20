-- G01 runs only inside an explicitly selected disposable Mudlet profile.
if not DD_GUI.map_trial then return end

local lfs = require "lfs"
local root = getMudletHomeDir():gsub("\\", "/")
local store = {}
DD_GUI.MapStorage = store

local function directory(path)
        if not lfs.symlinkattributes(path, "mode") then assert(lfs.mkdir(path)) end
        assert(lfs.symlinkattributes(path, "mode") == "directory", "Cannot open map directory " .. path)
        return path
end

local function base()
        return directory(directory(root .. "/DD4Maps") .. "/v1")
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
        assert(not lfs.symlinkattributes(path, "mode"), "Map file already exists")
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

local function generations(path)
        local all, last = {}, 0
        for name in lfs.dir(path) do
                if #name == 8 and name:match("^%d+$") then
                        local dir = path .. "/" .. name
                        assert(lfs.symlinkattributes(dir, "mode") == "directory", "Invalid save directory")
                        last = math.max(last, tonumber(name))
                        if lfs.symlinkattributes(dir .. "/manifest.json", "mode") then
                                table.insert(all, name)
                        end
                end
        end
        table.sort(all)
        return all, last
end

local function reserve(path)
        local _, last = generations(path)
        assert(last < 99999999, "Map generation limit reached")
        local name = ("%08d"):format(last + 1)
        local dir = path .. "/" .. name
        assert(lfs.mkdir(dir))
        return dir, name
end

-- Capture any resident work before loading another map. Leave every legacy
-- candidate in place, even when it looks older than this copy.
function store.preserve()
        if not next(getRooms()) or getMapUserData("dd_gui.map_owner") == "temporary" then return end
        local dir = reserve(directory(base() .. "/unassigned"))
        local file = native(dir)
        assert(saveMap(file))
        local checksum = fingerprint(read(file))
        write(dir .. "/checksum", checksum)
        return file
end

function store.open(identity)
        local w, c = identity.world, identity.character
        assert(store.token(w) and store.token(c))
        local slot = {owner = w .. "/" .. c, personal = {}, areas = {}, preview = identity.mode == "preview"}
        if identity.temporary then return slot end
        slot.path = directory(directory(base() .. "/" .. w) .. "/" .. c)
        local lock = slot.path .. "/writer"
        local mode = lfs.symlinkattributes(lock, "mode")
        assert(not mode or mode == "file", "Invalid map lock")
        local file = assert(io.open(lock, "a+b"))
        if not lfs.lock(file, "w", 0, 1) then
                file:close()
                error("Cannot lock this map. Check for another open profile.")
        end
        slot.lock = file
        return slot
end

function store.close(slot)
        if slot and slot.lock then
                lfs.unlock(slot.lock, 0, 1)
                slot.lock:close()
                slot.lock = nil
        end
end

local function envelope(slot, name, data)
        return {version = 1, owner = slot.owner, generation = name, data = data}
end

local function verify(slot, name, manifest)
        local dir = slot.path .. "/" .. name
        local function unpackFile(file)
                local record = yajl.to_value(file)
                assert(type(record) == "table" and record.version == 1 and
                        record.owner == slot.owner and record.generation == name and
                        type(record.data) == "table", "Map owner or generation mismatch")
                return record.data
        end
        local checks = unpackFile(read(dir .. "/" .. manifest))
        local function component(file)
                local bytes = read(dir .. "/" .. file)
                assert(checks[file] == fingerprint(bytes), "Damaged map component " .. file)
                return bytes
        end
        component("native.dat")
        return unpackFile(component("personal.json")), unpackFile(component("areas.json"))
end

local key = "dd_gui.map_owner"
function store.load(slot, recovery)
        local name
        if slot.lock then
                local all = generations(slot.path)
                name = all[#all]
                if recovery then
                        for i = #all - 1, 1, -1 do
                                if all[i] == recovery then name = recovery break end
                        end
                        assert(name == recovery and name ~= all[#all], "Choose an earlier complete generation")
                end
        end
        if name then
                slot.personal, slot.areas = verify(slot, name, "manifest.json")
                slot.file = native(slot.path .. "/" .. name)
                assert(loadMap(slot.file))
                assert(getMapUserData(key) == slot.owner and getMapUserData(key .. ".generation") == name,
                        "Native map belongs to another character or generation")
        else
                -- A fresh character starts with only the bundled school.
                assert(loadMap(DD_GUI.package_path .. "/maps/mud_school.dat"))
                assert(setMapUserData(key, slot.lock and slot.owner or "temporary"))
                if slot.lock then
                        -- One switch per world and character. Package and drawing
                        -- revisions never reset a character's later discoveries.
                        assert(roomExists(3700) and roomExists(3726) and not roomExists(3727))
                        assert(setMapUserData("dd_gui.map.started", "1"))
                        store.save(slot)
                        assert(#generations(slot.path)>0, "Starter checkpoint is missing")
                        store.load(slot)
                        assert(getMapUserData("dd_gui.map.started") == "1")
                end
        end
end

function store.save(slot)
        if not slot.path then return end
        assert(slot.lock and getMapUserData(key) == slot.owner, "Cannot verify the active map owner")
        assert(next(getRooms()), "Refusing to checkpoint an empty character map")
        local dir, name = reserve(slot.path)
        assert(setMapUserData(key .. ".generation", name))
        assert(saveMap(native(dir)))
        local checks = {["native.dat"] = fingerprint(read(native(dir)))}
        for _, part in ipairs({"personal", "areas"}) do
                local file = part .. ".json"
                local data = yajl.to_string(envelope(slot, name, slot[part]))
                write(dir .. "/" .. file, data)
                checks[file] = fingerprint(data)
        end
        -- Readers ignore incomplete directories. Keep every earlier checkpoint
        -- during the trial so that a failed native reload is recoverable.
        write(dir .. "/pending", yajl.to_string(envelope(slot, name, checks)))
        verify(slot, name, "pending")
        assert(os.rename(dir .. "/pending", dir .. "/manifest.json"))
        slot.file = native(dir)
end

-- A normal arrival writes only the changed area. The last complete native
-- checkpoint plus later, sealed records can reproduce the drawing after a crash.
local function changes(slot)
        return directory(slot.path .. "/updates")
end

local function unpackChange(slot, name, file)
        local data = read(file)
        local check, body = data:match("^([%x%-]+)\n(.*)$")
        assert(check and fingerprint(body) == check, "Damaged area update")
        local record = yajl.to_value(body)
        assert(record.version == 1 and record.generation == name and record.owner == slot.owner,
                "Area update belongs to another map")
        return record.data
end

function store.replay(slot, recovery, apply)
        if not slot.path then return end
        local root = changes(slot)
        local all, last = generations(root)
        slot.sequence = last
        local mark = slot.areas.through or 0
        assert(mark <= last, "Incomplete map history")
        if not recovery then
                for _, name in ipairs(all) do
                        if tonumber(name) > mark then
                                apply(unpackChange(slot, name, root .. "/" .. name .. "/manifest.json"))
                        end
                end
        end
        slot.areas.through = last
end

function store.stage(slot, change)
        if not slot.path then return function() end end
        assert(slot.lock and getMapUserData(key) == slot.owner, "Wrong map owner")
        slot.sequence = slot.sequence + 1
        assert(slot.sequence <= 99999999)
        local name = ("%08d"):format(slot.sequence)
        local dir = changes(slot) .. "/" .. name
        assert(lfs.mkdir(dir))
        local file = dir .. "/pending"
        local body = yajl.to_string(envelope(slot, name, change))
        write(file, fingerprint(body) .. "\n" .. body)
        unpackChange(slot, name, file)
        return function()
                assert(os.rename(file, dir .. "/manifest.json"))
                slot.areas.through = slot.sequence
        end
end
