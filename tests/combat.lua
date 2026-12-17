-- Run with Lua 5.1 from the addon directory. No WoW client needed.
local now, combat, mode = 100, false, "readable"
local auras = { [20375] = { duration = 30, expirationTime = 130 } }
local events = {}
function events:RegisterEvent() end
function events:SetScript(_, callback) self.fire = callback end
function CreateFrame() return events end
function UnitClass() return "Paladin", "PALADIN" end
function GetTime() return now end
function InCombatLockdown() return combat end
SlashCmdList = {}
C_Secrets = {
	ShouldSpellAuraBeSecret = function(id)
		return mode == "hidden" and id == 20375
	end,
}
C_UnitAuras = {
	GetPlayerAuraBySpellID = function(id)
		if mode == "error" then error("Restricted aura") end
		if mode == "nil" or (mode == "hidden" and id == 20375) then return nil end
		return auras[id]
	end,
}

local up = { db = { durations = {} }, frame = {} }
function up.frame:IsShown() return self.shown end
function up.ShowDisplay(visible) up.frame.shown = visible end
function up.SetSealAppearance(_, fraction) up.fraction = fraction end
function up.SetJudgementGlow(ready) up.glow = ready end
function up.SetChargeAppearance() end
function up.InitEchoDisplay() end
for _, file in ipairs({ "Seals.lua", "Tracker.lua" }) do
	assert(loadfile(file))("UnsealedPaladin", up)
end

local function tick(time)
	now = time
	events:fire("UNIT_AURA", "player")
	if up.frame:IsShown() then up.VisualTick() end
end

local function cast(id)
	events:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", id)
end

local function expectSeal(key, expires)
	assert(up.frame:IsShown(), "unexpectedly hidden at " .. now)
	assert(up.state.seal.key == key and up.state.seal.expires == expires, "wrong timer at " .. now)
	assert(math.abs(up.fraction - (expires - now) / up.state.seal.duration) < 1e-6)
end

-- The aura was visible before the pull; a restricted lookup can return nil.
auras[1311703] = { applications = 2 }
tick(101)
expectSeal("command", 130)
assert(up.state.charges.count == 2)
auras[1311703] = nil
combat, mode = true, "hidden"
tick(105)
expectSeal("command", 130)
assert(up.state.access == "combat-timer")
assert(up.state.charges.mode == "unknown" and not up.state.charges.count, "stale Echo count")
-- A target swap can coincide with a nil read even if the predicate returns false.
mode = "nil"
events:fire("PLAYER_TARGET_CHANGED")
events:fire("UNIT_AURA", "target")
tick(106)
expectSeal("command", 130)
mode = "error"
tick(107)
expectSeal("command", 130)

-- Clients without secrecy predicates can return nil for the entire fight.
C_Secrets, mode = nil, "nil"
cast(20154)
tick(110)
expectSeal("righteousness", 137)
-- Hit and Echo proc spells can have the exact same name as a castable rank.
C_Spell = { GetSpellName = function(id)
	if id == 20154 or id == 25741 then return "Seal of Righteousness" end
	if id == 20375 or id == 20424 then return "Seal of Command" end
end }
cast(25741)
cast(20424)
events:fire("UNIT_SPELLCAST_SUCCEEDED", "target", "cast", 20375)
expectSeal("righteousness", 137)
assert(not up.SPELL_TO_SEAL[25741] and not up.SPELL_TO_SEAL[20424])
cast(20154)
tick(115)
expectSeal("righteousness", 140)
mode = "readable" -- the old Command snapshot is still present
tick(116)
expectSeal("righteousness", 140)
mode = "nil"
-- No target, range or mana APIs: only Judgement's own cooldown matters.
local onCooldown = false
C_Spell.GetSpellCooldownDuration = function(id, ignoreGCD)
	assert(id == 20271 and ignoreGCD == true)
	return { IsZero = function() return not onCooldown end }
end
events:fire("SPELL_UPDATE_COOLDOWN")
up.VisualTick()
assert(up.glow, "Judgement should glow without a target")
cast(20271) -- Judgement does not consume or refresh the seal.
assert(not up.glow, "Judgement cast should dim the rim immediately")
onCooldown = true
tick(117)
assert(not up.glow, "cooldown should keep the rim dark")
onCooldown = false
events:fire("SPELL_UPDATE_COOLDOWN")
up.VisualTick()
assert(up.glow, "cooldown completion should restore glow without waiting for a poll")
expectSeal("righteousness", 140)
C_Spell.GetSpellCooldownDuration = function() error("restricted cooldown") end
tick(118)
assert(not up.glow, "failed cooldown check left the rim lit")
C_Spell.GetSpellCooldown = function() return { duration = 0 } end
tick(118.5)
assert(up.glow, "readable fallback should recover from a failed duration check")
C_Spell.GetSpellCooldownDuration = nil
C_Spell.GetSpellCooldown = function() return { duration = 1.5, isOnGCD = true } end
tick(119)
assert(up.glow, "global cooldown hid the ready glow")
C_Spell.GetSpellCooldown = function() return { duration = 0, isOnGCD = false } end
tick(119.5)
assert(up.glow, "fallback missed the end of the cooldown")
C_Spell.GetSpellCooldown = function() return { duration = 10, isOnGCD = false } end
tick(120)
assert(not up.glow, "fallback ignored Judgement cooldown")
tick(139)
expectSeal("righteousness", 140)
tick(140)
assert(not up.frame:IsShown() and not up.state.seal, "expired seal still showing")
mode = "readable"
auras[20375] = { duration = 0, expirationTime = 0 }
tick(141)
assert(not up.frame:IsShown(), "untimed aura revived a full crescent")

mode = "nil"
cast(20375)
tick(144)
expectSeal("command", 171)
combat, mode = false, "readable"
auras[20375] = { duration = 30, expirationTime = 168 }
events:fire("PLAYER_REGEN_ENABLED")
expectSeal("command", 168)
auras[20375] = nil
tick(145)
assert(not up.frame:IsShown(), "confirmed removal did not hide the display")

-- A new cast can arrive before the client updates the old buff.
auras[20375] = { duration = 30, expirationTime = 156 }
tick(146)
expectSeal("command", 156)
cast(20375)
tick(146.25)
expectSeal("command", 176)
cast(20154)
tick(146.5)
expectSeal("righteousness", 176.25)
combat, mode = true, "nil"
tick(150)
expectSeal("righteousness", 176.25)
combat, mode = false, "readable"
auras[20375] = nil
events:fire("PLAYER_REGEN_ENABLED")
assert(not up.frame:IsShown(), "seal lost during combat still showing after combat")
cast(20375)
events:fire("PLAYER_DEAD")
assert(not up.frame:IsShown() and not up.state.seal, "death left a timer running")
print("Combat seal tracking passed")
