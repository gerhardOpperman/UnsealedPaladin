local addonName, ns = ...

local UP = ns or _G.UnsealedPaladin or {}
_G.UnsealedPaladin = UP

-- The track spans 184 units with 8 units of padding at either end of the atlas.
local ATLAS = "Interface\\AddOns\\" .. addonName .. "\\Crescent.tga"
local WIDTH, HEIGHT, HALF_ARC = 50, 200, 92
local BOTTOM_UV = 0.5 + HALF_ARC / HEIGHT
local CHARGE_X, CHARGE_Y = 10, HALF_ARC + 17
local track, fill, highlight, spark, glowFrame, halo, rim
local lastColor, lastFraction
local nativeActive = false

local function MakeTexture(parent, layer)
	local tex = parent:CreateTexture(nil, layer)
	tex:SetTexture(ATLAS)
	tex:SetSize(WIDTH, HEIGHT)
	if tex.SetSnapToPixelGrid then
		tex:SetSnapToPixelGrid(false)
		tex:SetTexelSnappingBias(0)
	end
	return tex
end

local function ChargeFont(parent)
	local font = parent:CreateFontString(nil, "OVERLAY")
	font:SetFont("Fonts\\FRIZQT__.TTF", 21, "OUTLINE")
	font:SetShadowColor(0, 0, 0, 0.9)
	font:SetShadowOffset(1, -1)
	font:SetJustifyH("CENTER")
	return font
end

-- Only Blizzard sees the restricted count. It shows this highlight at three
-- stacks, independently of the text, without a Lua comparison during combat.
local function AddMaxStackGlow(button, color)
	local bar = CreateFrame("StatusBar", nil, button)
	bar:SetAllPoints(button)
	button:SetApplicationBar(bar, { minApplications = UP.MAX_CHARGES, maxApplications = UP.MAX_CHARGES })
	local glow = MakeTexture(bar, "OVERLAY")
	glow:SetPoint("CENTER")
	glow:SetSize(38, 38)
	glow:SetTexCoord(0.75, 1, 0, 0.25)
	glow:SetBlendMode("ADD")
	glow:SetVertexColor(unpack(color))
	local pulse = glow:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.08)
	fade:SetToAlpha(0.55)
	fade:SetDuration(0.4)
	pulse:Play()
end

local function BindEchoSlots(holder)
	local formatter = C_StringUtil.CreateAbbreviatedNumberFormatter()
	local container = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
	container:SetAllPoints(holder)
	container:SetUnit("player")
	if container.SetEditModePreviewEnabled then
		container:SetEditModePreviewEnabled(false)
	end
	local echoIDs = {}
	for _, seal in ipairs(UP.SEALS) do
		if seal.echo then
			echoIDs[seal.echo] = true
			local color = seal.color.accent
			local bound = false
			container:AddAuraSlot(seal.key, "HELPFUL", {
				candidateFilters = { includeSpellIDs = { [seal.echo] = true } },
				initializeFrame = function(button)
					button:SetSize(22, 24)
					button:SetPoint("CENTER", holder, "CENTER")
					local count = ChargeFont(button)
					count:SetPoint("CENTER")
					count:SetTextColor(unpack(color))
					-- Without an explicit formatter WoW suppresses a single stack.
					button:SetApplicationCount(count, { formatter = formatter })
					bound = true
					if button.SetApplicationBar then
						-- Older builds may support text but not threshold bars.
						pcall(AddMaxStackGlow, button, color)
					end
				end,
			})
			assert(bound, "Could not bind " .. seal.key .. " Echo text.")
		end
	end
	-- Delegate the zero's opacity to WoW. Pass the slot's visibility straight
	-- to the font, never test a restricted boolean in Lua.
	if UP.chargeFont.SetAlphaFromBoolean then
		local ok, slot = pcall(container.AddAuraSlot, container, "anyEcho", "HELPFUL", {
			candidateFilters = { includeSpellIDs = echoIDs },
			initializeFrame = function(button)
				button:SetSize(1, 1)
				button:SetPoint("CENTER", holder, "CENTER")
			end,
		})
		if ok then
			holder.anyEcho = slot
		end
	end
	container:SetEnabled(true)
