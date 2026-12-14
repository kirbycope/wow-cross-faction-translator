-- Just enough of the WoW client API for Cross-Faction Translator to load, hear chat and answer slash commands
-- outside the game. It checks the addon's own logic and wiring, not Blizzard's chat frames.

local M = {}

function M.install(opts)
	opts = opts or {}
	local state = {
		printed = {},
		filters = {},
		frames = {},
		languages = opts.languages or { { "Orcish", 1 } }, -- a Horde character by default
		player = opts.player or "Kirbycope",
		target = nil,
		zone = opts.zone or "The Barrens",
		subzone = opts.subzone or "The Crossroads",
		interface = opts.interface or 16001,
	}

	DEFAULT_CHAT_FRAME = {
		AddMessage = function(_, msg) state.printed[#state.printed + 1] = msg end,
	}

	-- Regions keep what was set on them in plain fields, so tests can read it back.
	local function region(parent)
		local r = { parent = parent, shown = true, points = {} }
		function r:SetSize(w, h) self.width, self.height = w, h end
		function r:GetWidth() return self.width end
		function r:GetHeight() return self.height end
		function r:SetPoint(point, rel, relPoint, x, y)
			if type(rel) == "number" then rel, relPoint, x, y = nil, nil, rel, relPoint end
			self.points[#self.points + 1] = { point, rel, relPoint, x or 0, y or 0 }
		end
		function r:ClearAllPoints() self.points = {} end
		function r:Show() self.shown = true end
		function r:Hide() self.shown = false end
		function r:IsShown() return self.shown end
		return r
	end

	function CreateFrame(frameType, name, parent)
		local f = region(parent)
		f.frameType, f.events, f.scripts, f.textures = frameType, {}, {}, {}
		function f:RegisterEvent(e) self.events[e] = true end
		function f:UnregisterEvent(e) self.events[e] = nil end
		function f:SetScript(event, fn) self.scripts[event] = fn end
		function f:GetScript(event) return self.scripts[event] end
		function f:SetFrameStrata(s) self.strata = s end
		function f:SetFrameLevel(l) self.level = l end
		function f:RegisterForClicks(...) self.clicks = { ... } end
		function f:RegisterForDrag(...) self.drag = { ... } end
		function f:SetHighlightTexture(t) self.highlight = t end
		function f:CreateTexture(_, layer)
			local t = region(self)
			t.layer = layer
			function t:SetTexture(path) self.texture = path end
			function t:SetDesaturated(d) self.desaturated = d end
			self.textures[#self.textures + 1] = t
			return t
		end
		if name then _G[name] = f end
		state.frames[#state.frames + 1] = f
		return f
	end

	-- A 140 pixel round minimap centred at (1000, 700), and a cursor the tests move.
	Minimap = CreateFrame("Frame", "Minimap")
	Minimap:SetSize(140, 140)
	function Minimap:GetCenter() return 1000, 700 end
	function Minimap:GetEffectiveScale() return 1 end
	state.cursor = { 1000, 700 }
	function GetCursorPosition() return state.cursor[1], state.cursor[2] end
	GetMinimapShape = nil

	GameTooltip = { lines = {} }
	function GameTooltip:SetOwner(owner) self.owner, self.lines = owner, {} end
	function GameTooltip:AddLine(text) self.lines[#self.lines + 1] = text end
	function GameTooltip:Show() self.shown = true end
	function GameTooltip:Hide() self.shown, self.owner = false, nil end
	function GameTooltip:IsOwned(f) return self.owner == f end

	-- The parts of the Settings API the options page uses, recording what was registered.
	state.settings = { categories = {}, checkboxes = {}, opened = nil }
	Settings = { VarType = { Boolean = "boolean", String = "string", Number = "number" } }
	function Settings.RegisterVerticalLayoutCategory(catName)
		local cat = { name = catName, id = #state.settings.categories + 1 }
		function cat:GetID() return self.id end
		return cat, {}
	end
	function Settings.RegisterProxySetting(cat, variable, varType, settingName, default, get, set)
		local s = { category = cat, variable = variable, varType = varType, name = settingName, default = default }
		function s:GetValue() return get() end
		function s:SetValue(v) set(v) end
		return s
	end
	function Settings.CreateCheckbox(cat, setting, tooltip)
		state.settings.checkboxes[#state.settings.checkboxes + 1] = { category = cat, setting = setting, tooltip = tooltip }
	end
	function Settings.RegisterAddOnCategory(cat)
		state.settings.categories[#state.settings.categories + 1] = cat
	end
	function Settings.OpenToCategory(id) state.settings.opened = id end

	function ChatFrame_AddMessageEventFilter(event, fn)
		state.filters[event] = state.filters[event] or {}
		table.insert(state.filters[event], fn)
	end

	function GetBuildInfo() return "1.60.1", "71346", "Dec 1 2026", state.interface end
	function GetNumLanguages() return #state.languages end
	function GetLanguageByIndex(i) return state.languages[i][1], state.languages[i][2] end
	function UnitName(unit)
		if unit == "player" then return state.player end
		if unit == "target" then return state.target end
		return nil
	end
	function GetRealZoneText() return state.zone end
	function GetSubZoneText() return state.subzone end
	function Ambiguate(name) return (name:gsub("%-.*$", "")) end

	SlashCmdList = {}
	CrossFactionTranslatorMinimapButton = nil
	CrossFactionTranslatorDB = opts.saved

	-- Fires an event at every frame registered for it.
	function state.fire(event, ...)
		for _, f in ipairs(state.frames) do
			if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
		end
	end

	-- Runs the chat filters for a /say line the way a chat frame does. Returns what the frame
	-- would show: the message after every filter.
	local lineCounter = 0
	function state.say(msg, author, languageName, languageID, lineID)
		if not lineID then
			lineCounter = lineCounter + 1
			lineID = lineCounter
		end
		local args = { msg, author, languageName, "", "", "", 0, 0, "", languageID or 0, lineID, "Player-1-0001" }
		for _, fn in ipairs(state.filters.CHAT_MSG_SAY or {}) do
			local res = { fn(nil, "CHAT_MSG_SAY", unpack(args)) }
			if res[1] then return nil end
			if res[2] then
				for i = 2, #res do args[i - 1] = res[i] end
			end
		end
		return args[1], args
	end

	function state.lastPrinted()
		return state.printed[#state.printed]
	end

	return state
end

return M
