local addonName, ns = ...

local UP = ns or _G.UnsealedPaladin or {}
_G.UnsealedPaladin = UP
UP.addonName = addonName or UP.addonName or "UnsealedPaladin"

local JUDGEMENT = 20271
local nextJudgementCheck = 0

UP.state = {
	seal = nil,
	charges = { count = 0, mode = "read" },
	access = "unknown",
	nextPoll = 0,
}

local DEFAULTS = {
	point = "CENTER",
	relativePoint = "CENTER",
	x = 0,
	y = -40,
	scale = 1,
	locked = false,
}

local function Say(message)
	print("|cffd4af37Unsealed Paladin|r: " .. message)
end

function UP.IsPaladin()
	local _, classToken = UnitClass("player")
	if classToken == "PALADIN" then
		return true
	end
	if UnitClassBase and UnitClassBase("player") == "PALADIN" then
		return true
	end
	return false
end

local function DurationFor(seal)
	local learned = UP.db and UP.db.durations and UP.db.durations[seal.key]
	if type(learned) == "number" and learned > 0 and learned < 120 then
		return learned
	end
	return UP.SEAL_DURATION
end

local function RememberDuration(seal, duration)
	if not UP.db or type(duration) ~= "number" or duration <= 0 or duration >= 120 then
		return
	end
	UP.db.durations[seal.key] = duration
end

-- Forever can return nil instead of throwing when it hides an active buff.
-- Prefer a spell-specific answer: other seals may still be readable.
local function AuraMayBeHidden(spellID)
	if C_Secrets and C_Secrets.ShouldSpellAuraBeSecret then
		local ok, hidden = pcall(C_Secrets.ShouldSpellAuraBeSecret, spellID)
		if ok and not UP.ValueIsSecret(hidden) and type(hidden) == "boolean" then
			return hidden
		end
	end
	if InCombatLockdown() then
		return true
	end
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local ok, hidden = pcall(C_Secrets.ShouldAurasBeSecret)
		return ok and not UP.ValueIsSecret(hidden) and hidden == true
	end
	return false
end

function UP.ReadAura(spellID)
	if UP.ValueIsSecret(spellID) or not spellID then
		return nil, "secret"
	end
	if not C_UnitAuras or not C_UnitAuras.GetPlayerAuraBySpellID then
		return nil, "unsupported"
	end
	local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
	if not ok or UP.TableIsSecret(aura) then
		return nil, "secret"
	end
	if aura == nil then
		return nil, AuraMayBeHidden(spellID) and "secret" or "missing"
	end
	return aura, "ok"
end

local function ApplySeal(seal, spellID, startTime, duration, expires, source)
	local name = UP.SpellName(spellID) or seal.name
	UP.state.seal = {
		key = seal.key,
		name = name,
		color = seal.color,
		spellID = spellID,
		start = startTime,
		duration = duration,
		expires = expires,
		source = source,
	}
end

local function SyncAuraTiming(seal, spellID, aura, freshCast)
	local ok, readable = pcall(function()
		local expires = aura.expirationTime
		local duration = aura.duration
		if UP.ValueIsSecret(expires) or UP.ValueIsSecret(duration) then
			return false
		end
		if type(expires) ~= "number" or type(duration) ~= "number" or duration <= 0 or expires <= GetTime() then
			return false
		end
		local start = expires - duration
		-- A same-seal refresh can briefly return the previous cast's timing.
		if freshCast and start < UP.state.seal.start - 0.5 then
			return true
		end
		ApplySeal(seal, spellID, start, duration, expires, "aura")
		RememberDuration(seal, duration)
		return true
	end)
	return ok and readable or false
end

local function TrySecretChargeText(aura, seal)
	if not aura or not UP.chargeFont or not C_UnitAuras or not C_UnitAuras.GetAuraApplicationDisplayCount then
		return false
	end
	local instanceID
	local readOk = pcall(function()
		instanceID = aura.auraInstanceID
	end)
	if not readOk or UP.ValueIsSecret(instanceID) or instanceID == nil then
		return false
	end
	local setOk = pcall(function()
		local text = C_UnitAuras.GetAuraApplicationDisplayCount("player", instanceID, 1, UP.MAX_CHARGES)
		UP.chargeFont:SetText(text)
		local color = seal.color
		UP.chargeFont:SetTextColor(color[1], color[2], color[3], 1)
		UP.chargeFont:SetAlpha(1)
	end)
	return setOk
