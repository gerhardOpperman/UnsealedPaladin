local addonName, ns = ...

local UP = ns or _G.UnsealedPaladin or {}
_G.UnsealedPaladin = UP
UP.addonName = addonName or "UnsealedPaladin"

UP.SEAL_DURATION = 30
UP.MAX_CHARGES = 3

-- Base and highlight pairs drawn from the Forever spell icon palettes.
local COLORS = {
	command       = { 0.89, 0.22, 0.03, accent = { 1.00, 0.74, 0.13 } },
	righteousness = { 0.46, 0.64, 0.65, accent = { 0.87, 0.98, 0.95 } },
	wisdom        = { 0.08, 0.54, 0.76, accent = { 0.60, 0.90, 1.00 } },
	light         = { 0.93, 0.70, 0.39, accent = { 1.00, 0.97, 0.89 } },
	justice       = { 0.73, 0.56, 0.22, accent = { 0.98, 0.88, 0.56 } },
	fury          = { 0.70, 0.24, 0.08, accent = { 0.98, 0.83, 0.62 } },
	crusader      = { 1.00, 0.58, 0.15, accent = { 1.00, 1.00, 0.77 } },
	martyrdom     = { 0.76, 0.45, 0.15, accent = { 0.99, 0.94, 0.53 } },
}

UP.NEUTRAL_COLOR = { 0.85, 0.80, 0.65 }
UP.EMPTY_COLOR = { 0.45, 0.40, 0.32 }

UP.SEALS = {}
UP.SPELL_TO_SEAL = {}

local function AddSeal(key, name, echo, spells)
	local seal = {
		key = key,
		name = name,
		color = COLORS[key],
		echo = echo,
		spells = spells,
	}
	UP.SEALS[#UP.SEALS + 1] = seal
	for i = 1, #spells do
		UP.SPELL_TO_SEAL[spells[i]] = seal
	end
end

-- Rank spell ids from the WoW Forever 1.60.1 client. Echo ids are the Unsealed Wrath
-- stack buffs (max 3). Seal of the Crusader and Seal of Martyrdom have no echo.
AddSeal("righteousness", "Seal of Righteousness", 1311704, {
	20154, 21084, 20287, 20288, 20289, 20290, 20291, 20292, 20293,
})
AddSeal("command", "Seal of Command", 1311703, {
	20375, 20915, 20918, 20919, 20920,
})
AddSeal("crusader", "Seal of the Crusader", nil, {
	21082, 20162, 20305, 20306, 20307, 20308,
})
AddSeal("justice", "Seal of Justice", 1311705, {
	20164,
})
AddSeal("light", "Seal of Light", 1328198, {
	20165, 20347, 20348, 20349,
})
AddSeal("wisdom", "Seal of Wisdom", 1328206, {
	20166, 20356, 20357,
})
AddSeal("fury", "Seal of Fury", 1311701, {
	1311649, 1311656, 20163, 20419, 20421, 20422, 20423,
})
AddSeal("martyrdom", "Seal of Martyrdom", nil, {
	407798,
})

function UP.ValueIsSecret(value)
	-- Even comparing a restricted combat value with nil can raise an error.
	if issecretvalue then
		local ok, secret = pcall(issecretvalue, value)
		if not ok or secret then
			return true
		end
	end
	if canaccessvalue then
		local ok, access = pcall(canaccessvalue, value)
		if not ok or access == false then
			return true
		end
	end
	return false
end

function UP.TableIsSecret(value)
	if UP.ValueIsSecret(value) then
		return true
	end
	if value == nil then
		return false
	end
	if issecrettable then
		local ok, secret = pcall(issecrettable, value)
		if not ok or secret then
			return true
		end
	end
	local ok = pcall(type, value)
	if not ok then
		return true
	end
	return false
end

function UP.SpellName(spellID)
	if UP.ValueIsSecret(spellID) or not spellID then
		return nil
	end
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, spellID)
		if ok and not UP.ValueIsSecret(name) and type(name) == "string" and name ~= "" then
			return name
		end
	end
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
		if ok and not UP.TableIsSecret(info) and type(info) == "table" then
			local name = info.name
			if not UP.ValueIsSecret(name) and type(name) == "string" and name ~= "" then
				return name
			end
		end
	end
	return nil
end

-- Damage procs (e.g. 25741) share their seal's localized name. Only the
-- actual cast ranks above may start a timer or enter the player aura scan.
function UP.ResolveSeal(spellID)
	if UP.ValueIsSecret(spellID) or not spellID then
		return nil
	end
	return UP.SPELL_TO_SEAL[spellID]
end

function UP.SealByKey(key)
	for i = 1, #UP.SEALS do
		if UP.SEALS[i].key == key then
			return UP.SEALS[i]
		end
	end
	return nil
end