end

function UP.InitEchoDisplay()
	if UP.echoDisplay or UP.echoError or InCombatLockdown() then
		return
	end
	local holder = CreateFrame("Frame", nil, UP.frame)
	holder:SetSize(22, 24)
	holder:SetPoint("CENTER", UP.frame, "CENTER", CHARGE_X, CHARGE_Y)
	-- Keep WoW's aura slots updating before the first hit, even while
	-- the ordinary out-of-combat number is the one being displayed.
	holder:SetAlpha(0)
	local ok, err = pcall(BindEchoSlots, holder)
	if ok then
		UP.echoDisplay = holder
	else
		holder:Hide()
		UP.echoError = "Native Echo display unavailable: " .. tostring(err)
	end
end

local function SetZeroOpacity(font, slot)
	font:SetAlphaFromBoolean(slot:IsShown(), 0, 1)
end

function UP.SetNativeEchoMode(active)
	local holder = UP.echoDisplay
	if not holder then
		return
	end
	local font = UP.chargeFont
	if nativeActive ~= active then
		nativeActive = active
		holder:SetAlpha(active and 1 or 0)
		if active then
			font:SetText("0")
			font:SetTextColor(unpack(UP.NEUTRAL_COLOR))
		end
		font:SetShown(not active or holder.anyEcho ~= nil)
	end

	-- Only the zero's opacity changes between stacks, not its text or layout.
	if active and holder.anyEcho and not pcall(SetZeroOpacity, font, holder.anyEcho) then
		holder.anyEcho = nil
		font:Hide()
	end
end

function UP.InitDisplay()
	if UP.frame then
		return
	end

	local frame = CreateFrame("Frame", "UnsealedPaladinFrame", UIParent)
	frame:SetSize(60, 252)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:Hide()

	track = MakeTexture(frame, "BACKGROUND")
	track:SetPoint("CENTER")
	track:SetTexCoord(0, 0.25, 0, 1)

	fill = MakeTexture(frame, "BORDER")
	highlight = MakeTexture(frame, "ARTWORK")
	for _, strip in ipairs({ fill, highlight }) do
		strip:SetPoint("BOTTOM", frame, "CENTER", 0, -HALF_ARC)
		strip:Hide()
	end

	spark = MakeTexture(frame, "OVERLAY")
	spark:SetSize(26, 26)
	spark:SetTexCoord(0.75, 1, 0, 0.25)
	spark:SetBlendMode("ADD")
	spark:Hide()

	-- Both glow layers follow Judgement, independently of the draining fill.
	glowFrame = CreateFrame("Frame", nil, frame)
	glowFrame:SetAllPoints(frame)
	glowFrame:SetAlpha(0)
	halo = MakeTexture(glowFrame, "ARTWORK")
	halo:SetPoint("CENTER")
	halo:SetTexCoord(0.75, 1, 132 / 512, 316 / 512)
	rim = MakeTexture(glowFrame, "OVERLAY")
	rim:SetPoint("CENTER")
	rim:SetTexCoord(0.75, 1, 320 / 512, 504 / 512)

	local charge = ChargeFont(frame)
	charge:SetPoint("CENTER", frame, "CENTER", CHARGE_X, CHARGE_Y)
	charge:SetText("0")
	charge:SetTextColor(unpack(UP.NEUTRAL_COLOR))

	frame:SetScript("OnDragStart", function(self)
		if UP.db and UP.db.locked then
			return
		end
		self:StartMoving()
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		UP.SavePosition()
	end)
	frame:SetScript("OnUpdate", function()
		if UP.VisualTick then
			UP.VisualTick()
		end
	end)

	UP.frame = frame
	UP.chargeFont = charge
	UP.SetLocked(UP.db and UP.db.locked)
	UP.ApplyLayout()
end

function UP.ApplyLayout()
	local frame = UP.frame
	if not frame or not UP.db then
		return
	end
	local scale = UP.db.scale or 1
	if scale < 0.5 or scale > 3 then
		scale = 1
		UP.db.scale = scale
	end
	frame:SetScale(scale)
	frame:ClearAllPoints()
	frame:SetPoint(UP.db.point or "CENTER", UIParent, UP.db.relativePoint or "CENTER", UP.db.x or 0, UP.db.y or -40)
