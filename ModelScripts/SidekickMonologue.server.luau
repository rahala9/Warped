--!strict

-- Drop this normal server Script directly inside the Sidekick character Model.
-- It uses the existing DialogService/DialogUI and supplies no response options.

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local DialogService = require(
	ServerScriptService:WaitForChild("SharedServices")
		:WaitForChild("DialogSystem")
		:WaitForChild("DialogService")
)

if type(DialogService.ShowMonologue) ~= "function" then
	warn("[SidekickMonologue] DialogService is missing ShowMonologue. Sync the updated DialogService.luau into Studio.")
	return
end

local model = script.Parent
if not model:IsA("Model") then
	warn("[SidekickMonologue] Script parent must be the Sidekick character Model")
	return
end

local random = Random.new()

local function numberAttribute(name: string, defaultValue: number): number
	local value = model:GetAttribute(name)
	return if typeof(value) == "number" then value else defaultValue
end

local RANGE = numberAttribute("SidekickSpeechRange", 40)
local MIN_DELAY = numberAttribute("SidekickSpeechMinDelay", 12)
local MAX_DELAY = math.max(MIN_DELAY, numberAttribute("SidekickSpeechMaxDelay", 24))
local INITIAL_MIN_DELAY = numberAttribute("SidekickSpeechInitialMinDelay", 4)
local INITIAL_MAX_DELAY = math.max(INITIAL_MIN_DELAY, numberAttribute("SidekickSpeechInitialMaxDelay", 9))
-- These identities intentionally follow the physical sides of the character.
-- Keeping them fixed prevents stale model attributes from swapping the names
-- while the left or right mouth is animating.
local LEFT_NAME = "Gene"
local RIGHT_NAME = "Helix"

type Line = {
	speaker: "Left" | "Right" | "Both",
	text: string,
}

type Exchange = {
	first: Line,
	second: Line,
}

local generalLines: { Line } = {
	{ speaker = "Left", text = "Cloning is perfectly safe. The clipboard says so." },
	{ speaker = "Right", text = "The clipboard is also a clone." },
	{ speaker = "Both", text = "Remember: you are completely unique. Statistically." },
	{ speaker = "Left", text = "If you meet yourself in the hallway, remain calm and compare serial numbers." },
	{ speaker = "Right", text = "Whichever one screams first is usually the original." },
	{ speaker = "Left", text = "We reduced clone rejection by replacing rejection with mandatory enthusiasm." },
	{ speaker = "Right", text = "Enthusiasm has a thirty-seven percent survival rate." },
	{ speaker = "Both", text = "Please ignore any memories that occurred before your manufacturing date." },
	{ speaker = "Left", text = "Good news! Your cellular warranty has been extended." },
	{ speaker = "Right", text = "Bad news! It was extended by six minutes." },
	{ speaker = "Both", text = "Sci Co reminds you that duplicate employees do not qualify for duplicate lunch breaks." },
	{ speaker = "Left", text = "We can rebuild you better, faster, and with fewer unexplained fingerprints." },
	{ speaker = "Right", text = "We can rebuild you cheaper. Management picked cheaper." },
}

local deathLines: { Line } = {
	{ speaker = "Left", text = "We reviewed your last death: {death}. Excellent data, questionable technique." },
	{ speaker = "Right", text = "Your file says '{death}.' I filed it under avoidable." },
	{ speaker = "Both", text = "Regarding '{death}': the replacement body performed within acceptable tolerances." },
	{ speaker = "Left", text = "Your last death was {death}. Would you like the same organs arranged differently this time?" },
	{ speaker = "Right", text = "You survived {death}. Eventually." },
	{ speaker = "Left", text = "The lab learned a great deal from {death}. Mostly about cleanup costs." },
	{ speaker = "Right", text = "After {death}, we labeled this clone 'slightly more cautious.'" },
	{ speaker = "Both", text = "If anyone asks about {death}, this is still your first body." },
}

local exchanges: { Exchange } = {
	{
		first = { speaker = "Left", text = "It is Gene and Helix. My name comes first because I was printed first." },
		second = { speaker = "Right", text = "Seven seconds first. The label still reads Helix and Gene." },
	},
	{
		first = { speaker = "Right", text = "Helix and Gene has better rhythm." },
		second = { speaker = "Left", text = "That is not rhythm. That is alphabetical sabotage." },
	},
	{
		first = { speaker = "Left", text = "Management officially registered us as Gene and Helix." },
		second = { speaker = "Right", text = "Management also registered the mop as medical equipment." },
	},
	{
		first = { speaker = "Right", text = "I am the original. Gene is the backup copy." },
		second = { speaker = "Left", text = "You have 'COPY OF HELIX FINAL TWO' written on your tank." },
	},
	{
		first = { speaker = "Left", text = "The cloning vat is not a hot tub, regardless of what Helix says." },
		second = { speaker = "Right", text = "Then why does it have bubbles, Gene? Explain the bubbles." },
	},
	{
		first = { speaker = "Right", text = "We should call ourselves Helix and Gene for one day." },
		second = { speaker = "Left", text = "We tried that. Three interns reported us as a different experiment." },
	},
}

