-- Run with Lua 5.1. Exercise the widget bindings, not Blizzard's secure renderer.
local combat, now = true, 10
local events, container, anyEcho
local slots = {}
local function noop() end
local widget = {}
function widget:SetScript(name, callback) self[name] = callback end
function widget:SetShown(value) self.shown = value end
function widget:IsShown() return self.shown end
function widget:Hide() self.shown = false end
function widget:Show() self.shown = true end
function widget:SetUnit(unit) self.unit = unit end
function widget:SetEnabled(enabled) self.enabled = enabled end
function widget:SetPoint(...) self.anchor = { ... } end
function widget:SetText(text)
	self.text = text
	self.writes = (rawget(self, "writes") or 0) + 1
end
function widget:SetTextColor(r, g, b) self.ink = { r, g, b } end
function widget:SetAlpha(value) self.alpha = value end
function widget:SetAlphaFromBoolean(value, yes, no) self.alpha = value and yes or no end
function widget:SetColorTexture() error("Echo count must have a transparent background") end
function widget:SetApplicationCount(font, options)
	assert(options.formatter == "integer")
	self.countFont = font
end
function widget:SetApplicationBar(bar, options)
	assert(options.minApplications == 3 and options.maxApplications == 3)
	self.glow = bar
end
function widget:AddAuraSlot(key, filter, options)
	assert(filter == "HELPFUL")
	local ids = options.candidateFilters.includeSpellIDs
	local button = CreateFrame("AuraButton")
	options.initializeFrame(button)
	if key == "anyEcho" then
		for id in pairs(slots) do assert(ids[id]) end
		anyEcho = button
		button:Hide()
		return button
	end
	local id = next(ids)
	assert(ids[id] and not next(ids, id) and not slots[id])
	slots[id] = button
	return button
end
function CreateFrame(kind)
	local w = setmetatable({ shown = true }, { __index = function(_, key) return widget[key] or noop end })
	events = events or w
	if kind == "AuraContainer" then
		assert(not combat, "container created during combat")
		container = w
	end
	return w
end
widget.CreateFontString = CreateFrame
widget.CreateTexture = CreateFrame
widget.CreateAnimationGroup = CreateFrame
widget.CreateAnimation = CreateFrame
function InCombatLockdown() return combat end
function GetTime() return now end
function UnitClass() return "Paladin", "PALADIN" end
SlashCmdList = {}
C_StringUtil = { CreateAbbreviatedNumberFormatter = function() return "integer" end }
local auras = {}
C_UnitAuras = { GetPlayerAuraBySpellID = function(id) return auras[id] end }

local up = { db = { durations = {}, greeted = true } }
for _, file in ipairs({ "Seals.lua", "Crescent.lua", "Tracker.lua" }) do
	assert(loadfile(file))("UnsealedPaladin", up)
end
events:OnEvent("PLAYER_LOGIN")
assert(not container, "login in combat must defer setup")
events:OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 20375)
up.VisualTick()
assert(up.chargeFont.text == "?", "unreadable stacks should not be presented as zero")

combat = false
auras[20375] = { duration = 30, expirationTime = 40 }
auras[1311703] = { applications = 3 }
events:OnEvent("PLAYER_REGEN_ENABLED")
assert(container and container.unit == "player" and container.enabled)
assert(up.chargeFont.text == "3" and up.echoDisplay:IsShown() and up.echoDisplay.alpha == 0)
for i = 1, 5 do
	assert(up.chargeFont.anchor[i] == up.echoDisplay.anchor[i], "Echo digits are misaligned")
end
-- Visible frames should not need a polling tick to show the first stack.
auras[1311703] = nil
events:OnEvent("UNIT_AURA", "player")
assert(up.chargeFont.text == "0")
auras[1311703] = { applications = 1 }
events:OnEvent("UNIT_AURA", "player")
assert(up.chargeFont.text == "1")
local n = 0
for _, seal in ipairs(up.SEALS) do
	if seal.echo then
		local button = slots[seal.echo]
		assert(button and button.glow and button.countFont ~= up.chargeFont)
		for i = 1, 3 do assert(button.countFont.ink[i] == seal.color.accent[i]) end
		n = n + 1
	end
end
assert(n == 6)

combat, auras = true, {}
events:OnEvent("PLAYER_REGEN_DISABLED")
assert(up.echoDisplay.alpha == 1 and up.state.charges.mode == "native")
assert(up.chargeFont.text == "0" and up.chargeFont.alpha == 1, "missing neutral zero")
local command = slots[1311703].countFont
local zeroWrites = up.chargeFont.writes
anyEcho:Show()
for count = 1, 3 do
	command:SetText(tostring(count)) -- simulate the engine updating its own text
	events:OnEvent("UNIT_AURA", "player")
	assert(up.chargeFont.alpha == 0, "zero still visible on first stack")
	now = now + 1
	events:OnEvent("PLAYER_TARGET_CHANGED")
	up.VisualTick()
	assert(command.text == tostring(count), "Lua overwrote engine text")
	assert(up.chargeFont.alpha == 0, "zero overlaps live Echo count")
	assert(up.chargeFont.writes == zeroWrites, "reset the neutral digit during combat")
end
events:OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 20154)
assert(up.echoDisplay.alpha == 1 and command.text == "3", "swap prematurely cleared Echo")
command:SetText("")
slots[1311704].countFont:SetText("1")
up.VisualTick()
assert(command.text == "" and slots[1311704].countFont.text == "1")
up.ToggleTest()
assert(up.echoDisplay.alpha == 0 and up.chargeFont.text == "3" and up.chargeFont.alpha > 0)
up.ToggleTest()
assert(up.echoDisplay.alpha == 1)
anyEcho:Hide()
events:OnEvent("UNIT_AURA", "player")
assert(up.chargeFont.alpha == 1 and up.chargeFont.text == "0", "zero did not return")
anyEcho.IsShown = function() error("visibility unavailable") end
up.VisualTick()
assert(not up.chargeFont:IsShown() and up.echoDisplay.alpha == 1, "fallback should show only native digits")
combat = false
auras[20154] = { duration = 30, expirationTime = now + 30 }
events:OnEvent("PLAYER_REGEN_ENABLED")
assert(up.echoDisplay.alpha == 0 and up.chargeFont:IsShown() and up.chargeFont.text == "0")
print("Player Echo bindings and fallback passed")