end

function UP.OnSealCast(spellID)
	local seal = UP.ResolveSeal(spellID)
	if not seal then
		return false
	end
	UP.test = nil
	local now = GetTime()
	local duration = DurationFor(seal)
	ApplySeal(seal, spellID, now, duration, now + duration, "cast")
	return true
end

function UP.ResyncSeal()
	if UP.test then
		return
	end
	local current = UP.state.seal
	-- During combat a lookup can alternate between nil, a restricted value
	-- and an older snapshot. Neither a target change nor a proc is a cast.
	-- Keep the known deadline until expiry, another cast or combat exit.
	if current and InCombatLockdown() then
		UP.state.access = "combat-timer"
		return
	end
	local freshCast = current and current.source == "cast" and GetTime() - current.start < 1.5
	local unavailable = false
	for spellID, seal in pairs(UP.SPELL_TO_SEAL) do
		local aura, how = UP.ReadAura(spellID)
		-- A successful swap can arrive before the old aura disappears.
		if how == "ok" and (not freshCast or seal.key == current.key) then
			if SyncAuraTiming(seal, spellID, aura, freshCast) then
				UP.state.access = "readable"
				return
			end
			-- An unreadable duration must not resurrect an expired seal as
			-- a permanently full crescent. Only keep an existing matching timer.
			if current and current.key ~= seal.key then
				UP.state.seal = nil
			end
			UP.state.access = "partial"
			return
		elseif (how == "secret" or how == "unsupported") and (not current or current.spellID == spellID) then
			unavailable = true
		end
	end

	if unavailable then
		-- Keep the original expiry. SealFraction still expires it during combat.
		UP.state.access = "secret"
		return
	end

	if not freshCast then
		UP.state.seal = nil
	end
	UP.state.access = "readable"
end

function UP.ResyncCharges()
	if UP.test then
		return
	end
	-- The engine owns the live stack text, including consumption and expiry.
	-- No target or swing events are needed to infer how many hits landed.
	if UP.echoDisplay and InCombatLockdown() then
		if UP.state.charges.mode ~= "native" then
			UP.state.charges = { mode = "native" }
		end
		return
	end
	local sawSecret = false
	for i = 1, #UP.SEALS do
		local seal = UP.SEALS[i]
		if seal.echo then
			local aura, how = UP.ReadAura(seal.echo)
			if how == "ok" then
				local apps
				local appsOk = pcall(function()
					apps = aura.applications
				end)
				if not appsOk or UP.ValueIsSecret(apps) or type(apps) ~= "number" then
					if TrySecretChargeText(aura, seal) then
						UP.state.charges = {
							count = nil,
							color = seal.color,
							sealName = seal.name,
							mode = "display",
						}
						return
					end
					sawSecret = true
				else
					if apps < 1 then
						apps = 1
					elseif apps > UP.MAX_CHARGES then
						apps = UP.MAX_CHARGES
					end
					UP.state.charges = {
						count = apps,
						color = seal.color,
						sealName = seal.name,
						mode = "read",
					}
					return
				end
			elseif how ~= "missing" then
				sawSecret = true
			end
		end
	end

	if sawSecret or InCombatLockdown() then
		-- Never keep displaying old stacks after losing access to the buff.
		UP.state.charges = { mode = UP.echoDisplay and "native" or "unknown" }
		return
	end

	UP.state.charges = { count = 0, color = nil, sealName = nil, mode = "read" }
end

function UP.Resync()
	UP.ResyncSeal()
	UP.ResyncCharges()
end

local function SealFraction()
	if UP.test then
		local left = UP.test.expires - GetTime()
		if left <= 0 then
			UP.test.expires = GetTime() + UP.test.duration
			left = UP.test.duration
		end
		return UP.test.seal, left / UP.test.duration
	end

	local seal = UP.state.seal
	if not seal then
		return nil, 0
	end
	local left = seal.expires - GetTime()
	if left <= 0 then
		UP.state.seal = nil
		return nil, 0
	end
	local fraction = left / seal.duration
	if fraction > 1 then
		fraction = 1
	elseif fraction < 0 then
		fraction = 0
	end
	return seal, fraction
