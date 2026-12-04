-- At a few frames, save the state and dump every save state item by name (a frame later), then
-- exit: two runs that should be identical are compared on the dumps.
-- Environment:
--   STATE_FRAMES  frames to save and dump at (default "2 60 300 600")
--   STATE_DUMP    directory of the dumps
--   STATE_RELOAD  a period in frames, a multiple of 8: every period (4 frames past it), save the
--                 state and load it back right after, so that the run goes on from the loaded
--                 state; frames are counted by the state's own frame number, so a run with
--                 reloads compares with one without
--   STATE_BOT     if set, play: coins and starts for every player, then joystick and buttons
--                 that depend only on the set and the frame
--
-- The inputs of a frame are not in save states: they come from the input ports, which are
-- updated once a frame. After a load, the ports hold what they had before it, so the bot changes
-- its inputs every 8 frames only, and the reloads fall in the middle of those 8 frames.
local frames = {}
local last = 0
for f in string.gmatch(os.getenv("STATE_FRAMES") or "2 60 300 600", "%d+") do
	frames[tonumber(f)] = true
	last = math.max(last, tonumber(f))
end
local dumpdir = os.getenv("STATE_DUMP")
local period = tonumber(os.getenv("STATE_RELOAD") or "")
if period and period % 8 ~= 0 then
	error("STATE_RELOAD must be a multiple of 8")
end
local bot = os.getenv("STATE_BOT")
local names

local function dump(frame)
	if not names then
		names = {}
		for tag, dev in pairs(manager.machine.devices) do
			for name, index in pairs(dev.items) do
				names[index] = tag .. "/" .. name
			end
		end
	end
	local bin = io.open(dumpdir .. "/f" .. frame .. ".bin", "wb")
	local idx = io.open(dumpdir .. "/f" .. frame .. ".tsv", "w")
	local offset, missing, i = 0, 0, 0
	while missing < 64 do
		local item = emu.item(i)
		local len = item.size * item.count
		if len == 0 then
			missing = missing + 1
		else
			missing = 0
			bin:write(item:read_block(0, len))
			idx:write((names[i] or ("#" .. (item.name or i))) .. "\t" .. offset .. "\t" .. len .. "\n")
			offset = offset + len
		end
		i = i + 1
	end
	bin:close()
	idx:close()
end

-- the bot: a hash of the set, a player, a control and a block of 8 frames
local seed = 0
for c in manager.machine.system.name:gmatch(".") do
	seed = (seed * 31 + c:byte()) & 0xffffffff
end

local function hash(...)
	local h = seed
	for _, v in ipairs({ ... }) do
		h = (h ~ v) * 0x9e3779b97f4a7c15
		h = h ~ (h >> 29)
	end
	return h & 0x7fffffff
end

local controls
local function find_controls()
	controls = {}
	local ioport = manager.machine.ioport
	for _, port in pairs(ioport.ports) do
		for _, field in pairs(port.fields) do
			if not field.is_analog then
				local token = ioport:input_type_to_token(field.type, field.player)
				local n = token:match("^COIN(%d)$")
				local s = token:match("^START(%d)$")
				local p, dir = token:match("^P(%d)_JOYSTICK_(%u+)$")
				local q, b = token:match("^P(%d)_BUTTON(%d+)$")
				if n then
					table.insert(controls, { field = field, coin = tonumber(n) })
				elseif s then
					table.insert(controls, { field = field, start = tonumber(s) })
				elseif p and (dir == "UP" or dir == "DOWN" or dir == "LEFT" or dir == "RIGHT") then
					table.insert(controls, { field = field, player = tonumber(p), dir = dir })
				elseif q and tonumber(b) <= 6 then
					table.insert(controls, { field = field, player = tonumber(q), button = tonumber(b) })
				end
			end
		end
	end
end

-- directions 1-8 clockwise from up; 0 and 9-15 are none
local dirs = {
	UP = { [1] = true, [2] = true, [8] = true },
	RIGHT = { [2] = true, [3] = true, [4] = true },
	DOWN = { [4] = true, [5] = true, [6] = true },
	LEFT = { [6] = true, [7] = true, [8] = true } }

local function play(frame)
	if not controls then find_controls() end
	local block = frame // 8
	local cycle = block % 75 -- every 600 frames: coins, then starts, then play
	for _, c in ipairs(controls) do
		local on = false
		if c.coin then
			on = cycle == 10 + 2 * c.coin or cycle == 18 + 2 * c.coin
		elseif c.start then
			on = cycle == 28 + 2 * c.start
		elseif block >= 40 then
			if c.dir then
				on = dirs[c.dir][hash(c.player, 0, block // 2) % 16] or false
			else
				on = hash(c.player, c.button, block) % 2 == 0
			end
		end
		c.field:set_value(on and 1 or 0)
	end
end

-- frames are counted by the first screen, whose frame number is in save states: saves and loads
-- wait for anonymous timers (synchronize()) to expire, so they can happen a frame later than
-- asked, and the count still follows the state that was loaded
local screen
for _, s in pairs(manager.machine.screens) do
	screen = screen or s
end
local counted = 0
local reloaded = -1
local exiting = false
sub = emu.add_machine_frame_notifier(function()
	if exiting then return end
	counted = counted + 1
	local frame = screen and screen:frame_number() or counted
	if bot then play(frame) end
	if frames[frame] then
		manager.machine:save("f" .. frame)
	end
	if period and frame > period and frame % period == 4 and frame > reloaded then
		manager.machine:save("reload")
	elseif period and frame > period and frame % period == 5 and frame - 1 > reloaded then
		reloaded = frame - 1
		manager.machine:load("reload")
	end
	-- the save runs after this frame: items filled in by their device's pre-save (ymfm's blob)
	-- are up to date a frame later
	if dumpdir and frames[frame - 1] then dump(frame - 1) end
	if frame > last + 1 then
		exiting = true
		manager.machine:exit()
	end
end)
