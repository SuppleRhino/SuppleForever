-- Minimal fake WoW client for exercising UI.lua under plain Lua 5.1.
-- Only the APIs that UI.lua calls are modelled, and each one follows the
-- behaviour confirmed in docs/api-findings.md. Anything missing is meant to
-- fail loudly so the tests surface real client mismatches instead of hiding them.

local Fake = {}

-- Art geometry from the 1.60.1 UI source mirror. Tests use these to assert
-- visible gaps and baked glyphs instead of copying offsets from UI.lua.
Fake.TEMPLATE_ART = {
	InputBoxLeftSpill = 5,   -- InputBoxVisualTemplate: Left 8x20 at LEFT x=-5
	InputBoxRightSpill = 0,  -- InputBoxVisualTemplate: Right 8x20 at RIGHT x=0
}
Fake.BakedGlyph = {
	UIPanelHideButtonNoScripts = "-", -- RedButton-MiniCondense
	UIPanelCloseButtonNoScripts = "x", -- RedButton-Exit
	UIPanelButtonTemplate = nil,       -- plain red button, text only
}

local methods = {}
local WidgetMT = { __index = methods }

local KNOWN_EVENTS = {
	ADDON_LOADED = true,
	PLAYER_LOGIN = true,
	PLAYER_ENTERING_WORLD = true,
	TRADE_SKILL_SHOW = true,
	TRADE_SKILL_CLOSE = true,
	TRADE_SKILL_LIST_UPDATE = true,
	TRADE_SKILL_NAME_UPDATE = true,
	TRADE_SKILL_DATA_SOURCE_CHANGED = true,
	NEW_RECIPE_LEARNED = true,
	PLAYER_MONEY = true,
	GET_ITEM_INFO_RECEIVED = true,
	BANKFRAME_OPENED = true,
	AUCTION_HOUSE_SHOW = true,
	AUCTION_HOUSE_CLOSED = true,
	AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = true,
	ITEM_COUNT_CHANGED = true,
	ITEM_DATA_LOAD_RESULT = true,
	BAG_UPDATE_DELAYED = true,
	BAG_UPDATE = true,
	BAG_OPEN = true,
	MERCHANT_SHOW = true,
	MERCHANT_CLOSED = true,
	PLAYER_REGEN_ENABLED = true,
	PLAYERBANKSLOTS_CHANGED = true,
	BANK_TABS_CHANGED = true,
	TRAIT_CONFIG_UPDATED = true,
	TRAIT_TREE_CHANGED = true,
	PLAYER_TALENT_UPDATE = true,
	ACTIVE_TALENT_GROUP_CHANGED = true,
	PLAYER_SPECIALIZATION_CHANGED = true,
	PLAYER_LEVEL_UP = true,
	NAME_PLATE_UNIT_ADDED = true,
	NAME_PLATE_UNIT_REMOVED = true,
	UNIT_NAME_UPDATE = true,
	QUEST_ACCEPTED = true,
	QUEST_LOG_UPDATE = true,
	QUEST_REMOVED = true,
	QUEST_TURNED_IN = true,
	QUEST_OBJECTIVES_CHANGED = true,
}

local FRAME_KINDS = {
	Frame = true,
	Button = true,
	CheckButton = true,
	EditBox = true,
	ScrollFrame = true,
	Slider = true,
}

--------------------------------------------------------------------------------
-- Print capture (UI.lua prints on login and on failed adds)
--------------------------------------------------------------------------------