end

local function JudgementDurationReady()
	-- Ignore the global cooldown. Only WoW needs to evaluate the result.
	local cooldown = C_Spell.GetSpellCooldownDuration(JUDGEMENT, true)
	if cooldown then
		return cooldown:IsZero()
	end
end

local function JudgementReady()
	if not C_Spell then
		return false, "cooldown API unavailable"
	end
	if C_SpellBook and C_SpellBook.IsSpellKnown and not C_SpellBook.IsSpellKnown(JUDGEMENT) then
		return false, "not learned"
	end
	if C_Spell.GetSpellCooldownDuration then
		local ok, ready = pcall(JudgementDurationReady)
		if ok and (UP.ValueIsSecret(ready) or type(ready) == "boolean") then
			return ready
		end
	end
	local info = C_Spell.GetSpellCooldown and C_Spell.GetSpellCooldown(JUDGEMENT)
	if UP.TableIsSecret(info) or not info then
		return false, "cooldown unavailable"
	end
	if not UP.ValueIsSecret(info.isOnGCD) and info.isOnGCD then
		return true
	end
	if UP.ValueIsSecret(info.duration) or type(info.duration) ~= "number" then
		return false, "cooldown unavailable"
	end
	return info.duration == 0
end

local function RenderDisplay()
	local seal, fraction = SealFraction()
	if not seal or not UP.IsPaladin() then
		nextJudgementCheck = 0
		UP.ShowDisplay(false)
		return
	end

	local now = GetTime()
	if UP.test then
		local preview = (now - UP.test.started) % 4 < 2
		if UP.test.glow ~= preview then
			UP.test.glow = preview
			UP.SetJudgementGlow(preview)
		end
	elseif now >= nextJudgementCheck then
		nextJudgementCheck = now + 0.25
		local ok, ready = pcall(JudgementReady)
		if not ok then
			ready = false
		end
		UP.SetJudgementGlow(ready)
	end
	UP.SetSealAppearance(seal.color, fraction)
	if not UP.frame:IsShown() then
		UP.ShowDisplay(true)
	end

	local charges = UP.state.charges
	if UP.echoDisplay then
		local native = not UP.test and charges.mode == "native"
		UP.SetNativeEchoMode(native)
		if native then
			return
		end
	end
	if UP.test then
		UP.SetChargeAppearance(UP.test.charges, UP.test.seal.color, false)
		return
	end

	if charges.mode == "display" then
		UP.SetChargeAppearance(nil, charges.color, true)
		return
	elseif charges.mode == "unknown" then
		UP.SetChargeAppearance(nil, nil, false)
		return
	end
	UP.SetChargeAppearance(charges.count or 0, charges.color, false)
end

function UP.VisualTick()
	local now = GetTime()
	if not UP.test and now >= UP.state.nextPoll then
		UP.state.nextPoll = now + 0.25
		UP.Resync()
	end
	RenderDisplay()
end

function UP.ToggleTest()
	nextJudgementCheck = 0
	if not UP.IsPaladin() then
		Say("This only runs on a paladin.")
		return
	end
	if UP.test then
		UP.test = nil
		UP.Resync()
		RenderDisplay()
		Say("Test off.")
		return
	end
	local seal = UP.state.seal or UP.SealByKey("command")
	UP.test = {
		seal = seal,
		started = GetTime(),
		duration = UP.SEAL_DURATION,
		expires = GetTime() + UP.SEAL_DURATION,
		charges = UP.MAX_CHARGES,
	}
	RenderDisplay()
	Say("Test on. The Judgement glow switches on and off every 2 seconds. /up test to stop.")
end

