-- Lua 5.1: verify that the status snapshot is selected after chat releases focus.
local nextFrame, dialog, box
local chat = {}
local function noop() end
local widget = {}
function widget:SetScript(name, callback) self[name] = callback end
function widget:SetText(text) self.text = text end
function widget:Show() self.shown = true end
function widget:IsShown() return self.shown end
function widget:Hide() self.shown = false; self:OnHide() end
function widget:SetFocus() self.focused = true end
function widget:ClearFocus() self.focused = false end
function widget:HighlightText() assert(self.focused); self.selection = self.text end
function CreateFrame(kind, _, parent, template)
	local frame = setmetatable({}, { __index = function(_, key) return widget[key] or noop end })
	if template == "BasicFrameTemplateWithInset" then dialog = frame end
	if kind == "EditBox" then assert(parent == dialog); box = frame end
	return frame
end
widget.CreateFontString = CreateFrame
C_Timer = { After = function(delay, callback) assert(delay == 0); nextFrame = callback end }
SlashCmdList = {}
function GetTime() return 10 end
function InCombatLockdown() return true end
function strtrim(text) return text end
function CopyToClipboard() error("protected API called") end
local log = print
function print(text) chat[#chat + 1] = text:match("|r: (.*)") end

local up = { db = {}, frame = {} }
assert(loadfile("Seals.lua"))("UnsealedPaladin", up)
assert(loadfile("Tracker.lua"))("UnsealedPaladin", up)
up.state.seal = { name = "Seal of Command", expires = 32, source = "cast" }
up.state.access = "combat-timer"
up.state.charges = { mode = "native" }
SlashCmdList.UNSEALEDPALADIN("status")
assert(dialog:IsShown() and #chat == 5 and chat[3] == "Judgement: cooldown API unavailable.")
nextFrame()
assert(box.selection == table.concat(chat, "\n") and box.selection:find("22.0s", 1, true))
box:OnEscapePressed()
assert(not box.focused and not dialog:IsShown())

local firstBox = box
up.test = { seal = up.state.seal, expires = 15, charges = 3 }
up.Status()
nextFrame()
assert(box == firstBox and box.selection == chat[6] and box.selection:match("Test preview"))
box:OnEnterPressed()
up.Status()
dialog:Hide()
nextFrame()
assert(not box.focused, "closed dialog should not reclaim focus")
up.test = nil
C_Spell = { GetSpellCooldown = function() return { duration = 0 } end }
up.Status()
assert(box.text:match("Judgement: ready%."))
C_Spell.GetSpellCooldown = function() return { duration = 10 } end
up.Status()
assert(box.text:match("Judgement: on cooldown%."))
log("Status selection and focus passed")