local lastLineByUserId: { [number]: string } = {}

local function modelPosition(): Vector3
	local root = model:FindFirstChild("HumanoidRootPart", true)
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return model:GetPivot().Position
end

local function eligiblePlayer(): Player?
	local origin = modelPosition()
	local closest: Player? = nil
	local closestDistance = RANGE

	for _, player in Players:GetPlayers() do
		if DialogService:IsInDialog(player) then
			continue
		end

		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
			continue
		end
		if character:GetAttribute("Dead") == true then
			continue
		end

		local distance = (root.Position - origin).Magnitude
		if distance <= closestDistance then
			closestDistance = distance
			closest = player
		end
	end

	return closest
end

local function playerStillEligible(player: Player): boolean
	if DialogService:IsInDialog(player) then
		return false
	end
	local character = player.Character
	if not player.Parent or not character or character:GetAttribute("Dead") == true then
		return false
	end
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return false
	end
	return (root.Position - modelPosition()).Magnitude <= RANGE
end

local function chooseFrom(pool: { Line }, player: Player): Line
	local index = random:NextInteger(1, #pool)
	local choice = pool[index]
	if #pool > 1 and choice.text == lastLineByUserId[player.UserId] then
		choice = pool[(index % #pool) + 1]
	end
	return choice
end

local function chooseLine(player: Player): Line
	local deathReason = player:GetAttribute("LastDeathReason")
	local useDeathLine = typeof(deathReason) == "string" and deathReason ~= "" and random:NextNumber() < 0.45
	local choice = chooseFrom(if useDeathLine then deathLines else generalLines, player)
	local text = choice.text
	if useDeathLine then
		local shortReason = string.sub(deathReason :: string, 1, 140)
		text = string.gsub(text, "{death}", shortReason)
	end
	return {
		speaker = choice.speaker,
		text = text,
	}
end

local function speakerName(speaker: string): string
	if speaker == "Left" then
		return LEFT_NAME
	elseif speaker == "Right" then
		return RIGHT_NAME
	end
	return LEFT_NAME .. " & " .. RIGHT_NAME
end

local function lineDuration(line: Line): number
	local characterCount = utf8.len(line.text) or #line.text
	local _, wordCount = string.gsub(line.text, "%S+", "")
	-- The UI types at 0.03 seconds per character. Add roughly three words per
	-- second of reading time after that rather than closing as typing finishes.
	return math.clamp(characterCount * 0.03 + wordCount / 3 + 1.75, 6, 16)
end

local function showLine(player: Player, line: Line): number?
	local duration = lineDuration(line)
	local characterCount = utf8.len(line.text) or #line.text
	local opened = DialogService:ShowMonologue(
		player,
		"GeneAndHelix",
		speakerName(line.speaker),
		line.text,
		duration,
		{
			sourceModel = model,
			speaker = line.speaker,
			speechDuration = math.min(duration, characterCount * 0.03 + 0.5),
		}
	)
	if opened then
		lastLineByUserId[player.UserId] = line.text
		return duration
	end
	return nil
end

local function tryMonologue(): boolean
	local player = eligiblePlayer()
	if not player then
		return false
	end

	if random:NextNumber() < 0.3 then
		local exchange = exchanges[random:NextInteger(1, #exchanges)]
		local firstDuration = showLine(player, exchange.first)
		if not firstDuration then
			return false
		end

		task.spawn(function()
			task.wait(firstDuration + 0.25)
			if playerStillEligible(player) then
				showLine(player, exchange.second)
			end
		end)
		return true
	end

	return showLine(player, chooseLine(player)) ~= nil
end

Players.PlayerRemoving:Connect(function(player)
	lastLineByUserId[player.UserId] = nil
end)

print(("[SidekickMonologue] Ready on %s; range=%d studs"):format(model:GetFullName(), RANGE))

local nextAttemptAt = os.clock() + random:NextNumber(INITIAL_MIN_DELAY, INITIAL_MAX_DELAY)
while model.Parent do
	if os.clock() >= nextAttemptAt then
		if tryMonologue() then
			nextAttemptAt = os.clock() + random:NextNumber(MIN_DELAY, MAX_DELAY)
		else
			-- Retry quickly after a player enters range instead of potentially
			-- waiting through an entire random chatter interval.
			nextAttemptAt = os.clock() + 1
		end
	end
	task.wait(0.25)
end