end

function UP.SavePosition()
	local frame = UP.frame
	if not frame or not UP.db then
		return
	end
	local ok, point, _, relativePoint, x, y = pcall(frame.GetPoint, frame, 1)
	if ok and point and not UP.ValueIsSecret(x) and not UP.ValueIsSecret(y) then
		UP.db.point = point
		UP.db.relativePoint = relativePoint
		UP.db.x = x
		UP.db.y = y
	end
end

function UP.SetLocked(locked)
	if UP.db then
		UP.db.locked = locked and true or false
	end
	local frame = UP.frame
	if not frame then
		return
	end
	frame:EnableMouse(not (UP.db and UP.db.locked))
end

function UP.SetJudgementGlow(ready)
	-- Let WoW evaluate the cooldown flag even when it's restricted in combat.
	if glowFrame.SetAlphaFromBoolean then
		glowFrame:SetAlphaFromBoolean(ready)
	else
		glowFrame:SetAlpha(not UP.ValueIsSecret(ready) and ready and 1 or 0)
	end
end

function UP.SetSealAppearance(color, fraction)
	fraction = color and math.max(0, math.min(1, fraction or 0)) or 0
	if color ~= lastColor or lastFraction == nil then
		local base = color or UP.EMPTY_COLOR
		local accent = base.accent or base
		track:SetVertexColor(accent[1], accent[2], accent[3], color and 1 or 0.72)
		fill:SetVertexColor(base[1], base[2], base[3])
		highlight:SetVertexColor(accent[1], accent[2], accent[3])
		spark:SetVertexColor(accent[1], accent[2], accent[3])
		halo:SetVertexColor(base[1], base[2], base[3])
		rim:SetVertexColor(accent[1], accent[2], accent[3])
		lastColor = color
	end

	if fraction ~= lastFraction then
		if not lastFraction or (fraction > 0) ~= (lastFraction > 0) then
			fill:SetShown(fraction > 0)
			highlight:SetShown(fraction > 0)
			spark:SetShown(fraction > 0)
		end
		lastFraction = fraction
		if fraction > 0 then
			-- Crop from the top without stretching the curve. Keep the glint
			-- on the same center line used to draw the track in build_crescent.py.
			local height = 2 * HALF_ARC * fraction
			local top = BOTTOM_UV - height / HEIGHT
			fill:SetHeight(height)
			highlight:SetHeight(height)
			fill:SetTexCoord(0.25, 0.5, top, BOTTOM_UV)
			highlight:SetTexCoord(0.5, 0.75, top, BOTTOM_UV)
			local t = 2 * fraction - 1
			spark:SetPoint("CENTER", UP.frame, "CENTER", 20 * t * t - 10, HALF_ARC * t)
		end
	end
	if fraction > 0 then
		local pulse = math.sin(GetTime() * 2.6)
		highlight:SetAlpha(0.92 + 0.08 * pulse)
		spark:SetAlpha(0.80 + 0.16 * pulse)
		local glowPulse = math.sin(GetTime() * 4.5)
		halo:SetAlpha(0.85 + 0.15 * glowPulse)
		rim:SetAlpha(0.92 + 0.08 * glowPulse)
	end
end

function UP.SetChargeAppearance(count, color, keepText)
	local font = UP.chargeFont
	if not font then
		return
	end
	if not keepText then
		font:SetText(count and tostring(count) or "?")
	end
	local tint = color
	if not keepText and (count or 0) <= 0 then
		tint = nil
	end
	local ink = tint and (tint.accent or tint) or UP.NEUTRAL_COLOR
	font:SetTextColor(ink[1], ink[2], ink[3], 1)
	if count == 3 and not keepText then
		local pulse = 0.84 + 0.16 * math.sin(GetTime() * 8)
		font:SetAlpha(pulse)
	else
		font:SetAlpha(1)
	end
end

function UP.ShowDisplay(show)
	if not UP.frame then
		return
	end
	if show then
		UP.frame:Show()
	else
		UP.frame:Hide()
	end
end