local function StatusLines()
	local lines = {}
	local function Add(text)
		lines[#lines + 1] = text
	end
	if UP.test then
		local left = UP.test.expires - GetTime()
		if left < 0 then
			left = 0
		end
		Add(string.format("Test preview: %s, %.1fs left, %d charges.", UP.test.seal.name, left, UP.test.charges))
		return lines
	end

	local seal = UP.state.seal
	if seal then
		local left = seal.expires - GetTime()
		if left < 0 then
			left = 0
		end
		Add(string.format("Seal: %s, %.1fs left (via %s).", seal.name, left, seal.source))
	elseif UP.state.access == "partial" or UP.state.access == "secret" then
		Add("Seal: no confirmed timer.")
	else
		Add("Seal: none.")
	end

	local charges = UP.state.charges
	if charges.mode == "native" then
		Add("Charges: WoW is drawing the live player Echo stacks.")
	elseif charges.mode == "display" then
		Add("Charges: combat is hiding the number, so the game is drawing the stack text.")
	elseif charges.mode == "unknown" then
		Add("Charges: unavailable. " .. (UP.echoError or "Leave combat to initialize the Echo display."))
	else
		Add(string.format("Charges: %d (%s).", charges.count or 0, charges.sealName or "none"))
	end

	local ok, ready, reason = pcall(JudgementReady)
	if not ok then
		Add("Judgement: cooldown check failed.")
	elseif reason then
		Add("Judgement: " .. reason .. ".")
	elseif UP.ValueIsSecret(ready) then
		Add("Judgement: WoW controls the glow in combat.")
	else
		Add(ready and "Judgement: ready." or "Judgement: on cooldown.")
	end

	if UP.state.access == "combat-timer" and seal then
		Add("Combat: using the latest seal cast or pre-combat timer.")
	elseif UP.state.access == "combat-timer" then
		Add("Combat: no active seal timer.")
	elseif UP.state.access == "secret" or UP.state.access == "partial" then
		if seal then
			Add("Seal data is unavailable. Counting down from the last known timer.")
		else
			Add("Seal data is unavailable. Cast a seal to start tracking it.")
		end
	else
		Add("Aura data is readable right now.")
	end

	Add(InCombatLockdown() and "You are in combat." or "You are out of combat.")
	return lines
end

-- CopyToClipboard is protected. A focused EditBox supports the client's
-- normal copy shortcut without asking for access to the system clipboard.
local statusDialog
local function CreateStatusDialog()
	local dialog = CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
	dialog:SetSize(520, 186)
	dialog:SetPoint("CENTER")
	dialog:SetFrameStrata("DIALOG")
	dialog:EnableMouse(true)
	local title = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOP", 0, -5)
	title:SetText("Unsealed Paladin — Ctrl+C to copy, Esc to close")

	local box = CreateFrame("EditBox", nil, dialog)
	box:SetPoint("TOPLEFT", 18, -39)
	box:SetWidth(484)
	box:SetMultiLine(true)
	box:SetAutoFocus(false)
	box:SetFontObject(GameFontHighlight)
	box:SetScript("OnEscapePressed", function() dialog:Hide() end)
	box:SetScript("OnEnterPressed", function() dialog:Hide() end)
	dialog:SetScript("OnHide", function() box:ClearFocus() end)
	dialog.box = box
	return dialog
end

function UP.Status()
	local lines = StatusLines()
	for _, text in ipairs(lines) do
		Say(text)
	end
	statusDialog = statusDialog or CreateStatusDialog()
	local box = statusDialog.box
	box:SetText(table.concat(lines, "\n"))
	statusDialog:Show()
	-- The chat input releases focus after processing the slash command.
	C_Timer.After(0, function()
		if statusDialog:IsShown() then
			box:SetFocus()
			box:HighlightText()
		end
	end)
end

local function PrintHelp()
	Say("/up locks or unlocks dragging.")
	Say("/up scale 1.2  resizes the crescent (0.5 to 3).")
	Say("/up reset  centers it.")
	Say("/up test  previews a seal and 3 charges.")
	Say("/up status  shows the report and selects it for Ctrl+C.")
	Say("/unsealed and /unsealedpaladin do the same thing.")
end

local function EnsureDB()
	if UP.db then
		return
	end
	if type(_G.UnsealedPaladinDB) ~= "table" then
		_G.UnsealedPaladinDB = {}
	end
	UP.db = _G.UnsealedPaladinDB
	for key, value in pairs(DEFAULTS) do
		if UP.db[key] == nil then
			UP.db[key] = value
		end
	end
	if type(UP.db.durations) ~= "table" then
		UP.db.durations = {}
	end
end

local function Slash(message)
	EnsureDB()
	if not UP.frame then
		UP.InitDisplay()
	end
	message = strtrim(message or ""):lower()
	if message == "" or message == "lock" or message == "unlock" then
		if not UP.IsPaladin() then
			Say("This only runs on a paladin.")
			return
		end
		local locked
		if message == "lock" then
			locked = true
		elseif message == "unlock" then
			locked = false
		else
			locked = not UP.db.locked
		end
		UP.SetLocked(locked)
		if locked then
			Say("Locked.")
		elseif not UP.frame:IsShown() then
			Say("Unlocked. Use /up test to position the crescent without a seal.")
		else
			Say("Unlocked. Drag the crescent, then /up to lock it.")
		end
	elseif message:sub(1, 5) == "scale" then
		local value = tonumber(message:match("^scale%s+(.+)$"))
		if not value or value < 0.5 or value > 3 then
			Say("Usage: /up scale 0.5-3. Current scale is " .. tostring(UP.db.scale or 1) .. ".")
			return
		end
		UP.db.scale = value
		UP.ApplyLayout()
		Say("Scale set to " .. tostring(value) .. ".")
	elseif message == "reset" then
		UP.db.point = DEFAULTS.point
		UP.db.relativePoint = DEFAULTS.relativePoint
		UP.db.x = DEFAULTS.x
		UP.db.y = DEFAULTS.y
		UP.ApplyLayout()
		Say("Position reset.")
	elseif message == "test" then
		UP.ToggleTest()
	elseif message == "status" then
		UP.Status()
	else
		PrintHelp()
	end
end

local function OnLoaded(name)
	if name ~= UP.addonName then
		return
	end
	EnsureDB()
end

local function OnLogin()
	EnsureDB()
	UP.InitDisplay()
	if not UP.IsPaladin() then
		UP.ShowDisplay(false)
		return
	end
	UP.InitEchoDisplay()
	UP.VisualTick()
	if not UP.db.greeted then
		UP.db.greeted = true
		Say("Cast a seal or use /up test, then drag the crescent and use /up to lock it.")
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_DEAD")
events:RegisterEvent("SPELL_UPDATE_COOLDOWN")
if events.RegisterUnitEvent then
	events:RegisterUnitEvent("UNIT_AURA", "player")
	events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
else
	events:RegisterEvent("UNIT_AURA")
	events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
end

events:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		OnLoaded(...)
	elseif event == "PLAYER_LOGIN" then
		OnLogin()
	elseif event == "SPELL_UPDATE_COOLDOWN" then
		nextJudgementCheck = 0
	elseif event == "PLAYER_DEAD" then
		UP.state.seal = nil
		UP.state.charges = { count = 0, mode = "read" }
		if UP.frame and not UP.test then
			UP.ShowDisplay(false)
		end
	elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
		if event == "PLAYER_REGEN_ENABLED" and UP.frame and UP.IsPaladin() then
			UP.InitEchoDisplay()
		end
		if UP.frame and UP.IsPaladin() and not UP.test then
			UP.state.nextPoll = 0
			UP.VisualTick()
		end
	elseif event == "UNIT_AURA" then
		local unit = ...
		if unit == "player" and UP.frame and UP.IsPaladin() and not UP.test then
			-- Refresh the counter on the aura event itself. OnUpdate still
			-- covers native widgets that finish updating later in the frame.
			UP.state.nextPoll = 0
			UP.VisualTick()
		end
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		local unit, _, spellID = ...
		if unit == "player" and UP.frame and UP.IsPaladin() and not UP.ValueIsSecret(spellID) then
			if spellID == JUDGEMENT and not UP.test then
				-- The spellcast can arrive one frame before cooldown data.
				UP.SetJudgementGlow(false)
				nextJudgementCheck = GetTime() + 0.25
			elseif UP.OnSealCast(spellID) then
				UP.state.nextPoll = 0
				nextJudgementCheck = 0
				RenderDisplay()
			end
		end
	end
end)

SLASH_UNSEALEDPALADIN1 = "/up"
SLASH_UNSEALEDPALADIN2 = "/unsealedpaladin"
SLASH_UNSEALEDPALADIN3 = "/unsealed"
SlashCmdList.UNSEALEDPALADIN = Slash
