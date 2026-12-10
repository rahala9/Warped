--!strict

-- Drop this Script directly inside the Sidekick character Model and set:
--     RunContext = Client
--
-- Bone.Transform is not replicated, so this must run on each client. A normal
-- server Script will not make the head turns visible to players.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local model = script.Parent
if not model:IsA("Model") then
	warn("[SidekickHeadLook] Script parent must be the Sidekick character Model")
	return
end

local function numberAttribute(name: string, defaultValue: number): number
	local value = model:GetAttribute(name)
	return if typeof(value) == "number" then value else defaultValue
end

local function booleanAttribute(name: string, defaultValue: boolean): boolean
	local value = model:GetAttribute(name)
	return if typeof(value) == "boolean" then value else defaultValue
end

-- All settings can be overridden with attributes of the same name on the NPC.
local RANGE = numberAttribute("HeadLookRange", 40)
local HORIZONTAL_FOV = math.rad(numberAttribute("HeadLookHorizontalFov", 120))
local BOTH_HEADS_ANGLE = math.rad(numberAttribute("HeadLookBothAngle", 14))
local MAX_YAW = math.rad(numberAttribute("HeadLookMaxYaw", 38))
local MAX_PITCH_UP = math.rad(numberAttribute("HeadLookMaxPitchUp", 18))
local MAX_PITCH_DOWN = math.rad(numberAttribute("HeadLookMaxPitchDown", 12))
local TURN_SPEED = numberAttribute("HeadLookTurnSpeed", 8)
local TARGET_REFRESH_INTERVAL = numberAttribute("HeadLookRefreshInterval", 0.12)
local FORWARD_SIGN = if numberAttribute("HeadLookForwardSign", 1) < 0 then -1 else 1
local LEFT_YAW_SIGN = if numberAttribute("HeadLookLeftYawSign", 1) < 0 then -1 else 1
local RIGHT_YAW_SIGN = if numberAttribute("HeadLookRightYawSign", 1) < 0 then -1 else 1
local PITCH_SIGN = if numberAttribute("HeadLookPitchSign", 1) < 0 then -1 else 1
local OVERRIDE_ANIMATED_HEAD_ROTATION = booleanAttribute("HeadLookOverrideAnimation", true)
local DEBUG = booleanAttribute("HeadLookDebug", false)

local function findBone(names: { string }): Bone?
	for _, name in names do
		local instance = model:FindFirstChild(name, true)
		if instance and instance:IsA("Bone") then
			return instance
		end
	end
	return nil
end

local function waitForBone(names: { string }, timeout: number): Bone?
	local deadline = os.clock() + timeout
	local bone = findBone(names)
	while not bone and os.clock() < deadline do
		task.wait(0.1)
		bone = findBone(names)
	end
	return bone
end

-- These are the exact names in the Sidekick FBX, with fallbacks for Blender
-- or importer naming variations.
local leftHead = waitForBone({ "Head_L", "Head.L", "HeadL" }, 10)
local rightHead = waitForBone({ "Head_R", "Head.R", "HeadR" }, 10)

if not leftHead or not rightHead then
	warn(("[SidekickHeadLook] Missing head bones in %s (expected Head_L and Head_R)"):format(model:GetFullName()))
	return
end

local leftJaw = waitForBone({ "Jaw_L", "Jaw.L", "JawL" }, 5)
local rightJaw = waitForBone({ "Jaw_R", "Jaw.R", "JawR" }, 5)
local leftMouthFollowers: { Bone } = {}
local rightMouthFollowers: { Bone } = {}
for _, bone in {
	findBone({ "Tooth_Lw.L", "Tooth_Lw_L" }),
	findBone({ "Tongue.L", "Tongue_L" }),
} do
	if bone then
		table.insert(leftMouthFollowers, bone)
	end
end
for _, bone in {
	findBone({ "Tooth_Lw.R", "Tooth_Lw_R" }),
	findBone({ "Tongue.R", "Tongue_R" }),
} do
	if bone then
		table.insert(rightMouthFollowers, bone)
	end
end
local leftEyeBones: { Bone } = {}
local rightEyeBones: { Bone } = {}
for _, bone in {
	findBone({ "Eye_L.L", "Eye_L_L" }),
	findBone({ "Eye_R.L", "Eye_R_L" }),
} do
	if bone then
		table.insert(leftEyeBones, bone)
	end
