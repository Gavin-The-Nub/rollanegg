--!strict
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")

local TestRunner = {}
local cachedModules: { [string]: any } = {}

-- Minimal Roblox data type shims for headless Lune testing
local Vector3Shim = {}
Vector3Shim.__index = Vector3Shim

function Vector3Shim.new(x: number?, y: number?, z: number?)
	return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Vector3Shim)
end

Vector3Shim.zero = Vector3Shim.new(0, 0, 0)
Vector3Shim.one = Vector3Shim.new(1, 1, 1)

function Vector3Shim:__add(other: any)
	return Vector3Shim.new(self.X + other.X, self.Y + other.Y, self.Z + other.Z)
end

function Vector3Shim:__sub(other: any)
	return Vector3Shim.new(self.X - other.X, self.Y - other.Y, self.Z - other.Z)
end

function Vector3Shim.__mul(a: any, b: any)
	if typeof(a) == "number" then
		return Vector3Shim.new(a * b.X, a * b.Y, a * b.Z)
	elseif typeof(b) == "number" then
		return Vector3Shim.new(a.X * b, a.Y * b, a.Z * b)
	end
	return Vector3Shim.new(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end

function Vector3Shim.__eq(a: any, b: any): boolean
	return getmetatable(a) == Vector3Shim
		and getmetatable(b) == Vector3Shim
		and a.X == b.X
		and a.Y == b.Y
		and a.Z == b.Z
end

function Vector3Shim:Lerp(goal: any, alpha: number)
	return Vector3Shim.new(
		self.X + (goal.X - self.X) * alpha,
		self.Y + (goal.Y - self.Y) * alpha,
		self.Z + (goal.Z - self.Z) * alpha
	)
end

function Vector3Shim:Magnitude(): number
	return math.sqrt(self.X * self.X + self.Y * self.Y + self.Z * self.Z)
end

local Color3Shim = {}

function Color3Shim.fromRGB(r: number, g: number, b: number)
	return { R = r / 255, G = g / 255, B = b / 255, _r = r, _g = g, _b = b }
end

function Color3Shim.new(r: number?, g: number?, b: number?)
	return { R = r or 0, G = g or 0, B = b or 0 }
end

local ColorSequenceKeypointShim = {}

function ColorSequenceKeypointShim.new(t: number, color: any)
	return { Time = t, Value = color }
end

local ColorSequenceShim = {}

function ColorSequenceShim.new(a: any, b: any?)
	if typeof(a) == "table" and a[1] ~= nil then
		return { Keypoints = a }
	end
	return { Keypoints = { ColorSequenceKeypointShim.new(0, a), ColorSequenceKeypointShim.new(1, b or a) } }
end

local CFrameShim = {}
CFrameShim.__index = CFrameShim

function CFrameShim.new(x: any?, y: number?, z: number?)
	if typeof(x) == "table" and x.X ~= nil then
		return setmetatable({ Position = Vector3Shim.new(x.X, x.Y, x.Z) }, CFrameShim)
	end
	return setmetatable({ Position = Vector3Shim.new(x or 0, y or 0, z or 0) }, CFrameShim)
end

function CFrameShim.lookAt(pos: any, target: any)
	return setmetatable({ Position = pos, Target = target }, CFrameShim)
end

function CFrameShim.Angles(rx: number?, ry: number?, rz: number?)
	return setmetatable({ Position = Vector3Shim.zero, Angles = { rx or 0, ry or 0, rz or 0 } }, CFrameShim)
end

function CFrameShim.__mul(a: any, b: any)
	return setmetatable({ Position = a.Position, Target = b.Target or a.Target }, CFrameShim)
end

local NumberRangeShim = {}

function NumberRangeShim.new(minVal: number, maxVal: number?)
	return { Min = minVal, Max = maxVal or minVal }
end

local RandomShim = {}
RandomShim.__index = RandomShim
local autoSeedCounter = 0

local function xorshift32(state: number): number
	state = bit32.bxor(state, bit32.lshift(state, 13))
	state = bit32.bxor(state, bit32.rshift(state, 17))
	state = bit32.bxor(state, bit32.lshift(state, 5))
	return state
end

--[[
	Deterministic PRNG shim matching Roblox Random.new(seed?) API.
	Uses 32-bit xorshift with warmup rounds so small integer seeds produce uniform outputs.
]]
function RandomShim.new(seed: number?)
	local raw: number
	if seed ~= nil then
		raw = math.floor(seed)
	else
		autoSeedCounter += 1
		raw = math.floor(os.clock() * 1e6) + autoSeedCounter * 2654435761
	end
	local state = bit32.bxor(raw, 0x9E3779B9)
	if state == 0 then
		state = 0x6D2B79F5
	end
	for _ = 1, 8 do
		state = xorshift32(state)
	end
	return setmetatable({ _state = state }, RandomShim)
end

function RandomShim:NextNumber(minVal: number?, maxVal: number?): number
	self._state = xorshift32(self._state)
	local u = self._state / 4294967296
	if minVal ~= nil and maxVal ~= nil then
		return minVal + u * (maxVal - minVal)
	elseif minVal ~= nil then
		return u * minVal
	end
	return u
end

function RandomShim:NextInteger(minVal: number, maxVal: number): number
	if minVal > maxVal then
		error(("NextInteger: min (%s) must be <= max (%s)"):format(tostring(minVal), tostring(maxVal)), 2)
	end
	if minVal == maxVal then
		return minVal
	end
	local span = maxVal - minVal + 1
	local val = minVal + math.floor(self:NextNumber() * span)
	if val > maxVal then
		val = maxVal
	end
	return val
end

local SHIM_GLOBALS: { [string]: any } = {
	Vector3 = Vector3Shim,
	Color3 = Color3Shim,
	ColorSequence = ColorSequenceShim,
	ColorSequenceKeypoint = ColorSequenceKeypointShim,
	CFrame = CFrameShim,
	NumberRange = NumberRangeShim,
	Random = RandomShim,
	tick = os.clock,
	task = task,
}

local function applyShims(target: { [string]: any })
	for k, v in pairs(SHIM_GLOBALS) do
		target[k] = v
	end
end

function TestRunner.installShims(targetEnv: { [string]: any }?)
	applyShims(_G :: any)
	if targetEnv then
		applyShims(targetEnv)
	end
	local ok, callerEnv = pcall(getfenv, 2)
	if ok and typeof(callerEnv) == "table" and callerEnv ~= _G then
		applyShims(callerEnv :: { [string]: any })
	end
end

function TestRunner.loadLuau(path: string, envOverrides: { [string]: any }?): any
	if not envOverrides and cachedModules[path] ~= nil then
		return cachedModules[path]
	end
	local src = fs.readFile(path)
	local okCompile, bytecodeOrErr = pcall(luau.compile, src)
	if not okCompile then
		error(("Failed to compile %s: %s"):format(path, tostring(bytecodeOrErr)))
	end
	local env: { [string]: any } = {}
	for k, v in pairs(_G :: any) do
		env[k] = v
	end
	applyShims(env)
	if envOverrides then
		for k, v in pairs(envOverrides) do
			env[k] = v
		end
	end
	local fn = luau.load(bytecodeOrErr, {
		debugName = "@" .. path,
		environment = env,
	})
	local result = fn()
	if not envOverrides then
		cachedModules[path] = result
	end
	return result
end

TestRunner.requireModule = TestRunner.loadLuau

function TestRunner.assertTrue(cond: boolean, msg: string?)
	if not cond then
		error(msg or "Assertion failed: expected true", 2)
	end
end

function TestRunner.assertEq(actual: any, expected: any, msg: string?)
	if actual ~= expected then
		error(("%s (expected %s, got %s)"):format(msg or "Equality failed", tostring(expected), tostring(actual)), 2)
	end
end

function TestRunner.assertNear(actual: number, expected: number, eps: number?, msg: string?)
	local tol = eps or 1e-4
	if math.abs(actual - expected) > tol then
		error(("%s (expected ~%s, got %s)"):format(msg or "Near check failed", tostring(expected), tostring(actual)), 2)
	end
end

return TestRunner
