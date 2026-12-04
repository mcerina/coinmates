-- At a few frames, save the state and dump every save state item by name (a frame later), then
-- exit: two runs that should be identical are compared on the dumps.
-- Environment:
--   STATE_FRAMES  frames to save and dump at (default "2 60 300 600")
--   STATE_DUMP    directory of the dumps
--   STATE_RELOAD  a frame: save the state there and load it back right after, so that the run
--                 goes on from the loaded state; the frames are counted as emulated, so a run
--                 with a reload compares with one without
local frames = {}
local last = 0
for f in string.gmatch(os.getenv("STATE_FRAMES") or "2 60 300 600", "%d+") do
	frames[tonumber(f)] = true
	last = math.max(last, tonumber(f))
end
local dumpdir = os.getenv("STATE_DUMP")
local reload = tonumber(os.getenv("STATE_RELOAD") or "")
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
			idx:write((names[i] or ("#" .. i)) .. "\t" .. offset .. "\t" .. len .. "\n")
			offset = offset + len
		end
		i = i + 1
	end
	bin:close()
	idx:close()
end

local frame = 0
local loading = false
local reloaded = false
local exiting = false
sub = emu.add_machine_frame_notifier(function()
	if exiting then return end
	frame = frame + 1
	if loading then
		-- the load ran after the previous frame: this one follows the saved frame again
		frame = reload + 1
		loading = false
	end
	if frames[frame] then
		manager.machine:save("f" .. frame)
	end
	if reload and frame == reload then
		manager.machine:save("reload")
	elseif reload and frame == reload + 1 and not reloaded then
		reloaded = true
		loading = true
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