end
for _, bone in {
	findBone({ "Eye_L.R", "Eye_L_R" }),
	findBone({ "Eye_R.R", "Eye_R_R" }),
} do
	if bone then
		table.insert(rightEyeBones, bone)
	end
end

local JAW_ANGLE = math.rad(numberAttribute("SidekickJawAngle", 13))
local LEFT_JAW_SIGN = if numberAttribute("SidekickLeftJawSign", 1) < 0 then -1 else 1
local RIGHT_JAW_SIGN = if numberAttribute("SidekickRightJawSign", 1) < 0 then -1 else 1
local BLINK_TRAVEL = numberAttribute(
	"SidekickBlinkTravel",
	math.max(0.03, model:GetExtentsSize().Y * 0.018)
)

local rootPart = model:FindFirstChild("HumanoidRootPart", true)
if rootPart and not rootPart:IsA("BasePart") then
	rootPart = nil
end

local function facingCFrame(): CFrame
	local result = if rootPart then (rootPart :: BasePart).CFrame else model:GetPivot()
	if FORWARD_SIGN < 0 then
		result *= CFrame.Angles(0, math.pi, 0)
	end
	return result
end

local function playerAimPosition(player: Player): Vector3?
	local character = player.Character
	if not character or character == model then
		return nil
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		return nil
	end

	local head = character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head.Position
	end

	local playerRoot = character:FindFirstChild("HumanoidRootPart")
	if playerRoot and playerRoot:IsA("BasePart") then
		return playerRoot.Position + Vector3.new(0, 1.5, 0)
	end

	return nil
end

type Candidate = {
	player: Player,
	position: Vector3,
	centerAngle: number,
	leftDistance: number,
	rightDistance: number,
}

local function collectCandidates(): { Candidate }
	local result = {}
	local leftPosition = leftHead.TransformedWorldCFrame.Position
	local rightPosition = rightHead.TransformedWorldCFrame.Position
	local midpoint = (leftPosition + rightPosition) * 0.5
	local facing = facingCFrame()

	for _, player in Players:GetPlayers() do
		local position = playerAimPosition(player)
		if not position then
			continue
		end

		local offset = position - midpoint
		if offset.Magnitude > RANGE then
			continue
		end

		local flatOffset = Vector3.new(offset.X, 0, offset.Z)
		if flatOffset.Magnitude < 0.001 then
			continue
		end

		local flatDirection = flatOffset.Unit
		local forwardAmount = flatDirection:Dot(facing.LookVector)
		if forwardAmount < math.cos(HORIZONTAL_FOV * 0.5) then
			continue
		end

		local sideAmount = flatDirection:Dot(facing.RightVector)
		local centerAngle = math.abs(math.atan2(sideAmount, forwardAmount))
		table.insert(result, {
			player = player,
			position = position,
			centerAngle = centerAngle,
			leftDistance = (position - leftPosition).Magnitude,
			rightDistance = (position - rightPosition).Magnitude,
		})
	end

	return result
end

local function chooseTargets(): (Candidate?, Candidate?)
	local candidates = collectCandidates()

	-- Someone nearly centered in front gets the attention of both heads.
	local centeredTarget: Candidate? = nil
	local centeredDistance = math.huge
	for _, candidate in candidates do
		if candidate.centerAngle <= BOTH_HEADS_ANGLE then
			local distance = math.min(candidate.leftDistance, candidate.rightDistance)
			if distance < centeredDistance then
				centeredDistance = distance
				centeredTarget = candidate
			end
		end
	end
	if centeredTarget then
		return centeredTarget, centeredTarget
	end

	-- Off-center players are assigned only to whichever physical head is closer.
	-- With players on both sides, the two heads can follow different people.
	local leftTarget: Candidate? = nil
	local rightTarget: Candidate? = nil
	local bestLeftDistance = math.huge
	local bestRightDistance = math.huge

	for _, candidate in candidates do
		if candidate.leftDistance <= candidate.rightDistance then
			if candidate.leftDistance < bestLeftDistance then
				bestLeftDistance = candidate.leftDistance
				leftTarget = candidate
			end
		elseif candidate.rightDistance < bestRightDistance then
			bestRightDistance = candidate.rightDistance
			rightTarget = candidate
		end
	end

	return leftTarget, rightTarget