local function WithPrintCapture(world, fn)
	local saved = _G.print
	_G.print = function(...)
		local parts = {}
		for index = 1, select("#", ...) do
			parts[#parts + 1] = tostring((select(index, ...)))
		end
		world.prints[#world.prints + 1] = table.concat(parts, " ")
	end
	local ok, err = pcall(fn)
	_G.print = saved
	if not ok then
		error(err, 0)
	end
end

Fake.WithPrintCapture = WithPrintCapture

local function NewWidget(world, kind, name, parent, template)
	local widget = setmetatable({
		_world = world,
		_kind = kind,
		_name = name,
		_parent = parent,
		_template = template,
		_shown = true,
		_enabled = true,
		_mouseEnabled = true,
		_alpha = 1,
		_points = {},
		_pointsById = {},
		_scripts = {},
		_hooks = {},
		_events = {},
		_text = "",
		_checked = false,
		_focus = false,
		_texture = nil,
		_atlas = nil,
		_colorTexture = nil,
		_vertexColor = { 1, 1, 1, 1 },
		_textColor = { 1, 1, 1, 1 },
		_width = nil,
		_height = nil,
		_children = {},
	}, WidgetMT)

	if name then
		widget._name = name
		_G[name] = widget
	end
	if FRAME_KINDS[kind] then
		world.frames[#world.frames + 1] = widget
	end
	if parent and parent._children then
		parent._children[#parent._children + 1] = widget
	end

	if template == "BasicFrameTemplateWithInset" then
		widget.TitleText = NewWidget(world, "FontString", nil, widget)
		widget.InsetBg = NewWidget(world, "Texture", nil, widget)
		local close = NewWidget(world, "Button", nil, widget, "UIPanelCloseButtonNoScripts")
		close._scripts.OnClick = function(self)
			self._parent:Hide()
		end
		close:SetPoint("TOPRIGHT", widget, "TOPRIGHT", -4, -4)
		widget.CloseButton = close
	elseif template == "UIPanelButtonTemplate" then
		widget.Text = NewWidget(world, "FontString", nil, widget)
	elseif template == "UIPanelScrollFrameTemplate" then
		local bar = NewWidget(world, "Slider", nil, widget)
		bar._value = 0
		bar._min = 0
		bar._max = 0
		widget.ScrollBar = bar
		widget._scrollChild = nil
	elseif template == "CheckboxWithLabelTemplate" then
		widget.Text = NewWidget(world, "FontString", nil, widget)
		-- Template size, CheckButtonTemplates.xml.
		widget:SetSize(30, 29)
	elseif template == "PanelResizeButtonTemplate" then
		-- Mirrors PanelResizeButtonMixin (SharedUIPanelTemplates.lua).
		widget._scripts.OnMouseDown = function(self)
			if not self:IsEnabled() then
				return
			end
			self.isActive = true
			local target = self.target
			if not target then
				return
			end
			target:StartSizing("BOTTOMRIGHT", true)
		end
		widget._scripts.OnMouseUp = function(self)
			self.isActive = false
			local target = self.target
			if not target then
				return
			end
			target:StopMovingOrSizing()
			if self.resizeStoppedCallback ~= nil then
				self.resizeStoppedCallback(target)
			end
		end
		widget.Init = function(self, target, minWidth, minHeight, maxWidth, maxHeight)
			self.target = target
			self.minWidth = minWidth
			self.minHeight = minHeight
			self.maxWidth = maxWidth
			self.maxHeight = maxHeight
			local originalTargetOnSizeChanged = target:GetScript("OnSizeChanged") or function() end
			target:SetScript("OnSizeChanged", function(targetFrame, width, height)
				originalTargetOnSizeChanged(targetFrame, width, height)
				if not self.isActive then
					return
				end
				local newWidth = width
				if width < self.minWidth then
					newWidth = self.minWidth
					targetFrame:SetWidth(newWidth)
				elseif self.maxWidth and width > self.maxWidth then
					newWidth = self.maxWidth
					targetFrame:SetWidth(newWidth)
				end
				local newHeight = height
				if height < self.minHeight then
					newHeight = self.minHeight
					targetFrame:SetHeight(newHeight)
				elseif self.maxHeight and height > self.maxHeight then
					newHeight = self.maxHeight
					targetFrame:SetHeight(newHeight)
				end
				if self.resizeCallback then
					self.resizeCallback(self, newWidth, newHeight, self.isActive)
				end
			end)
		end
	end

	return widget
end

--------------------------------------------------------------------------------
-- Widget methods
--------------------------------------------------------------------------------

function methods:GetName()
	return self._name
end

function methods:GetFontString()
	return self.Text
end

function methods:GetParent()
	return self._parent
end

function methods:SetParent(parent)
	self._parent = parent
end

function methods:Show()
	if self._shown then
		return
	end
	self._shown = true
	self:_invoke("OnShow", self)
end

function methods:Hide()
	if not self._shown then
		return
	end
	self._shown = false
	self:_invoke("OnHide", self)
end

function methods:SetShown(shown)
	if shown then
		self:Show()
	else
		self:Hide()
	end
end

function methods:IsShown()
	return self._shown
end

function methods:SetEnabled(enabled)
	enabled = enabled and true or false
	if self._enabled == enabled then
		return
	end
	self._enabled = enabled
	if enabled then
		self:_invoke("OnEnable", self)
	else
		self:_invoke("OnDisable", self)
	end
end

function methods:IsEnabled()
	return self._enabled
end

function methods:Enable()
	self:SetEnabled(true)
end

function methods:Disable()
	self:SetEnabled(false)
end

function methods:EnableMouse(enabled)
	self._mouseEnabled = enabled and true or false
end

function methods:EnableMouseWheel(enabled)
	self._mouseWheelEnabled = enabled and true or false
end

function methods:IsMouseEnabled()
	return self._mouseEnabled
end

function methods:SetAlpha(alpha)
	self._alpha = alpha
end

function methods:SetScale(scale)
	self._scale = scale
end

function methods:GetScale()
	return self._scale or 1
end

function methods:GetAlpha()
	return self._alpha
end

function methods:SetScript(name, fn)
	self._scripts[name] = fn
end

function methods:SetAttribute(name, value)
	self._attributes = self._attributes or {}
	self._attributes[name] = value
end

function methods:IsMouseOver()
	return self._mouseOver ~= false
end

function methods:EnumerateItems()
	return ipairs(self.Items or {})
end

function methods:GetScript(name)
	return self._scripts[name]
end

function methods:HookScript(name, fn)
	local list = self._hooks[name]
	if not list then
		list = {}
		self._hooks[name] = list
	end
	list[#list + 1] = fn
end

function methods:_invoke(name, ...)
	local base = self._scripts[name]
	if base then
		base(...)
	end
	local hooks = self._hooks[name]
	if hooks then
		for index = 1, #hooks do
			hooks[index](...)
		end
	end
end

function methods:SetPoint(point, a, b, c, d)
	local relativeTo, relativePoint, x, y
	if type(a) == "number" then
		relativeTo, relativePoint, x, y = self._parent, point, a, b or 0
	elseif a == nil then
		relativeTo, relativePoint, x, y = self._parent, point, 0, 0
	else
		relativeTo, relativePoint, x, y = a, b or point, c or 0, d or 0
	end
	local record = {
		point = point,
		relativeTo = relativeTo,
		relativePoint = relativePoint,
		x = x,
		y = y,
	}
	for index, existing in ipairs(self._points) do
		if existing.point == point then
			self._points[index] = record
			self._pointsById[point] = record
			return
		end
	end
	self._points[#self._points + 1] = record
	self._pointsById[point] = record
end

function methods:SetAllPoints()
	-- Only used on textures/font strings, which do not drive layout maths.
end

function methods:ClearAllPoints()
	self._points = {}
	self._pointsById = {}
end

function methods:GetPoint(index)
	local record = self._points[index or 1]
	if not record then
		return nil
	end
	return record.point, record.relativeTo, record.relativePoint, record.x, record.y
end

function methods:_resolveWidth()
	if self._width then
		return self._width
	end
	local tl, tr = self._pointsById.TOPLEFT, self._pointsById.TOPRIGHT
	if tl and tr and tl.relativeTo == tr.relativeTo and tl.relativeTo then
		return tl.relativeTo:GetWidth() + tr.x - tl.x
	end
	local left, right = self._pointsById.LEFT, self._pointsById.RIGHT
	if left and right and left.relativeTo == right.relativeTo and left.relativeTo then
		return left.relativeTo:GetWidth() + right.x - left.x
	end
	local bl, br = self._pointsById.BOTTOMLEFT, self._pointsById.BOTTOMRIGHT
	if bl and br and bl.relativeTo == br.relativeTo and bl.relativeTo then
		return bl.relativeTo:GetWidth() + br.x - bl.x
	end
	local tl2, br2 = self._pointsById.TOPLEFT, self._pointsById.BOTTOMRIGHT
	if tl2 and br2 and tl2.relativeTo == br2.relativeTo and tl2.relativeTo then
		return tl2.relativeTo:GetWidth() + br2.x - tl2.x
	end
	return 0
end

function methods:_resolveHeight()
	if self._height then
		return self._height
	end
	local tl, bl = self._pointsById.TOPLEFT, self._pointsById.BOTTOMLEFT
	if tl and bl and tl.relativeTo == bl.relativeTo and tl.relativeTo then
		return tl.relativeTo:GetHeight() + tl.y - bl.y
	end
	local tr, br = self._pointsById.TOPRIGHT, self._pointsById.BOTTOMRIGHT
	if tr and br and tr.relativeTo == br.relativeTo and tr.relativeTo then
		return tr.relativeTo:GetHeight() + tr.y - br.y
	end
	local tl2, br2 = self._pointsById.TOPLEFT, self._pointsById.BOTTOMRIGHT
	if tl2 and br2 and tl2.relativeTo == br2.relativeTo and tl2.relativeTo then
		return tl2.relativeTo:GetHeight() + tl2.y - br2.y
	end
	return 0
end

function methods:GetWidth()
	return self:_resolveWidth()
end

function methods:GetHeight()
	return self:_resolveHeight()
end

function methods:SetWidth(width)
	if type(width) ~= "number" then
		error("Usage: Region:SetWidth(width)", 2)
	end
	self._width = width
end

function methods:SetHeight(height)
	self._height = height
end

function methods:SetSize(width, height)
	self._width = width
	self._height = height
	self:_invoke("OnSizeChanged", self, width, height)
	self:_propagateSize()
end

-- Real WoW fires OnSizeChanged on anchored children when the parent resizes.
function methods:_propagateSize()
	for _, child in ipairs(self._children) do
		if child._width == nil or child._height == nil then
			child:_invoke("OnSizeChanged", child, child:GetWidth(), child:GetHeight())
			child:_propagateSize()
		end
	end
end

function methods:CreateTexture(name, layer)
	return NewWidget(self._world, "Texture", name, self)
end

function methods:CreateMaskTexture(name)
	return NewWidget(self._world, "MaskTexture", name, self)
end

function methods:CreateLine(name, layer, sublayer)
	return NewWidget(self._world, "Line", name, self)
end

function methods:SetThickness(thickness)
	self._thickness = thickness
end

function methods:SetStartPoint(point, relativeTo, x, y)
	self._startPoint = { point, relativeTo, x, y }
end

function methods:SetEndPoint(point, relativeTo, x, y)
	self._endPoint = { point, relativeTo, x, y }
end

function methods:CreateFontString(name, layer, template)
	local fontString = NewWidget(self._world, "FontString", name, self, template)
	fontString._font = template or "GameFontNormal"
	return fontString
end

function methods:GetText()
	return self._text
end

function methods:SetText(text)
	if text == nil then
		self._text = ""
	else
		self._text = tostring(text)
	end
	-- Real EditBox fires OnTextChanged on programmatic SetText with
	-- userInput=false; scripts that react to typing must handle both.
	self:_invoke("OnTextChanged", self, self._text, false)
end

function methods:SetTextColor(r, g, b, a)
	self._textColor = { r, g, b, a or 1 }
end

function methods:GetTextColor()
	local color = self._textColor
	return { color[1], color[2], color[3], color[4] }
end

function methods:SetShadowColor(r, g, b, a)
	self._shadowColor = { r, g, b, a or 1 }
end

function methods:SetShadowOffset(x, y)
	self._shadowOffset = { x, y }
end

function methods:SetJustifyH(justify)
	self._justifyH = justify
end

function methods:SetWordWrap(wrap)
	self._wordWrap = wrap
end

function methods:SetFontObject(font)
	self._font = font
end

function methods:SetFont(font, size, flags)
	self._font = font
end

function methods:SetTextInsets(left, right, top, bottom)
	self._textInsets = { left, right, top, bottom }
end

function methods:SetAutoFocus(autoFocus)
	self._autoFocus = autoFocus
end

function methods:SetNumeric(numeric)
	self._numeric = numeric
end

function methods:SetMaxLetters(maxLetters)
	self._maxLetters = maxLetters
end

function methods:SetFocus()
	if self._focus then
		return
	end
	self._focus = true
	self:_invoke("OnEditFocusGained", self)
end

function methods:ClearFocus()
	if not self._focus then
		return
	end
	self._focus = false
	self:_invoke("OnEditFocusLost", self)
end

function methods:HasFocus()
	return self._focus
end

function methods:HighlightText()
	self._highlighted = (self._highlighted or 0) + 1
end

function methods:SetTexture(texture)
	self._texture = texture
	self._atlas = nil
	self._colorTexture = nil
end

function methods:GetTexture()
	return self._texture
end

function methods:SetAtlas(atlas, useAtlasSize)
	self._atlas = atlas
	self._texture = nil
	self._colorTexture = nil
end

function methods:SetColorTexture(r, g, b, a)
	self._colorTexture = { r, g, b, a or 1 }
end

function methods:SetDesaturated(desaturated)
	self._desaturated = desaturated and true or false
end

function methods:SetBlendMode(mode)
	self._blendMode = mode
end

function methods:SetRotation(angle)
	self._rotation = angle
end

function methods:_getBlendMode()
	return self._blendMode
end

function methods:AddMaskTexture(mask)
	self._maskTextures = self._maskTextures or {}
	self._maskTextures[#self._maskTextures + 1] = mask
end

function methods:SetVertexColor(r, g, b, a)
	self._vertexColor = { r, g, b, a or 1 }
end

function methods:SetTexCoord(left, right, top, bottom)
	self._texCoord = { left, right, top, bottom }
end

function methods:SetHorizTile(tile)
	self._horizTile = tile
end

function methods:SetNormalAtlas(atlas)
	self._normalAtlas = atlas
end

function methods:SetPushedAtlas(atlas)
	self._pushedAtlas = atlas
end

function methods:SetDisabledAtlas(atlas)
	self._disabledAtlas = atlas
end

function methods:SetHighlightAtlas(atlas)
	self._highlightAtlas = atlas
end

function methods:SetChecked(checked)
	self._checked = checked and true or false
end

function methods:GetChecked()
	return self._checked
end

function methods:GetObjectType()
	return self._kind
end

function methods:Click(mouseButton)
	if not self._enabled then
		return
	end
	if self._kind == "CheckButton" then
		self._checked = not self._checked
	end
	local world = self._world
	WithPrintCapture(world, function()
		self:_invoke("OnClick", self, mouseButton or "LeftButton", false)
	end)
end

function methods:RegisterEvent(event)
	if not KNOWN_EVENTS[event] then
		self._world.invalidEvents[#self._world.invalidEvents + 1] = tostring(event)
		error("Attempt to register unknown event \"" .. tostring(event) .. "\"")
	end
	self._events[event] = true
end

function methods:UnregisterEvent(event)
	self._events[event] = nil
end

function methods:RegisterForDrag(...)
	self._dragButtons = { ... }
end

function methods:RegisterForClicks(...)
	self._clickButtons = { ... }
end

function methods:SetMovable(movable)
	self._movable = movable and true or false
end

function methods:IsMovable()
	return self._movable == true
end

function methods:SetClampedToScreen(clamped)
	self._clamped = clamped
end

function methods:SetToplevel(toplevel)
	self._toplevel = toplevel and true or false
end

function methods:SetResizable(resizable)
	self._resizable = resizable and true or false
end

function methods:IsResizable()
	return self._resizable == true
end

function methods:SetResizeBounds(minWidth, minHeight, maxWidth, maxHeight)
	self._minResizeWidth = minWidth
	self._minResizeHeight = minHeight
	self._maxResizeWidth = maxWidth
	self._maxResizeHeight = maxHeight
end

function methods:StartMoving()
	if not self._movable then
		error("StartMoving called on a frame that is not movable")
	end
	self._moving = true
end

function methods:StartSizing(anchor, alwaysFromMouse)
	if not self._resizable then
		error("StartSizing called on a frame that is not resizable")
	end
	self._sizing = true
end

function methods:StopMovingOrSizing()
	self._moving = false
	self._sizing = false
end

function methods:IsMoving()
	return self._moving == true
end

function methods:SetScrollChild(child)
	self._scrollChild = child
end

function methods:UpdateScrollChildRect()
	self._scrollRectUpdates = (self._scrollRectUpdates or 0) + 1
end

function methods:SetMinMaxValues(low, high)
	self._min = low
	self._max = high
end

function methods:SetValue(value)
	self._value = value
end

function methods:GetValue()
	return self._value
end

function methods:SetObeyStepOnDrag(obey)
	self._obeyStep = obey
end

function methods:SetHitRectInsets(left, right, top, bottom)
	self._hitRectInsets = { left, right, top, bottom }
end

function methods:SetFrameLevel(level)
	self._frameLevel = level
end

function methods:GetFrameLevel()
	return self._frameLevel or 0
end

function methods:SetDrawLayer(layer)
	self._drawLayer = layer
end

function methods:GetStringWidth()
	-- Rough width so wrapping logic in tests stays deterministic.
	return #self._text * 6
end

function methods:GetStringHeight()
	return 14
end

function methods:SetCursor(cursor)
	self._world.cursor = cursor
end

--------------------------------------------------------------------------------
-- World setup
--------------------------------------------------------------------------------

local function NewFrameFactory(world)
	return function(kind, name, parent, template)
		return NewWidget(world, kind, name, parent, template)
	end
end

local function BuildTooltip()
	local tooltip = { shown = false, owner = nil, anchor = nil, itemID = nil, lines = {} }
	function tooltip:SetOwner(owner, anchor)
		self.owner = owner
		self.anchor = anchor
		self.itemID = nil
		self.lines = {}
	end
	function tooltip:AddLine(text, r, g, b)
		self.lines[#self.lines + 1] = { text = text, r = r, g = g, b = b }
	end
	function tooltip:SetItemByID(itemID)
		self.itemID = itemID
		self.lines = {}
		return true
	end
	function tooltip:ClearLines()
		self.lines = {}
	end
	function tooltip:Show()
		self.shown = true
	end
	function tooltip:Hide()
		self.shown = false
	end
	return tooltip
end

-- Creates a fresh fake client and installs its globals. Returns the world table.
function Fake.New(opts)
	opts = opts or {}
	local world = {
		opts = opts,
		frames = {},
		prints = {},
		sounds = {},
		timers = {},
		timersRun = 0,
		invalidEvents = {},
		itemNames = opts.itemNames or {},
		itemIcons = opts.itemIcons or {},
		itemCounts = opts.itemCounts or {},
		itemBankCounts = opts.itemBankCounts or {},
		schematics = opts.schematics or {},
		tradeSkillSchematics = opts.tradeSkillSchematics or {},
		countCalls = {},
		schematicCalls = {},
		tradeSkillSchematicCalls = {},
		nameLookups = 0,
		iconLookups = 0,
		secureHooks = {},
		settingsUI = { categories = {}, subcategories = {}, layouts = {}, settings = {}, checkboxes = {}, registered = {} },
		emotes = {},
		openProfessionCalls = {},
		openTradeSkillCalls = {},
		unitInfo = {},
		questLog = {},
		tooltipUnits = {},
		namePlates = {},
		lastPopup = nil,
		popupsShown = 0,
		triggered = {},
	}
	world.tooltip = BuildTooltip()
	world.UIParent = NewWidget(world, "Frame", "UIParent", nil)
	world.UIParent._width = 1440
	world.UIParent._height = 900

	-- Reset addon-visible globals from any previous world.
	_G.SuppleCrafterFrame = nil
	_G.SuppleCrafterAddButton = nil
	_G.SuppleCrafterDB = nil
	_G.SuppleTalentDB = nil
	_G.SuppleForeverSettings = nil
	_G.SuppleBagsDB = nil
	_G.SuppleTalentPlannerFrame = nil
	_G.SuppleForeverTalentPlanButton = nil
	_G.ProfessionsFrame = nil
	_G.PlayerSpellsFrame = nil
	_G.ClassTalentsFrameMixin = nil
	_G.TalentButtonBaseMixin = nil
	_G.TalentFrameBaseMixin = nil
	_G.C_Traits = nil
	_G.C_ClassTalents = nil
	_G.C_Spell = nil
	_G.C_QuestLog = nil
	_G.C_TooltipInfo = nil
	_G.C_NamePlate = nil
	_G.C_Container = nil
	_G.ItemLocation = nil
	_G.ContainerFrameContainer = nil
	world.ContainerFrameContainer = nil
	_G.ContainerFrameItemButtonMixin = nil
	_G.ContainerFrameCombinedBags = nil
	_G.MerchantFrame = nil
	_G.NUM_CONTAINER_FRAMES = 7
	_G.ClearOverrideBindings = function() end
	_G.SetOverrideBindingClick = function() end
	_G.RegisterStateDriver = function() end
	_G.GetCurrentKeyBoardFocus = function() end
	_G.GetBindingText = function(key) return key or "" end
	_G.GetMoneyString = function(copper)
		return "m" .. tostring(copper)
	end
	_G.GetCursorPosition = function()
		return world.cursorX or 0, world.cursorY or 0
	end
	_G.ReloadUI = function()
		world.reloaded = (world.reloaded or 0) + 1
	end
	_G.DoEmote = function(emote)
		world.emotes[#world.emotes + 1] = emote
	end
	_G.Enum = { TooltipDataLineType = { QuestObjective = 8 } }
	_G.Settings = {
		VarType = { Boolean = 1 },
		Default = { True = true },
		RegisterVerticalLayoutCategory = function(name)
			local category = { name = name, subcategories = {}, settings = {} }
			local layout = {
				category = category,
				initializers = {},
				AddInitializer = function(self, initializer)
					self.initializers[#self.initializers + 1] = initializer
				end,
			}
			category.layout = layout
			world.settingsUI.categories[#world.settingsUI.categories + 1] = category
			world.settingsUI.layouts[#world.settingsUI.layouts + 1] = layout
			return category, layout
		end,
		CreateElementInitializer = function(template, data)
			return { template = template, data = data }
		end,
		RegisterVerticalLayoutSubcategory = function(parent, name)
			local subcategory = { name = name, parent = parent, settings = {} }
			parent.subcategories[#parent.subcategories + 1] = subcategory
			world.settingsUI.subcategories[#world.settingsUI.subcategories + 1] = subcategory
			return subcategory
		end,
		RegisterProxySetting = function(category, variable, varType, label, defaultValue, getValue, setValue)
			local setting = {
				category = category, variable = variable, label = label,
				defaultValue = defaultValue, getValue = getValue, setValue = setValue,
			}
			category.settings[#category.settings + 1] = setting
			world.settingsUI.settings[#world.settingsUI.settings + 1] = setting
			return setting
		end,
		CreateCheckbox = function(category, setting)
			world.settingsUI.checkboxes[#world.settingsUI.checkboxes + 1] = {
				category = category, setting = setting,
			}
		end,
		RegisterAddOnCategory = function(category)
			category.ID = #world.settingsUI.registered + 1
			world.settingsUI.registered[#world.settingsUI.registered + 1] = category
		end,
		OpenToCategory = function(id)
			world.settingsUI.openedCategory = id
		end,
	}
	_G.CreateSettingsListSectionHeaderInitializer = function(name)
		return _G.Settings.CreateElementInitializer("SettingsListSectionHeaderTemplate", { name = name })
	end
	_G.PlayerUtil = nil
	_G.Constants = nil
	_G.UISpecialFrames = {}
	_G.UIParent = world.UIParent
	_G.CreateFrame = NewFrameFactory(world)
	_G.SlashCmdList = {
		SIT = function() world.emotes[#world.emotes + 1] = "SIT" end,
		SLEEP = function() world.emotes[#world.emotes + 1] = "SLEEP" end,
		RELOADUI = function() world.reloaded = (world.reloaded or 0) + 1 end,
	}
	_G.StaticPopupDialogs = {}
	_G.YES = "Yes"
	_G.NO = "No"
	_G.GetMoney = function()
		return world.opts.money or 1000000
	end
	_G.GetTime = function()
		return world.now or os.clock()
	end
	_G.UnitExists = function(unit)
		return type(unit) == "string" and world.unitInfo[unit] ~= nil
	end
	_G.UnitCanAttack = function(a, b)
		local info = world.unitInfo[b]
		return info ~= nil and info.hostile == true
	end
	_G.UnitIsDeadOrGhost = function(unit)
		local info = world.unitInfo[unit]
		return info ~= nil and info.dead == true
	end
	_G.UnitGUID = function(unit)
		local info = world.unitInfo[unit]
		return info and info.guid
	end
	_G.UnitName = function(unit)
		if type(unit) == "string" and unit ~= "player" then
			local info = world.unitInfo[unit]
			return info and info.name or nil
		end
		return world.opts.playerName or "Banshee"
	end
	_G.GetRealmName = function()
		return world.opts.realmName or "Forever"
	end
	_G.time = os.time
	_G.date = os.date
	_G.GetItemInfo = function(itemID)
		return world.itemNames[itemID] or ("Item " .. tostring(itemID))
	end
	_G.GameFontNormal = "GameFontNormal"
	_G.GameFontNormalSmall = "GameFontNormalSmall"
	_G.GameFontHighlight = "GameFontHighlight"
	_G.GameFontHighlightSmall = "GameFontHighlightSmall"
	_G.SOUNDKIT = {
		UI_PROFESSION_TRACK_RECIPE_CHECKBOX = 206497,
		IG_MAINMENU_OPTION_CHECKBOX_ON = 856,
		IG_MAINMENU_OPTION_CHECKBOX_OFF = 857,
		UC_LOOT_CLOSE = 1556,
	}
	_G.GameTooltip = world.tooltip
	_G.GameFontNormalLarge = "GameFontNormalLarge"
	_G.UnitClass = function()
		return "Warrior", "WARRIOR"
	end
	_G.GetMaxLevelForPlayerExpansion = function()
		return world.opts.maxLevel or 60
	end
	_G.Constants = { TraitConsts = { VIEW_TRAIT_CONFIG_ID = -3 } }
	world.talentCalls = {}

	-- Real C_Item getters return nil for unknown items instead of erroring;
	-- these throw options exist to stress the defensive pcall paths in
	-- UI.lua, not to model documented API behaviour.
	_G.C_Item = {
		GetItemNameByID = function(itemID)
			if world.opts.throwItemLookups then
				error("item data unavailable")
			end
			world.nameLookups = world.nameLookups + 1
			return world.itemNames[itemID]
		end,
		GetItemIconByID = function(itemID)
			if world.opts.throwItemLookups then
				error("item data unavailable")
			end
			world.iconLookups = world.iconLookups + 1
			return world.itemIcons[itemID]
		end,
		GetItemCount = function(itemID, includeBank, includeUses, includeReagentBank, includeAccountBank)
			world.countCalls[#world.countCalls + 1] = {
				itemID = itemID,
				includeBank = includeBank,
				includeUses = includeUses,
				includeReagentBank = includeReagentBank,
				includeAccountBank = includeAccountBank,
			}
			if world.opts.throwItemCounts then
				error("inventory unavailable")
			end
			local count = world.itemCounts[itemID] or 0
			-- Bags plus the bank-only pile when the caller asks for the bank.
			if includeBank or includeReagentBank then
				count = count + (world.itemBankCounts[itemID] or 0)
			end
			return count
		end,
	}

	_G.C_Timer = {
		After = function(seconds, callback)
			world.timers[#world.timers + 1] = {
				seconds = seconds,
				callback = callback,
				cancelled = false,
			}
		end,
		NewTimer = function(seconds, callback)
			local entry = { seconds = seconds, callback = callback, cancelled = false }
			function entry:Cancel()
				self.cancelled = true
			end
			world.timers[#world.timers + 1] = entry
			return entry
		end,
		NewTicker = function(seconds, callback)
			local entry = { seconds = seconds, cancelled = false }
			function entry:Cancel()
				self.cancelled = true
			end
			entry.callback = function()
				if entry.cancelled then return end
				callback()
				if not entry.cancelled then
					world.timers[#world.timers + 1] = entry
				end
			end
			world.timers[#world.timers + 1] = entry
			return entry
		end,
	}

	_G.Professions = {
		CanTrackRecipe = function(recipeInfo)
			if world.opts.canTrack == false then
				return false
			end
			if type(world.opts.canTrack) == "function" then
				return world.opts.canTrack(recipeInfo)
			end
			return true
		end,
	}

	local function GetSchematic(lookupTable, calls)
		return function(recipeID, isRecraft)
			calls[#calls + 1] = { recipeID = recipeID, isRecraft = isRecraft }
			if world.opts.schematicError then
				error("schematic lookup failed")
			end
			return lookupTable[recipeID]
		end
	end
	_G.ProfessionsUtil = nil
	if not opts.noProfessionsUtil then
		_G.ProfessionsUtil = {
			GetRecipeSchematic = GetSchematic(world.schematics, world.schematicCalls),
			OpenProfessionFrameToRecipe = function(recipeID)
				world.openProfessionCalls[#world.openProfessionCalls + 1] = recipeID
				if world.opts.openRecipeFails then
					return false
				end
				world.openedRecipeID = recipeID
				if type(_G.ProfessionsFrame) == "table" and _G.ProfessionsFrame.CraftingPage then
					_G.ProfessionsFrame.CraftingPage:SelectRecipe(recipeID)
				end
				return true
			end,
		}
	end
	_G.C_TradeSkillUI = {
		GetRecipeSchematic = GetSchematic(world.tradeSkillSchematics, world.tradeSkillSchematicCalls),
		GetTradeSkillLineForRecipe = function(recipeID)
			if world.opts.unknownRecipe then
				return nil
			end
			return world.opts.tradeSkillLineForRecipe or 197
		end,
		OpenTradeSkill = function(skillLineID)
			world.openTradeSkillCalls[#world.openTradeSkillCalls + 1] = skillLineID
			return not world.opts.openTradeSkillFails
		end,
		GetRecipeInfo = function(recipeID)
			return { recipeID = recipeID }
		end,
	}

	local registry = { callbacks = {} }
	function registry:RegisterCallback(event, callback, target)
		local list = self.callbacks[event]
		if not list then
			list = {}
			self.callbacks[event] = list
		end
		list[#list + 1] = { callback = callback, target = target }
	end
	function registry:UnregisterCallback(event, callback, target)
		local list = self.callbacks[event]
		if not list then
			return
		end
		for index = #list, 1, -1 do
			if list[index].callback == callback and list[index].target == target then
				table.remove(list, index)
			end
		end
	end
	function registry:UnregisterAllEvents()
		self.callbacks = {}
	end
	_G.EventRegistry = registry
	world.eventRegistry = registry

	_G.PlaySound = function(soundID)
		world.sounds[#world.sounds + 1] = soundID
	end

	_G.StaticPopup_Show = function(which, textArg1, textArg2)
		local dialog = _G.StaticPopupDialogs[which]
		world.lastPopup = { which = which, dialog = dialog, arg1 = textArg1, arg2 = textArg2 }
		world.popupsShown = world.popupsShown + 1
		return { which = which }
	end

	_G.hooksecurefunc = function(target, name, hook)
		if type(target) == "string" then
			local hookFn = hook or name
			local original = _G[target]
			if type(original) ~= "function" then
				error("hooksecurefunc: " .. tostring(target) .. " is not a function")
			end
			world.secureHooks[#world.secureHooks + 1] = target
			_G[target] = function(...)
				local a, b, c, d = original(...)
				if type(hookFn) == "function" then
					hookFn(...)
				end
				return a, b, c, d
			end
			return
		end
		local original = target[name]
		if type(original) ~= "function" then
			error("hooksecurefunc: " .. tostring(name) .. " is not a function")
		end
		world.secureHooks[#world.secureHooks + 1] = name
		target[name] = function(...)
			local a, b, c, d = original(...)
			hook(...)
			return a, b, c, d
		end
	end

	return world
end

-- Builds a fake ProfessionsFrame.CraftingPage.SchematicForm and installs it as
-- the global ProfessionsFrame, like Blizzard_Professions does when it loads.
function Fake.InstallProfessions(world, opts)
	opts = opts or {}
	local frame = NewWidget(world, "Frame", "ProfessionsFrame", _G.UIParent)
	local page = {}
	local form = {}
	local checkbox

	if not opts.noCheckbox then
		checkbox = NewWidget(world, "CheckButton", nil, frame, "CheckboxWithLabelTemplate")
		checkbox:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -24, 40)
		checkbox:Hide()
		form.TrackRecipeCheckbox = checkbox
	end
	form.Update = function()
		world.formUpdates = (world.formUpdates or 0) + 1
	end
	form.Refresh = function()
		world.formRefreshes = (world.formRefreshes or 0) + 1
	end
	form.Init = function()
		world.formInits = (world.formInits or 0) + 1
	end
	form.GetRecipeInfo = function(self)
		return self.recipeInfo
	end
	form.recipeInfo = nil

	page.SelectRecipe = function(self, recipeInfo)
		world.lastSelectedRecipe = type(recipeInfo) == "table" and recipeInfo.recipeID or recipeInfo
	end
	page.Refresh = function()
		world.pageRefreshes = (world.pageRefreshes or 0) + 1
	end
	page.SchematicForm = form
	frame.CraftingPage = page
	_G.ProfessionsFrame = frame

	world.professions = {
		frame = frame,
		page = page,
		form = form,
		checkbox = checkbox,
	}
	return world.professions
end

-- Loads Core.lua then UI.lua with the addon name and a fresh namespace.
function Fake.LoadAddon(world, rootDir, loadBridge)
	local root = {}
	world.root = root
	local coreChunk = assert(loadfile(rootDir .. "/Crafter_Core.lua"))
	coreChunk("SuppleForever", root)
	local uiChunk = assert(loadfile(rootDir .. "/Crafter_UI.lua"))
	uiChunk("SuppleForever", root)
	if loadBridge ~= false then
		local bridgeChunk = assert(loadfile(rootDir .. "/Bridge.lua"))
		bridgeChunk("SuppleForever", root)
	end
	world.ns = root.Crafter
	world.UI = root.Crafter.UI
	world.Bridge = root.Bridge
	return root
end

function Fake.FireEvent(world, event, ...)
	local snapshot = {}
	for index = 1, #world.frames do
		snapshot[index] = world.frames[index]
	end
	local args = { ... }
	local argCount = select("#", ...)
	WithPrintCapture(world, function()
		for index = 1, #snapshot do
			local frame = snapshot[index]
			if frame._events[event] then
				local handler = frame._scripts.OnEvent
				if handler then
					handler(frame, event, unpack(args, 1, argCount))
				end
			end
		end
	end)
end

function Fake.TriggerEvent(world, event, ...)
	local list = world.eventRegistry.callbacks[event]
	if not list then
		return
	end
	local args = { ... }
	local argCount = select("#", ...)
	WithPrintCapture(world, function()
		for index = 1, #list do
			local entry = list[index]
			entry.callback(entry.target, event, unpack(args, 1, argCount))
		end
	end)
end

function Fake.RunTimers(world)
	local due = world.timers
	world.timers = {}
	WithPrintCapture(world, function()
		for index = 1, #due do
			local entry = due[index]
			if not entry.cancelled then
				world.timersRun = world.timersRun + 1
				entry.callback()
			end
		end
	end)
end

function Fake.AcceptPopup(world)
	local popup = world.lastPopup
	assert(popup and popup.dialog, "no popup is showing")
	WithPrintCapture(world, function()
		if type(popup.dialog.OnAccept) == "function" then
			popup.dialog.OnAccept()
		end
	end)
	world.lastPopup = nil
end

function Fake.FindFrame(world, predicate)
	for index = 1, #world.frames do
		if predicate(world.frames[index]) then
			return world.frames[index]
		end
	end
	return nil
end

-- Installs a fake C_Traits / C_ClassTalents / C_Spell / PlayerUtil stack that
-- serves the supplied trait fixture for both the view config and the active
-- config. activeRanks holds the ranks learned in game (active config only).
function Fake.InstallTalents(world, fixture)
	fixture = fixture or {}
	local calls = world.talentCalls
	local viewConfigID = fixture.viewConfigID or -3
	local activeConfigID = fixture.activeConfigID or 1
	local treeID = fixture.treeID or 501
	local nodes = fixture.nodes or {}
	local entries = fixture.entries or {}
	local definitions = fixture.definitions or {}
	local conditions = fixture.conditions or {}
	local spells = fixture.spells or {}
	local activeRanks = fixture.activeRanks or {}
	local descriptions = fixture.descriptions or {}
	local groups = fixture.groups or {}
	local groupCurrency = fixture.groupCurrency or {}

	local function Copy(tbl)
		local out = {}
		for key, value in pairs(tbl) do
			out[key] = value
		end
		return out
	end

	local nodeIDs = {}
	for nodeID in pairs(nodes) do
		nodeIDs[#nodeIDs + 1] = nodeID
	end
	table.sort(nodeIDs)

	_G.UnitClass = function()
		if fixture.noClass then
			return nil
		end
		return fixture.className or "Warrior", fixture.classToken or "WARRIOR"
	end
	_G.GetMaxLevelForPlayerExpansion = function()
		return fixture.maxLevel or 60
	end
	_G.Constants = { TraitConsts = { VIEW_TRAIT_CONFIG_ID = fixture.viewConfigID or -3 } }
	_G.PlayerUtil = {
		GetCurrentSpecID = function()
			if fixture.specID == false then
				return nil
			end
			return fixture.specID or 1491
		end,
	}

	_G.C_Traits = {
		GetConfigInfo = function(configID)
			calls[#calls + 1] = { name = "GetConfigInfo", configID = configID }
			if fixture.noConfigInfo then
				return nil
			end
			return { ID = configID, treeIDs = { treeID } }
		end,
		GetGroupDisplayInfoByTreeID = function(id)
			calls[#calls + 1] = { name = "GetGroupDisplayInfoByTreeID", treeID = id }
			if id ~= treeID then
				return nil
			end
			local out = {}
			for index, group in ipairs(groups) do
				out[index] = Copy(group)
			end
			return out
		end,
		GetGroupCurrencyInfo = function(configID, groupIDs)
			calls[#calls + 1] = {
				name = "GetGroupCurrencyInfo",
				configID = configID,
				groupIDs = groupIDs,
			}
			local wanted = {}
			for _, id in ipairs(groupIDs or {}) do
				wanted[id] = true
			end
			local out = {}
			for _, info in ipairs(groupCurrency) do
				if wanted[info.traitNodeGroupID] then
					out[#out + 1] = info
				end
			end
			return out
		end,
		GetTreeNodes = function(id)
			calls[#calls + 1] = { name = "GetTreeNodes", treeID = id }
			if id ~= treeID then
				return nil
			end
			local out = {}
			for index, nodeID in ipairs(nodeIDs) do
				out[index] = nodeID
			end
			return out
		end,
		GetNodeInfo = function(configID, nodeID)
			calls[#calls + 1] = { name = "GetNodeInfo", configID = configID, nodeID = nodeID }
			local node = nodes[nodeID]
			if not node then
				return nil
			end
			local copy = Copy(node)
			copy.ID = copy.ID or nodeID
			if copy.isVisible == nil then
				copy.isVisible = true
			end
			if copy.type == nil then
				copy.type = 0
			end
			if configID == activeConfigID and configID ~= viewConfigID then
				copy.activeRank = activeRanks[nodeID] or 0
				copy.ranksPurchased = copy.activeRank
			else
				copy.activeRank = 0
				copy.ranksPurchased = 0
			end
			return copy
		end,
		GetEntryInfo = function(configID, entryID)
			local entry = entries[entryID]
			return entry and Copy(entry) or nil
		end,
		GetDefinitionInfo = function(definitionID)
			local definition = definitions[definitionID]
			return definition and Copy(definition) or nil
		end,
		GetConditionInfo = function(configID, condID)
			local cond = conditions[condID]
			return cond and Copy(cond) or nil
		end,
		GetTraitDescription = function(entryID, rank)
			local text = descriptions[entryID]
			if type(text) == "table" then
				text = text[rank]
			end
			return text or fixture.defaultDescription
		end,
	}

	_G.C_Spell = {
		GetSpellName = function(spellID)
			world.spellNameCalls = (world.spellNameCalls or 0) + 1
			local spell = spells[spellID]
			return spell and spell.name or nil
		end,
		GetSpellTexture = function(spellID)
			world.spellIconCalls = (world.spellIconCalls or 0) + 1
			local spell = spells[spellID]
			local icon = spell and spell.icon or nil
			return icon, icon, icon
		end,
		GetSpellDescription = function(spellID)
			local spell = spells[spellID]
			return spell and spell.description or nil
		end,
	}

	_G.C_ClassTalents = {
		InitializeViewLoadout = function(specID, level)
			calls[#calls + 1] = {
				name = "InitializeViewLoadout",
				specID = specID,
				level = level,
			}
			if fixture.initializeError then
				error("view loadout unavailable")
			end
		end,
		GetTraitTreeForSpec = function(specID)
			calls[#calls + 1] = { name = "GetTraitTreeForSpec", specID = specID }
			if fixture.noViewTree then
				return nil
			end
			return treeID
		end,
		GetActiveConfigID = function()
			if fixture.activeConfigID == false then
				return nil
			end
			return activeConfigID
		end,
	}

	world.talents = {
		viewConfigID = viewConfigID,
		activeConfigID = activeConfigID,
		treeID = treeID,
		activeRanks = activeRanks,
	}
	return world.talents
end

-- Minimal Blizzard_PlayerSpells Talents frame with the Apply/Reset buttons the
-- Plan button anchors to, plus the ClassTalentsFrameMixin OnShow hook point.
function Fake.InstallPlayerSpells(world, opts)
	opts = opts or {}
	local frame = NewWidget(world, "Frame", "PlayerSpellsFrame", _G.UIParent)
	frame:SetSize(1212, 701)
	local talents = NewWidget(world, "Frame", nil, frame)
	talents:SetSize(1212, 681)
	talents:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -20)
	if not opts.noApply then
		talents.ApplyButton = NewWidget(world, "Button", nil, talents, "UIPanelButtonTemplate")
		talents.ApplyButton:SetSize(80, 22)
		talents.ApplyButton:SetPoint("BOTTOM", talents, "BOTTOM", -60, 24)
		talents.ApplyButton:SetText("Apply")
	end
	if not opts.noReset then
		talents.ResetButton = NewWidget(world, "Button", nil, talents, "UIPanelButtonTemplate")
		talents.ResetButton:SetSize(80, 22)
		talents.ResetButton:SetPoint("BOTTOM", talents, "BOTTOM", 40, 24)
		talents.ResetButton:SetText("Reset")
	end
	talents.IsInspecting = function()
		return world.inspecting == true
	end
	frame.TalentsFrame = talents
	_G.PlayerSpellsFrame = frame
	local mixin = {}
	mixin.OnShow = function(self)
		self._onShowCalls = (self._onShowCalls or 0) + 1
	end
	_G.ClassTalentsFrameMixin = mixin
	talents:SetScript("OnShow", function(self)
		mixin.OnShow(self)
	end)

	-- Mirrors the native TalentFrameBaseMixin button collection so the planner
	-- can mark the next pick directly on Blizzard's talent buttons.
	local buttonsParent = NewWidget(world, "Frame", nil, talents)
	talents.ButtonsParent = buttonsParent
	talents.nodeIDToButton = {}
	local nodeIDs = opts.nodeIDs or { 101, 102, 103, 104, 201 }
	for index, nodeID in ipairs(nodeIDs) do
		local button = NewWidget(world, "Button", nil, buttonsParent)
		button:SetSize(40, 40)
		button:SetPoint("TOPLEFT", buttonsParent, "TOPLEFT", (index - 1) * 52, -52)
		button.nodeID = nodeID
		button.GetNodeID = function(self)
			return self.nodeID
		end
		button.Icon = button:CreateTexture(nil, "BORDER")
		button.Icon:SetSize(36, 36)
		button.Icon:SetPoint("CENTER", button, "CENTER")
		button.StateBorder = button:CreateTexture(nil, "ARTWORK")
		button.StateBorder:SetSize(46, 46)
		button.StateBorder:SetPoint("CENTER", button, "CENTER")
		talents.nodeIDToButton[nodeID] = button
	end
	talents.GetTalentButtonByNodeID = function(self, nodeID)
		return self.nodeIDToButton[nodeID]
	end
	local ordered = {}
	for nodeID in pairs(talents.nodeIDToButton) do
		ordered[#ordered + 1] = nodeID
	end
	table.sort(ordered)
	talents.EnumerateAllTalentButtons = function()
		local index = 0
		return function()
			index = index + 1
			return ordered[index] and talents.nodeIDToButton[ordered[index]] or nil
		end
	end
	_G.TalentButtonBaseMixin = {
		UpdateVisualState = function(self)
			world.nativeVisualUpdates = (world.nativeVisualUpdates or 0) + 1
		end,
	}
	_G.TalentFrameBaseMixin = {
		AcquireTalentButton = function(self, nodeInfo)
			world.acquireCalls = (world.acquireCalls or 0) + 1
		end,
	}

	world.playerSpells = { frame = frame, talents = talents, mixin = mixin }
	return world.playerSpells
end

-- Installs the fake C_QuestLog / C_TooltipInfo / C_NamePlate stack used by
-- QuestSparkles_UI. world.questLog holds { questID, objectives = { ... } };
-- world.unitInfo[unit] holds { name, guid, hostile, dead, related }.
function Fake.InstallQuestWorld(world, opts)
	opts = opts or {}
	world.questLog = opts.questLog or {}
	world.unitInfo = opts.unitInfo or {}
	world.tooltipUnits = opts.tooltipUnits or {}
	world.namePlates = {}
	_G.C_QuestLog = {
		GetNumQuestLogEntries = function()
			return #world.questLog
		end,
		GetQuestIDForLogIndex = function(index)
			return world.questLog[index] and world.questLog[index].questID
		end,
		GetQuestObjectives = function(questID)
			for _, quest in ipairs(world.questLog) do
				if quest.questID == questID then
					return quest.objectives
				end
			end
			return nil
		end,
		UnitIsRelatedToActiveQuest = function(unit)
			local info = world.unitInfo[unit]
			return info ~= nil and info.related == true
		end,
	}
	_G.C_TooltipInfo = {
		GetUnit = function(unit)
			return world.tooltipUnits[unit]
		end,
	}
	_G.C_NamePlate = {
		GetNamePlateForUnit = function(unit)
			return world.namePlates[unit]
		end,
		GetNamePlates = function()
			local list = {}
			for _, plate in pairs(world.namePlates) do
				list[#list + 1] = plate
			end
			return list
		end,
	}
	return world
end

function Fake.AddNamePlate(world, unit)
	local plate = NewWidget(world, "Frame", nil, _G.UIParent)
	plate.namePlateUnitToken = unit
	world.namePlates[unit] = plate
	Fake.FireEvent(world, "NAME_PLATE_UNIT_ADDED", unit)
	return plate
end

function Fake.RemoveNamePlate(world, unit)
	world.namePlates[unit] = nil
	Fake.FireEvent(world, "NAME_PLATE_UNIT_REMOVED", unit)
end

-- Installs fake bags, container buttons, a merchant frame and the global
-- helpers used by BagMarkers_UI and BagPositioning.
-- opts.bagItems = { [bag] = { [slot] = { itemID, name, hyperlink, price, ... } } }
-- opts.bagSlots = { [bag] = slotCount }
function Fake.InstallBags(world, opts)
	opts = opts or {}
	world.bagItems = opts.bagItems or {}
	world.bagSlots = opts.bagSlots or { [0] = 4 }
	world.bagGUIDs = opts.bagGUIDs or {}
	world.purchaseInfo = opts.purchaseInfo or {}
	world.questInfo = opts.questInfo or {}
	world.usedItems = {}
	world.buttonClicks = {}
	world.controlDown = false
	world.inCombat = false
	world.inRepair = false
	world.cursorItem = nil
	world.anchorsUpdated = 0

	world.overrideBindings = {}
	_G.ClearOverrideBindings = function(owner)
		world.overrideBindings[owner] = nil
	end
	_G.SetOverrideBindingClick = function(owner, priority, key, buttonName, mouseButton)
		world.overrideBindings[owner] = {
			key = key, buttonName = buttonName, mouseButton = mouseButton,
		}
	end
	_G.IsAltKeyDown = function() return world.altDown == true end
	_G.ClearCursor = function() world.cursorItem = nil end
	_G.IsControlKeyDown = function() return world.controlDown end
	_G.InCombatLockdown = function() return world.inCombat end
	_G.GetCursorInfo = function() return world.cursorItem and "item" or nil end
	_G.InRepairMode = function() return world.inRepair end
	_G.UpdateContainerFrameAnchors = function()
		world.anchorsUpdated = world.anchorsUpdated + 1
	end

	_G.ItemLocation = {
		CreateFromBagAndSlot = function(self, bag, slot)
			local key = bag .. ":" .. slot
			return { bag = bag, slot = slot, guid = world.bagGUIDs[key] }
		end,
	}
	_G.C_Container = {
		GetContainerNumSlots = function(bag)
			return world.bagSlots[bag] or 0
		end,
		GetContainerItemInfo = function(bag, slot)
			local item = world.bagItems[bag] and world.bagItems[bag][slot]
			if not item then return nil end
			return {
				itemID = item.itemID,
				itemName = item.name or ("Item " .. tostring(item.itemID)),
				hyperlink = item.hyperlink or ("|Hitem:" .. item.itemID .. "|h"),
				iconFileID = item.icon or 134400,
				stackCount = item.stackCount or 1,
				isLocked = item.isLocked == true,
				hasLoot = item.hasLoot == true,
				hasNoValue = item.hasNoValue == true,
				quality = item.quality,
			}
		end,
		GetContainerItemPurchaseInfo = function(bag, slot)
			local item = world.bagItems[bag] and world.bagItems[bag][slot]
			return world.purchaseInfo[bag .. ":" .. slot]
				or (item and item.refundSeconds and { refundSeconds = item.refundSeconds } or nil)
		end,
		GetContainerItemQuestInfo = function(bag, slot)
			local item = world.bagItems[bag] and world.bagItems[bag][slot]
			return world.questInfo[bag .. ":" .. slot]
				or (item and (item.isQuestItem or item.questID)
					and { isQuestItem = item.isQuestItem, questID = item.questID } or nil)
		end,
		UseContainerItem = function(bag, slot)
			world.usedItems[#world.usedItems + 1] = { bag = bag, slot = slot }
			world.cursorItem = world.keepItemsOnUse and true or nil
			if world.bagItems[bag] and not world.keepItemsOnUse then
				world.bagItems[bag][slot] = nil
			end
			Fake.FireEvent(world, "BAG_UPDATE_DELAYED")
		end,
	}
	_G.C_Item.GetItemGUID = function(location)
		return location and location.guid
	end
	local originalGetItemInfo = _G.C_Item.GetItemInfo
	_G.C_Item.GetItemInfo = function(reference)
		if type(reference) == "number" then
			for bag, slots in pairs(world.bagItems) do
				for slot, item in pairs(slots) do
					if item.itemID == reference then
						return item.name or ("Item " .. reference), item.hyperlink,
							item.quality or 0, 1, 1, "Misc", "", 1, "", 134400, item.price or 1
					end
				end
			end
		end
		if type(reference) == "string" then
			local id = reference:match("Hitem:(%d+)")
			if id then
				return _G.C_Item.GetItemInfo(tonumber(id))
			end
		end
		return originalGetItemInfo(reference)
	end

	local container = NewWidget(world, "Frame", "ContainerFrameContainer", _G.UIParent)
	world.ContainerFrameContainer = container
	container.ContainerFrames = {}
	for bag = 0, 6 do
		local frame = NewWidget(world, "Frame", "ContainerFrame" .. (bag + 1), container)
		frame:SetSize(256, 256)
		frame:SetPoint("BOTTOMRIGHT", _G.UIParent, "BOTTOMRIGHT", -20, 80 + bag * 24)
		frame:Show()
		frame.Items = {}
		for slot = 1, (world.bagSlots[bag] or 0) do
			local button = NewWidget(world, "ItemButton", nil, frame)
			button:SetSize(37, 37)
			button.icon = button:CreateTexture(nil, "ARTWORK")
			button.icon:SetSize(34, 34)
			button.GetBagID = function() return bag end
			button.GetID = function() return slot end
			button:SetScript("OnClick", function(self, mouseButton)
				_G.ContainerFrameItemButtonMixin.OnClick(self, mouseButton)
			end)
			frame.Items[slot] = button
		end
		container.ContainerFrames[#container.ContainerFrames + 1] = frame
	end
	local combined = NewWidget(world, "Frame", "ContainerFrameCombinedBags", _G.UIParent)
	combined:SetSize(400, 300)
	combined.Items = {}

	_G.ContainerFrameItemButtonMixin = {
		OnClick = function(self, mouseButton)
			world.buttonClicks[#world.buttonClicks + 1] = {
				bag = self:GetBagID(), slot = self:GetID(), button = mouseButton,
			}
			if mouseButton == "LeftButton" then
				_G.C_Container.UseContainerItem(self:GetBagID(), self:GetID())
			end
		end,
	}
	_G.MerchantFrame = NewWidget(world, "Frame", "MerchantFrame", _G.UIParent)
	_G.MerchantFrame.selectedTab = 1
	_G.MerchantFrame:Hide()

	return container
end

return Fake