end

local function lookOffset(bone: Bone, target: Candidate?, yawSign: number): CFrame
	if not target then
		return CFrame.identity
	end

	local direction = target.position - bone.TransformedWorldCFrame.Position
	if direction.Magnitude < 0.001 then
		return CFrame.identity
	end

	-- Measure the target against the model's authored forward direction. The
	-- imported Head_L/Head_R bones both use local Y as yaw and local X as pitch.
	local localDirection = facingCFrame():VectorToObjectSpace(direction.Unit)
	local yaw = math.atan2(-localDirection.X, -localDirection.Z)
	local horizontalLength = math.sqrt(localDirection.X * localDirection.X + localDirection.Z * localDirection.Z)
	local pitch = math.atan2(localDirection.Y, horizontalLength)

	yaw = math.clamp(yaw, -MAX_YAW, MAX_YAW) * yawSign
	pitch = math.clamp(pitch, -MAX_PITCH_DOWN, MAX_PITCH_UP) * PITCH_SIGN
	return CFrame.Angles(pitch, yaw, 0)
end

local leftDesired = CFrame.identity
local rightDesired = CFrame.identity
local leftSmoothed = CFrame.identity
local rightSmoothed = CFrame.identity
local refreshAccumulator = TARGET_REFRESH_INTERVAL

local speakingSide = ""
local speakingUntil = 0

type BlinkState = {
	nextTime: number,
	startTime: number,
	duration: number,
}

local faceRandom = Random.new()
local now = os.clock()
local leftBlink: BlinkState = {
	nextTime = now + faceRandom:NextNumber(1.5, 3.5),
	startTime = -1,
	duration = 0.15,
}
local rightBlink: BlinkState = {
	nextTime = now + faceRandom:NextNumber(2.2, 4.8),
	startTime = -1,
	duration = 0.15,
}

local dialogRemotes = ReplicatedStorage:WaitForChild("DialogRemotes", 15)
local dialogOpened = dialogRemotes and dialogRemotes:WaitForChild("DialogOpened", 10)
local dialogClosed = dialogRemotes and dialogRemotes:WaitForChild("DialogClosed", 10)

if dialogOpened and dialogOpened:IsA("RemoteEvent") then
	dialogOpened.OnClientEvent:Connect(function(payload)
		if type(payload) ~= "table" or payload.monologue ~= true or payload.sourceModel ~= model then
			return
		end
		speakingSide = if type(payload.speaker) == "string" then payload.speaker else "Both"
		speakingUntil = os.clock() + math.max(0, tonumber(payload.speechDuration) or tonumber(payload.duration) or 4)
	end)
end

if dialogClosed and dialogClosed:IsA("RemoteEvent") then
	dialogClosed.OnClientEvent:Connect(function()
		speakingUntil = 0
		speakingSide = ""
	end)
end

local function refreshTargets()
	local leftTarget, rightTarget = chooseTargets()
	leftDesired = lookOffset(leftHead, leftTarget, LEFT_YAW_SIGN)
	rightDesired = lookOffset(rightHead, rightTarget, RIGHT_YAW_SIGN)

	if DEBUG then
		model:SetAttribute("HeadLookLeftTarget", if leftTarget then leftTarget.player.Name else "")
		model:SetAttribute("HeadLookRightTarget", if rightTarget then rightTarget.player.Name else "")
	end
end

local function applyHeadOffset(bone: Bone, offset: CFrame)
	local animatedTransform = bone.Transform
	if OVERRIDE_ANIMATED_HEAD_ROTATION then
		-- Keep any animated translation/bobbing, but replace baked head rotation so
		-- nearby-player tracking is the authority for where the head looks.
		bone.Transform = CFrame.new(animatedTransform.Position) * offset
	else
		-- Optional additive mode for an idle that already contains head motion.
		bone.Transform = offset * animatedTransform
	end
end

local function blinkAmount(state: BlinkState, currentTime: number): number
	if state.startTime < 0 then
		if currentTime < state.nextTime then
			return 0
		end
		state.startTime = currentTime
		state.duration = faceRandom:NextNumber(0.13, 0.18)
	end

	local progress = (currentTime - state.startTime) / state.duration
	if progress >= 1 then
		state.startTime = -1
		state.nextTime = currentTime + faceRandom:NextNumber(2.2, 5.2)
		return 0
	end

	return math.sin(progress * math.pi)
end

local function applyEyeRetraction(bone: Bone?, amount: number)
	if not bone then
		return
	end

	-- Retract each eyeball briefly behind the face. This produces a clean blink
	-- on the Sidekick mesh without requiring texture swaps or extra eyelid parts.
	local animatedTransform = bone.Transform
	local untransformedWorld = bone.TransformedWorldCFrame * animatedTransform:Inverse()
	local worldRetraction = -facingCFrame().LookVector * BLINK_TRAVEL * amount
	local localRetraction = untransformedWorld:VectorToObjectSpace(worldRetraction)
	bone.Transform = CFrame.new(localRetraction)
end

local function applyJawAssembly(jaw: Bone?, followers: { Bone }, amount: number, sign: number)
	if not jaw then
		return
	end

	-- The imported lower teeth and tongue bones are siblings of the jaw rather
	-- than children of it. Apply the jaw's world-space delta to those bones so
	-- the whole lower mouth moves together instead of only deforming the lip.
	local animatedJawTransform = jaw.Transform
	local jawBaseWorld = jaw.TransformedWorldCFrame * animatedJawTransform:Inverse()
	local jawOffset = CFrame.Angles(JAW_ANGLE * amount * sign, 0, 0)
	local jawWorldDelta = (jawBaseWorld * jawOffset) * jawBaseWorld:Inverse()
	jaw.Transform = jawOffset

	for _, follower in followers do
		local animatedFollowerTransform = follower.Transform
		local followerBaseWorld = follower.TransformedWorldCFrame * animatedFollowerTransform:Inverse()
		follower.Transform = followerBaseWorld:ToObjectSpace(jawWorldDelta * followerBaseWorld)
	end
end

local function animateFace(currentTime: number)
	local speaking = currentTime < speakingUntil
	local mouthAmount = 0
	if speaking then
		-- Uneven layered waves read more like syllables than a constant sine flap.
		local fastWave = math.abs(math.sin(currentTime * 12.5))
		local slowWave = 0.72 + 0.28 * math.sin(currentTime * 4.3)
		mouthAmount = math.clamp(fastWave * slowWave, 0.08, 1)
	end

	applyJawAssembly(
		leftJaw,
		leftMouthFollowers,
		-- FBX .L is the character's anatomical left, which is the visible right
		-- head when the player faces them. Dialog sides are player-facing sides.
		if speakingSide == "Right" or speakingSide == "Both" then mouthAmount else 0,
		LEFT_JAW_SIGN
	)
	applyJawAssembly(
		rightJaw,
		rightMouthFollowers,
		if speakingSide == "Left" or speakingSide == "Both" then mouthAmount else 0,
		RIGHT_JAW_SIGN
	)

	local leftBlinkAmount = blinkAmount(leftBlink, currentTime)
	local rightBlinkAmount = blinkAmount(rightBlink, currentTime)
	for _, eyeBone in leftEyeBones do
		applyEyeRetraction(eyeBone, leftBlinkAmount)
	end
	for _, eyeBone in rightEyeBones do
		applyEyeRetraction(eyeBone, rightBlinkAmount)
	end
end

RunService.PreSimulation:Connect(function(deltaTime: number)
	if not model.Parent or not leftHead.Parent or not rightHead.Parent then
		return
	end

	refreshAccumulator += deltaTime
	if refreshAccumulator >= TARGET_REFRESH_INTERVAL then
		refreshAccumulator %= TARGET_REFRESH_INTERVAL
		refreshTargets()
	end

	local alpha = 1 - math.exp(-TURN_SPEED * deltaTime)
	leftSmoothed = leftSmoothed:Lerp(leftDesired, alpha)
	rightSmoothed = rightSmoothed:Lerp(rightDesired, alpha)
	applyHeadOffset(leftHead, leftSmoothed)
	applyHeadOffset(rightHead, rightSmoothed)
	animateFace(os.clock())
end)
