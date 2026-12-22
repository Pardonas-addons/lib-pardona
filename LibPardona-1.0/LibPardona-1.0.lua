-- LibPardona-1.0
-- Shared "Pardona" entry point for all Pardona addons: one settings category, one addon
-- compartment entry, one minimap button and one LibDataBroker launcher.
-- Embedded library (LibStub). The highest MINOR wins and takes over the existing state.
-- The style API lives in Style.lua and the profiles in Profiles.lua (both loaded after this file by
-- lib-pardona.xml); keep STYLE_FILE_MINOR and PROFILES_FILE_MINOR there equal to MINOR here.
-- License: MIT

-- Folder name of the embedding addon (first value of the file vararg), nil if unavailable.
local ADDON_NAME = ...
if (type(issecretvalue) == "function" and issecretvalue(ADDON_NAME)) or type(ADDON_NAME) ~= "string" or ADDON_NAME == "" then
    ADDON_NAME = nil
end

local MAJOR, MINOR = "LibPardona-1.0", 7

assert(LibStub, MAJOR .. " requires LibStub")
local LP, oldMinor = LibStub:NewLibrary(MAJOR, MINOR)

-- Every loaded copy (MINOR 6 or newer) records itself in the active library, also when it loses.
do
    local target = LP or LibStub:GetLibrary(MAJOR, true)
    if type(target) == "table" then
        if type(target.copies) ~= "table" then target.copies = {} end
        local addon = ADDON_NAME or "?"
        local known = false
        for _, copy in ipairs(target.copies) do
            if type(copy) == "table" and copy.addon == addon and copy.minor == MINOR then
                known = true
                break
            end
        end
        if not known then table.insert(target.copies, { addon = addon, minor = MINOR }) end
    end
end

if not LP then return end
LP.minor = MINOR
LP.activeFrom = ADDON_NAME or "?"     -- folder of the active copy
LP.MENU_VERSION = 1 -- per-addon menu entries (info.menu), since MINOR 6
LP.DIAGNOSTICS_VERSION = 1 -- suite diagnostics (LP:GetDiagnostics, /pardona), since MINOR 6

---------------------------------------------------------------------------
-- Persistent state (kept across upgrades to a newer MINOR)
---------------------------------------------------------------------------
LP.entries = LP.entries or {}             -- id -> { id, info, addon (= info.addon or nil) }
LP.order = LP.order or {}                 -- ids in registration order
LP.subcategories = LP.subcategories or {} -- id -> { category, layout }
LP.frames = LP.frames or {}               -- events, minimap, menu, overview, styleEvents
LP.hooks = LP.hooks or {}                 -- hooks installed once (survive MINOR changes)
-- LP.category, LP.compartmentRegistered, LP.compartmentData, LP.ldbObject, LP.loggedIn, LP.synced
-- LP.texturePath of MINOR 1/2 was derived from debugstack, whose paths WoW shortens with "...";
-- it is no longer used.
LP.texturePath = nil

---------------------------------------------------------------------------
-- Locale
---------------------------------------------------------------------------
local L = {
    TITLE = "Pardona's Addons",
    SETTINGS = "Pardona settings",
    OPEN = "Open",
    SHOW_MINIMAP = "Show minimap button",
    DESC = "All installed Pardona addons in one place.",
    NO_ADDONS = "No Pardona addon is registered.",
    COL_ADDON = "Addon",
    COL_VERSION = "Version",
    COL_STATUS = "Status",
    HINT_LEFT_ONE = "Left-click: open %s",
    HINT_LEFT_ONE_MENU = "Left-click: %s menu",
    HINT_LEFT_MENU = "Left-click: choose addon",
    HINT_RIGHT = "Right-click: overview",
    HINT_DRAG = "Drag: move button",
    COL_LIB = "Lib",
    LIB_OLD = "< 6",
    DIAG_ACTIVE = "Active library: MINOR %s (from %s), style %s, menu %s",
    DIAG_ADDON = "%s %s – Lib %s",
    DIAG_OTHER = "Other copies: %s",
    DIAG_PROFILE = " – Profile %s",
}

local locale = (type(GetLocale) == "function") and GetLocale() or "enUS"
if locale == "deDE" then
    L.SETTINGS = "Pardona-Einstellungen"
    L.OPEN = "Öffnen"
    L.SHOW_MINIMAP = "Minimap-Button anzeigen"
    L.DESC = "Alle installierten Pardona-Addons an einem Ort."
    L.NO_ADDONS = "Kein Pardona-Addon registriert."
    L.COL_STATUS = "Status"
    L.HINT_LEFT_ONE = "Linksklick: %s öffnen"
    L.HINT_LEFT_ONE_MENU = "Linksklick: Menü von %s"
    L.HINT_LEFT_MENU = "Linksklick: Addon wählen"
    L.HINT_RIGHT = "Rechtsklick: Übersicht"
    L.HINT_DRAG = "Ziehen: Button verschieben"
    L.COL_LIB = "Lib"
    L.DIAG_ACTIVE = "Lib aktiv: MINOR %s (aus %s), Stil %s, Menü %s"
    L.DIAG_ADDON = "%s %s – Lib %s"
    L.DIAG_OTHER = "Weitere Kopien: %s"
    L.DIAG_PROFILE = " – Profil %s"
end

---------------------------------------------------------------------------
-- Constants and small helpers
---------------------------------------------------------------------------
local DEFAULT_ANGLE = 225
local MASK_TEXTURE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local RADIUS_OFFSET = 5 -- centres the 31x31 button on the Mainline minimap edge (LibDBIcon)
local GOLD_R, GOLD_G, GOLD_B = 1, 0.82, 0 -- tooltip title colour

local function ReportError(err)
    if type(geterrorhandler) == "function" then
        local handler = geterrorhandler()
        if type(handler) == "function" then handler(err) end
    end
end

local function IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) == true
end

local function Now()
    return (type(time) == "function") and time() or 0
end

local function AddSpecialFrame(name)
    if type(UISpecialFrames) ~= "table" then return end
    for _, existing in ipairs(UISpecialFrames) do
        if existing == name then return end
    end
    table.insert(UISpecialFrames, name)
end

-- Events are only registered after C_EventUtils.IsEventValid, and always via pcall.
local function SafeRegisterEvent(frame, event)
    if type(C_EventUtils) == "table" and type(C_EventUtils.IsEventValid) == "function" then
        local okValid, valid = pcall(C_EventUtils.IsEventValid, event)
        if not okValid or not valid then return false end
    end
    local okRegister = pcall(frame.RegisterEvent, frame, event)
    return okRegister
end

local function SafeUnregisterEvent(frame, event)
    pcall(frame.UnregisterEvent, frame, event)
end

-- Own windows (menu, standalone overview) use the "panel" style of Style.lua. A backdrop set by
-- an older MINOR is removed first. LP.ApplyStyle is only used once the Style.lua of this MINOR
-- is loaded; during an upgrade Style.lua calls LP:_StyleOwnFrames() again at its end.
local function StyleOwnFrame(frame)
    if type(frame.SetBackdrop) == "function" then pcall(frame.SetBackdrop, frame, nil) end
    if LP.styleLoadedMinor == MINOR and type(LP.ApplyStyle) == "function" then
        LP:ApplyStyle(frame, { variant = "panel" })
    end
end

local function SettingsAvailable()
    return type(Settings) == "table"
        and type(Settings.RegisterCanvasLayoutCategory) == "function"
        and type(Settings.RegisterAddOnCategory) == "function"
end

---------------------------------------------------------------------------
-- Textures
---------------------------------------------------------------------------
-- Convention: every Pardona addon embeds the library under Libs\lib-pardona, so the textures of
-- the first registered addon that declares info.addon (its folder name) are used.
local function TextureDir()
    for _, id in ipairs(LP.order) do
        local entry = LP.entries[id]
        local addon = entry and entry.addon
        if type(addon) == "string" and addon ~= "" then
            return "Interface\\AddOns\\" .. addon .. "\\Libs\\lib-pardona\\LibPardona-1.0\\Textures\\"
        end
    end
    return nil
end

local function FirstIcon()
    local id = LP.order[1]
    local entry = id and LP.entries[id]
    return entry and entry.info.icon or nil
end

local function EmblemTexture()
    local dir = TextureDir()
    if dir then return dir .. "Pardona" end
    return FirstIcon() or FALLBACK_ICON
end

local function MinimapTexture()
    local dir = TextureDir()
    if dir then return dir .. "PardonaMinimap" end
    return FirstIcon() or FALLBACK_ICON
end

---------------------------------------------------------------------------
-- Entry helpers
---------------------------------------------------------------------------
local function GetStatus(entry)
    local fn = entry.info.status
    if type(fn) ~= "function" then return nil end
    local ok, status = pcall(fn)
    if not ok then
        ReportError(status)
        return nil
    end
    if IsSecret(status) or type(status) ~= "string" or status == "" then return nil end
    return status
end

-- nil without info.addon (shown as "-"); unreplaced packager tokens such as @project-version@ -> "dev"
local function GetVersion(entry)
    if type(entry.addon) ~= "string" or entry.addon == "" then return nil end
    if type(C_AddOns) ~= "table" or type(C_AddOns.GetAddOnMetadata) ~= "function" then return nil end
    local ok, version = pcall(C_AddOns.GetAddOnMetadata, entry.addon, "Version")
    if not ok or IsSecret(version) or type(version) ~= "string" or version == "" then return nil end
    if version:sub(1, 1) == "@" then return "dev" end
    return version
end

local function CallOnClick(entry, button)
    local ok, err = pcall(entry.info.onClick, button or "LeftButton")
    if not ok then ReportError(err) end
end

---------------------------------------------------------------------------
-- Suite diagnostics (MINOR 6)
---------------------------------------------------------------------------
local CHAT_PREFIX = "|cffd9ad40Pardona:|r"

-- Valid entries of LP.copies (copies of MINOR <= 5 never record themselves).
local function KnownCopies()
    local list = {}
    if type(LP.copies) ~= "table" then return list end
    for _, copy in ipairs(LP.copies) do
        if type(copy) == "table" and type(copy.addon) == "string" and type(copy.minor) == "number" then
            list[#list + 1] = copy
        end
    end
    return list
end

local function HighestCopyMinor(copies, addon)
    if type(addon) ~= "string" then return nil end
    local best
    for _, copy in ipairs(copies) do
        if copy.addon == addon and (not best or copy.minor > best) then best = copy.minor end
    end
    return best
end

local function IsRegisteredFolder(addon)
    for _, id in ipairs(LP.order) do
        local entry = LP.entries[id]
        if entry and entry.addon == addon then return true end
    end
    return false
end

-- Active profile name of an addon (Profiles.lua), nil without registered profiles.
local function ProfileName(id)
    if type(LP._ProfileName) ~= "function" then return nil end
    local ok, name = pcall(LP._ProfileName, LP, id)
    if not ok or IsSecret(name) or type(name) ~= "string" then return nil end
    return name
end

local function BuildDiagnostics()
    local copies = KnownCopies()
    local diag = {
        minor = LP.minor,
        from = LP.activeFrom or "?",
        styleVersion = LP.STYLE_VERSION,
        menuVersion = LP.MENU_VERSION,
        diagnosticsVersion = LP.DIAGNOSTICS_VERSION,
        addons = {},
        copies = {},
    }
    for _, id in ipairs(LP.order) do
        local entry = LP.entries[id]
        if entry then
            diag.addons[#diag.addons + 1] = {
                id = id,
                name = entry.info.name,
                addon = entry.addon,
                version = GetVersion(entry) or "-",
                libMinor = HighestCopyMinor(copies, entry.addon),
                profile = ProfileName(id),
            }
        end
    end
    for _, copy in ipairs(copies) do
        diag.copies[#diag.copies + 1] = {
            addon = copy.addon,
            minor = copy.minor,
            registered = IsRegisteredFolder(copy.addon),
        }
    end
    table.sort(diag.copies, function(a, b)
        if a.addon ~= b.addon then return a.addon < b.addon end
        return a.minor < b.minor
    end)
    return diag
end

local function LibText(libMinor)
    return libMinor and tostring(libMinor) or L.LIB_OLD
end

local function ActiveLine(diag)
    return L.DIAG_ACTIVE:format(tostring(diag.minor), tostring(diag.from),
        tostring(diag.styleVersion or "-"), tostring(diag.menuVersion or "-"))
end

-- nil if every recorded copy belongs to a registered addon.
local function OtherCopiesLine(diag)
    local parts = {}
    for _, copy in ipairs(diag.copies) do
        if not copy.registered then parts[#parts + 1] = copy.addon .. " (" .. copy.minor .. ")" end
    end
    if #parts == 0 then return nil end
    return L.DIAG_OTHER:format(table.concat(parts, ", "))
end

local function PrintDiagnostics()
    local diag = BuildDiagnostics()
    local lines = { ActiveLine(diag) }
    for _, info in ipairs(diag.addons) do
        local line = L.DIAG_ADDON:format(tostring(info.name), info.version, LibText(info.libMinor))
        if info.profile then line = line .. L.DIAG_PROFILE:format(info.profile) end
        lines[#lines + 1] = line
    end
    lines[#lines + 1] = OtherCopiesLine(diag)
    for _, line in ipairs(lines) do print(CHAT_PREFIX .. " " .. line) end
end

---------------------------------------------------------------------------
-- Menu entries (info.menu, MINOR 6)
---------------------------------------------------------------------------
local MENU_MAX_ENTRIES = 12

local function RawField(t, key)
    return t[key]
end

-- Protected field read; errors are reported, secret values count as nil.
local function MenuField(t, key)
    local ok, value = pcall(RawField, t, key)
    if not ok then
        ReportError(value)
        return nil
    end
    if IsSecret(value) then return nil end
    return value
end

-- Field value of a menu entry; functions are evaluated (pcall), secret values and errors count as nil.
local function MenuValue(t, key)
    local value = MenuField(t, key)
    if type(value) == "function" then
        local ok, result = pcall(value)
        if not ok then
            ReportError(result)
            return nil
        end
        if IsSecret(result) then return nil end
        value = result
    end
    return value
end

-- Evaluates info.menu of an entry. Called on every opening of the menu; nothing is cached.
-- Returns a list of { text, onClick, checked, disabled, tooltip } (at most MENU_MAX_ENTRIES).
local function CollectMenu(entry)
    local items = {}
    local source = entry.info.menu
    local list
    if type(source) == "function" then
        local ok, result = pcall(source)
        if not ok then
            ReportError(result)
            return items
        end
        list = result
    elseif type(source) == "table" then
        list = source
    end
    if IsSecret(list) or type(list) ~= "table" then return items end

    for _, item in ipairs(list) do
        if #items >= MENU_MAX_ENTRIES then break end
        if not IsSecret(item) and type(item) == "table" then
            local text = MenuValue(item, "text")
            local onClick = MenuField(item, "onClick")
            if type(text) == "string" and text ~= "" and type(onClick) == "function" then
                local tooltip = MenuValue(item, "tooltip")
                items[#items + 1] = {
                    text = text,
                    onClick = onClick,
                    checked = MenuValue(item, "checked") == true,
                    disabled = MenuValue(item, "disabled") == true,
                    tooltip = (type(tooltip) == "string" and tooltip ~= "") and tooltip or nil,
                }
            end
        end
    end
    return items
end

local function CallMenuEntry(onClick, button)
    local ok, err = pcall(onClick, button or "LeftButton")
    if not ok then ReportError(err) end
end

---------------------------------------------------------------------------
-- Saved settings (db.minimap in every registered addon)
---------------------------------------------------------------------------
local function NormalizeMinimap(db, migrated)
    local mm = db.minimap
    if type(mm) ~= "table" then
        mm = {}
        db.minimap = mm
        migrated = false
    end
    if type(mm.hide) ~= "boolean" then mm.hide = false end
    if type(mm.angle) ~= "number" then mm.angle = DEFAULT_ANGLE end
    -- migrated values without a timestamp beat untouched defaults, but not real changes
    if type(mm.changed) ~= "number" then mm.changed = migrated and 1 or 0 end
    return mm
end

-- Calls migrate() where db.minimap is missing, then copies the newest record to all dbs.
local function SyncAll()
    local best
    for _, id in ipairs(LP.order) do
        local entry = LP.entries[id]
        local db = entry.info.db
        local migrated = false
        if db.minimap == nil and type(entry.info.migrate) == "function" then
            local ok, err = pcall(entry.info.migrate, db)
            if not ok then ReportError(err) end
            migrated = type(db.minimap) == "table"
        end
        local mm = NormalizeMinimap(db, migrated)
        if not best or mm.changed > best.changed then best = mm end
    end
    if best then
        local hide, angle, changed = best.hide, best.angle, best.changed
        for _, id in ipairs(LP.order) do
            local mm = LP.entries[id].info.db.minimap
            mm.hide, mm.angle, mm.changed = hide, angle, changed
        end
    end
    LP.synced = true
end

local function WriteMinimap(field, value)
    local now = Now()
    for _, id in ipairs(LP.order) do
        local mm = NormalizeMinimap(LP.entries[id].info.db)
        mm[field] = value
        mm.changed = now
    end
end

local function MinimapState()
    local id = LP.order[1]
    local entry = id and LP.entries[id]
    local mm = entry and entry.info.db.minimap
    if type(mm) == "table" then return mm end
    return { hide = false, angle = DEFAULT_ANGLE, changed = 0 }
end

---------------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------------
-- mode: "minimap" (all hints), "launcher" (click hints only)
local function FillTooltip(tooltip, mode)
    tooltip:AddLine(L.TITLE, GOLD_R, GOLD_G, GOLD_B)
    if #LP.order == 0 then
        tooltip:AddLine(L.NO_ADDONS, 0.7, 0.7, 0.7)
    end
    for _, id in ipairs(LP.order) do
        local entry = LP.entries[id]
        local status = GetStatus(entry)
        if status then
            tooltip:AddLine(entry.info.name .. ": " .. status, 1, 1, 1)
        else
            tooltip:AddLine(entry.info.name, 1, 1, 1)
        end
    end
    if mode then
        tooltip:AddLine(" ")
        if #LP.order == 1 then
            local entry = LP.entries[LP.order[1]]
            local hint = (#CollectMenu(entry) > 0) and L.HINT_LEFT_ONE_MENU or L.HINT_LEFT_ONE
            tooltip:AddLine(hint:format(entry.info.name), 0.7, 0.7, 0.7)
        else
            tooltip:AddLine(L.HINT_LEFT_MENU, 0.7, 0.7, 0.7)
        end
        tooltip:AddLine(L.HINT_RIGHT, 0.7, 0.7, 0.7)
        if mode == "minimap" then tooltip:AddLine(L.HINT_DRAG, 0.7, 0.7, 0.7) end
    end
end

local function ShowTooltip(owner, mode)
    if type(GameTooltip) ~= "table" then return end
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    FillTooltip(GameTooltip, mode)
    GameTooltip:Show()
end

local function HideTooltip(owner)
    if type(GameTooltip) == "table" and GameTooltip:GetOwner() == owner then GameTooltip:Hide() end
end

---------------------------------------------------------------------------
-- Addon menu (Pardona style: dark purple, gold border)
---------------------------------------------------------------------------
local MENU_ROW_HEIGHT = 22       -- addon rows and "Pardona settings"
local MENU_ENTRY_HEIGHT = 18     -- menu entries of an addon
local MENU_ENTRY_INDENT = 18
local MENU_GROUP_GAP = 4         -- between two addon groups (only if any addon has entries)
local MENU_PADDING = 8
local MENU_CHECK_SIZE = 14
local MENU_CHECK_TEXTURE = "Interface\\Buttons\\UI-CheckBox-Check"
local MENU_ICON_TEXT_X = 26      -- 4 + icon 16 + 6
local MENU_ENTRY_TEXT_X = 4 + MENU_ENTRY_INDENT + MENU_CHECK_SIZE + 4

local function EnsureMenu()
    local menu = LP.frames.menu
    if not menu then
        menu = CreateFrame("Frame", "LibPardonaMenu", UIParent)
        menu:SetFrameStrata("DIALOG")
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        menu:Hide()
        menu.lpRows = {}
        AddSpecialFrame("LibPardonaMenu")
        LP.frames.menu = menu
    end
    StyleOwnFrame(menu)
    menu:SetScript("OnShow", function(self) SafeRegisterEvent(self, "GLOBAL_MOUSE_DOWN") end)
    menu:SetScript("OnHide", function(self)
        SafeUnregisterEvent(self, "GLOBAL_MOUSE_DOWN")
        self.lpOwner = nil
        for _, row in ipairs(self.lpRows) do HideTooltip(row) end
    end)
    menu:SetScript("OnEvent", function(self)
        local owner = self.lpOwner
        if self:IsMouseOver() or (owner and owner.IsMouseOver and owner:IsMouseOver()) then return end
        self:Hide()
    end)
    return menu
end

local function HideMenu()
    local menu = LP.frames.menu
    if menu then menu:Hide() end
end

local function GetMenuRow(menu, index)
    local row = menu.lpRows[index]
    if not row then
        row = CreateFrame("Button", nil, menu)
        row:SetHeight(MENU_ROW_HEIGHT)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(16, 16)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.text:SetJustifyH("LEFT")
        menu.lpRows[index] = row
    end
    -- parts added in later MINORs are retrofitted, also onto rows created by an older copy
    if not row.check then
        row.check = row:CreateTexture(nil, "ARTWORK")
        row.check:SetTexture(MENU_CHECK_TEXTURE)
        row.check:SetSize(MENU_CHECK_SIZE, MENU_CHECK_SIZE)
        row.check:Hide()
    end
    return row
end

local function ShowMenuEntryTooltip(row)
    local text = row.lpTooltip
    if type(GameTooltip) ~= "table" or type(text) ~= "string" then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

-- Fully resets a (possibly reused) row and sets it up for item. Returns the width the row needs.
local function SetupMenuRow(menu, row, item, y)
    row:SetScript("OnClick", nil)
    row:SetScript("OnEnter", nil)
    row:SetScript("OnLeave", nil)
    row.lpTooltip = nil
    -- disabled entries keep their tooltip
    if type(row.SetMotionScriptsWhileDisabled) == "function" then row:SetMotionScriptsWhileDisabled(true) end
    row:Enable()
    local highlight = row:GetHighlightTexture()
    if highlight then highlight:SetAlpha(1) end

    local entryRow = item.kind == "entry"
    row:SetHeight(entryRow and MENU_ENTRY_HEIGHT or MENU_ROW_HEIGHT)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", menu, "TOPLEFT", MENU_PADDING, -y)
    row:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -MENU_PADDING, -y)

    row.icon:ClearAllPoints()
    row.check:ClearAllPoints()
    row.text:ClearAllPoints()
    local textX
    if entryRow then
        row.icon:Hide()
        row.check:SetPoint("LEFT", row, "LEFT", 4 + MENU_ENTRY_INDENT, 0)
        if item.checked then row.check:Show() else row.check:Hide() end
        row.text:SetFontObject("GameFontHighlightSmall")
        textX = MENU_ENTRY_TEXT_X
    else
        row.check:Hide()
        row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.icon:SetTexture(item.icon)
        row.icon:Show()
        row.text:SetFontObject("GameFontHighlight")
        textX = MENU_ICON_TEXT_X
    end
    row.text:SetPoint("LEFT", row, "LEFT", textX, 0)
    row.text:SetText(item.text)

    if item.disabled then
        row.text:SetTextColor(0.5, 0.5, 0.5)
        if highlight then highlight:SetAlpha(0) end
        row:Disable()
    else
        row.text:SetTextColor(1, 1, 1)
        row:SetScript("OnClick", function(_, button)
            menu:Hide()
            item.func(button)
        end)
    end
    if item.tooltip then
        row.lpTooltip = item.tooltip
        row:SetScript("OnEnter", ShowMenuEntryTooltip)
        row:SetScript("OnLeave", HideTooltip)
    end
    row:Show()

    local textWidth = row.text:GetStringWidth()
    if IsSecret(textWidth) or type(textWidth) ~= "number" then textWidth = 0 end
    return textWidth + textX + 8
end

local function AnchorMenu(menu, owner)
    menu:ClearAllPoints()
    local x, y = owner:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not x or not ux then
        menu:SetPoint("CENTER", UIParent, "CENTER")
        return
    end
    local scale = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
    x, y = x * scale, y * scale
    local horizontal = (x > ux) and "RIGHT" or "LEFT"
    if y > uy then
        menu:SetPoint("TOP" .. horizontal, owner, "BOTTOM" .. horizontal, 0, -2)
    else
        menu:SetPoint("BOTTOM" .. horizontal, owner, "TOP" .. horizontal, 0, 2)
    end
end

-- collected: optional { [id] = CollectMenu(entry) } already evaluated for this click.
local function ToggleMenu(owner, collected)
    local menu = EnsureMenu()
    if menu:IsShown() and menu.lpOwner == owner then
        menu:Hide()
        return
    end

    local items = {}
    local anyEntries = false
    for _, id in ipairs(LP.order) do
        local entry = LP.entries[id]
        items[#items + 1] = {
            kind = "addon",
            icon = entry.info.icon,
            text = entry.info.name,
            func = function(button) CallOnClick(entry, button) end,
        }
        local menuEntries = (collected and collected[id]) or CollectMenu(entry)
        for _, menuEntry in ipairs(menuEntries) do
            anyEntries = true
            local onClick = menuEntry.onClick
            items[#items + 1] = {
                kind = "entry",
                text = menuEntry.text,
                checked = menuEntry.checked,
                disabled = menuEntry.disabled,
                tooltip = menuEntry.tooltip,
                func = function(button) CallMenuEntry(onClick, button) end,
            }
        end
    end
    items[#items + 1] = {
        kind = "addon",
        icon = EmblemTexture(),
        text = L.SETTINGS,
        func = function() LP:OpenSettings() end,
    }

    local width = 140
    local y = MENU_PADDING
    for index, item in ipairs(items) do
        if anyEntries and index > 1 and item.kind == "addon" then y = y + MENU_GROUP_GAP end
        local row = GetMenuRow(menu, index)
        width = math.max(width, SetupMenuRow(menu, row, item, y))
        y = y + ((item.kind == "entry") and MENU_ENTRY_HEIGHT or MENU_ROW_HEIGHT)
    end
    for index = #items + 1, #menu.lpRows do
        menu.lpRows[index]:Hide()
    end

    menu:SetSize(width + 2 * MENU_PADDING, y + MENU_PADDING)
    AnchorMenu(menu, owner)
    menu.lpOwner = owner
    menu:Show()
end

---------------------------------------------------------------------------
-- Click handling shared by minimap button, compartment and broker
---------------------------------------------------------------------------
local function HandleClick(owner, button)
    if button == "RightButton" then
        HideMenu()
        LP:OpenSettings()
        return
    end
    local count = #LP.order
    if count == 0 then
        LP:OpenSettings()
    elseif count == 1 then
        local id = LP.order[1]
        local entry = LP.entries[id]
        local menuEntries = CollectMenu(entry)
        if #menuEntries > 0 then
            ToggleMenu(owner, { [id] = menuEntries })
        else
            HideMenu()
            CallOnClick(entry, "LeftButton")
        end
    else
        ToggleMenu(owner)
    end
end

---------------------------------------------------------------------------
-- Overview page (settings canvas; standalone window if the Settings API is missing)
---------------------------------------------------------------------------
local OVERVIEW_ROW_HEIGHT = 32
local OVERVIEW_LIST_TOP = -112
local OVERVIEW_STANDALONE_WIDTH = 620
local OVERVIEW_STANDALONE_MIN_HEIGHT = 360
-- column x offsets (relative to the row) and widths; the status column runs up to the Open button
local COL_NAME_X, COL_NAME_W = 40, 160
local COL_VERSION_X, COL_VERSION_W = 205, 80
local COL_LIB_X, COL_LIB_W = 290, 40
local COL_STATUS_X = 335

local function CreateColumnText(row, font)
    local fs = row:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- Creates missing row parts (also on rows created by an older copy) and lays out all columns.
local function SetupOverviewRow(row)
    if not row.lib then row.lib = CreateColumnText(row, "GameFontHighlightSmall") end
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row, "LEFT", COL_NAME_X, 0)
    row.name:SetWidth(COL_NAME_W)
    row.version:ClearAllPoints()
    row.version:SetPoint("LEFT", row, "LEFT", COL_VERSION_X, 0)
    row.version:SetWidth(COL_VERSION_W)
    row.lib:ClearAllPoints()
    row.lib:SetPoint("LEFT", row, "LEFT", COL_LIB_X, 0)
    row.lib:SetWidth(COL_LIB_W)
    row.status:ClearAllPoints()
    row.status:SetPoint("LEFT", row, "LEFT", COL_STATUS_X, 0)
    row.status:SetPoint("RIGHT", row.open, "LEFT", -8, 0)
end

local function CreateOverviewRow(content)
    local row = CreateFrame("Frame", nil, content)
    row:SetHeight(OVERVIEW_ROW_HEIGHT)
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints(row)
    row.stripe:SetColorTexture(1, 1, 1, 0.04)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.name = CreateColumnText(row, "GameFontHighlight")
    row.version = CreateColumnText(row, "GameFontHighlightSmall")
    row.open = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.open:SetSize(90, 22)
    row.open:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.status = CreateColumnText(row, "GameFontHighlightSmall")
    return row
end

-- Parts added in later MINORs (Lib header, footer) are retrofitted onto existing content.
local function EnsureOverviewParts(content)
    if not content.lpLibHeader then
        local header = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        header:SetText(L.COL_LIB)
        content.lpLibHeader = header
    end
    content.lpLibHeader:ClearAllPoints()
    content.lpLibHeader:SetPoint("TOPLEFT", content, "TOPLEFT", 16 + COL_LIB_X, OVERVIEW_LIST_TOP + 16)
    if type(content.lpHeaders) == "table" then
        local function Place(header, x)
            if header then
                header:ClearAllPoints()
                header:SetPoint("TOPLEFT", content, "TOPLEFT", 16 + x, OVERVIEW_LIST_TOP + 16)
            end
        end
        Place(content.lpHeaders.addon, COL_NAME_X)
        Place(content.lpHeaders.version, COL_VERSION_X)
        Place(content.lpHeaders.status, COL_STATUS_X)
    end
    if not content.lpFooter then
        local footer = {}
        for i = 1, 2 do
            local fs = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(true)
            footer[i] = fs
        end
        content.lpFooter = footer
    end
end

local function StringHeight(fs, fallback)
    local height = fs:GetStringHeight()
    if IsSecret(height) or type(height) ~= "number" or height <= 0 then return fallback end
    return height
end

local function RefreshOverview()
    local frame = LP.frames.overview
    local content = frame and frame.lpContent
    if not content then return end
    EnsureOverviewParts(content)

    local diag = BuildDiagnostics()
    local libByIndex = {}
    for index, info in ipairs(diag.addons) do libByIndex[index] = info.libMinor end

    local y = OVERVIEW_LIST_TOP
    for index, id in ipairs(LP.order) do
        local entry = LP.entries[id]
        local row = content.lpRows[index]
        if not row then
            row = CreateOverviewRow(content)
            content.lpRows[index] = row
        end
        SetupOverviewRow(row)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", content, "TOPLEFT", 16, y)
        row:SetPoint("TOPRIGHT", content, "TOPRIGHT", -16, y)
        row.stripe:SetShown(index % 2 == 1)
        row.icon:SetTexture(entry.info.icon)
        row.name:SetText(entry.info.name)
        row.version:SetText(GetVersion(entry) or "-")
        row.lib:SetText(LibText(libByIndex[index]))
        row.status:SetText(GetStatus(entry) or "")
        row.open:SetText(L.OPEN)
        row.open:SetScript("OnClick", function() CallOnClick(entry, "LeftButton") end)
        row:Show()
        y = y - OVERVIEW_ROW_HEIGHT
    end
    for index = #LP.order + 1, #content.lpRows do
        content.lpRows[index]:Hide()
    end

    content.lpEmpty:SetShown(#LP.order == 0)
    if #LP.order == 0 then y = y - 24 end

    local check = content.lpMinimapCheck
    check:ClearAllPoints()
    check:SetPoint("TOPLEFT", content, "TOPLEFT", 16, y - 12)
    check:SetChecked(not MinimapState().hide)
    if LP.frames.minimap then check:Enable() else check:Disable() end
    y = y - 12 - 26 - 8

    -- footer: active copy and, if any, copies of addons that are not registered
    local style = LP.Style
    local hint = type(style) == "table" and type(style.colors) == "table" and style.colors.hint
    local texts = { ActiveLine(diag), OtherCopiesLine(diag) }
    for i, fs in ipairs(content.lpFooter) do
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", content, "TOPLEFT", 16, y)
        fs:SetPoint("TOPRIGHT", content, "TOPRIGHT", -16, y)
        if type(hint) == "table" then fs:SetTextColor(hint[1], hint[2], hint[3], hint[4] or 1) end
        if texts[i] then
            fs:SetText(texts[i])
            fs:Show()
            y = y - StringHeight(fs, 12) - 2
        else
            fs:SetText("")
            fs:Hide()
        end
    end

    -- the standalone window grows with its content (own frame, the size is never a secret value)
    if frame.lpStandalone then
        frame:SetSize(OVERVIEW_STANDALONE_WIDTH, math.max(OVERVIEW_STANDALONE_MIN_HEIGHT, 16 - y))
    end

    content.lpEmblem:SetTexture(EmblemTexture())
end

local function BuildOverviewContent(frame)
    local content = CreateFrame("Frame", nil, frame)
    content:SetAllPoints(frame)
    content.lpRows = {}
    frame.lpContent = content

    local emblem = content:CreateTexture(nil, "ARTWORK")
    emblem:SetSize(64, 64)
    emblem:SetPoint("TOPLEFT", content, "TOPLEFT", 16, -16)
    content.lpEmblem = emblem

    local title = content:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", emblem, "TOPRIGHT", 12, -8)
    title:SetText(L.TITLE)

    local desc = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    desc:SetText(L.DESC)

    -- positioned by EnsureOverviewParts (together with the Lib header and the footer)
    local function Header(text)
        local header = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        header:SetText(text)
        return header
    end
    content.lpHeaders = {
        addon = Header(L.COL_ADDON),
        version = Header(L.COL_VERSION),
        status = Header(L.COL_STATUS),
    }

    local empty = content:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("TOPLEFT", content, "TOPLEFT", 24, OVERVIEW_LIST_TOP - 4)
    empty:SetText(L.NO_ADDONS)
    content.lpEmpty = empty

    local check = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    local label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", check, "RIGHT", 4, 0)
    label:SetText(L.SHOW_MINIMAP)
    check:SetScript("OnClick", function(self)
        LP:SetMinimapHidden(not self:GetChecked())
    end)
    content.lpMinimapCheck = check
    EnsureOverviewParts(content)
end

local function EnsureOverview()
    local frame = LP.frames.overview
    if not frame then
        frame = CreateFrame("Frame", "LibPardonaOverview", nil)
        frame:Hide()
        LP.frames.overview = frame
    end
    if frame.lpMinor ~= MINOR then
        if frame.lpContent then frame.lpContent:Hide() end
        BuildOverviewContent(frame)
        frame.lpMinor = MINOR
    end
    frame:SetScript("OnShow", RefreshOverview)
    -- optional canvas callbacks of the Settings panel
    frame.OnCommit = function() end
    frame.OnDefault = function() end
    frame.OnRefresh = RefreshOverview
    return frame
end

local function ToggleStandaloneOverview()
    local frame = EnsureOverview()
    if not frame.lpStandalone then
        frame.lpStandalone = true
        frame:SetParent(UIParent)
        frame:SetSize(OVERVIEW_STANDALONE_WIDTH, OVERVIEW_STANDALONE_MIN_HEIGHT)
        frame:SetPoint("CENTER", UIParent, "CENTER")
        frame:SetFrameStrata("DIALOG")
        frame:SetClampedToScreen(true)
        frame:SetMovable(true)
        frame:EnableMouse(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
        StyleOwnFrame(frame)
        local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
        AddSpecialFrame("LibPardonaOverview")
    end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

---------------------------------------------------------------------------
-- Settings category
---------------------------------------------------------------------------
local function EnsureCategory()
    if LP.category then return LP.category end
    if not SettingsAvailable() then return nil end
    local frame = EnsureOverview()
    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, frame, L.TITLE)
    if not ok or not category then return nil end
    if not pcall(Settings.RegisterAddOnCategory, category) then return nil end
    LP.category = category
    return category
end

local function RegisterSubcategory(apiName, id, ...)
    if type(id) ~= "string" or id == "" then
        error(MAJOR .. ": id must be a non-empty string", 3)
    end
    local existing = LP.subcategories[id]
    if existing then return existing.category, existing.layout end
    local parent = EnsureCategory()
    if not parent or type(Settings[apiName]) ~= "function" then return nil end
    local ok, category, layout = pcall(Settings[apiName], parent, ...)
    if not ok or not category then return nil end
    LP.subcategories[id] = { category = category, layout = layout }
    return category, layout
end

---------------------------------------------------------------------------
-- Minimap button (layout as Mainline LibDBIcon)
---------------------------------------------------------------------------
local function SetIconPressed(button, pressed)
    local icon = button.lpIcon
    icon:ClearAllPoints()
    if pressed then
        icon:SetPoint("CENTER", button, "CENTER", 1, -1)
        icon:SetVertexColor(0.75, 0.75, 0.75)
    else
        icon:SetPoint("CENTER", button, "CENTER")
        icon:SetVertexColor(1, 1, 1)
    end
end

local function UpdateMinimapButton()
    local button = LP.frames.minimap
    if not button then return end
    if not LP.synced or #LP.order == 0 then
        button:Hide()
        return
    end
    local state = MinimapState()
    -- the minimap size may be a secret value: then the button is not moved, but hide/show still applies
    local mapW, mapH = Minimap:GetWidth(), Minimap:GetHeight()
    if not IsSecret(mapW) and not IsSecret(mapH) and type(mapW) == "number" and type(mapH) == "number" then
        local rad = math.rad(state.angle)
        local x, y = math.cos(rad), math.sin(rad)
        local w = mapW / 2 + RADIUS_OFFSET
        local h = mapH / 2 + RADIUS_OFFSET
        local shape = (type(GetMinimapShape) == "function") and GetMinimapShape() or "ROUND"
        if not IsSecret(shape) and shape == "SQUARE" then
            local dw, dh = math.sqrt(2 * w * w) - 10, math.sqrt(2 * h * h) - 10
            x = math.max(-w, math.min(x * dw, w))
            y = math.max(-h, math.min(y * dh, h))
        else
            x, y = x * w, y * h
        end
        button:ClearAllPoints()
        button:SetPoint("CENTER", Minimap, "CENTER", x, y)
    end
    button.lpIcon:SetTexture(MinimapTexture())
    if state.hide then button:Hide() else button:Show() end
end

local function DragUpdate()
    if type(GetCursorPosition) ~= "function" then return end
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    local values = { mx, my, px, py, scale }
    for i = 1, 5 do
        if IsSecret(values[i]) or type(values[i]) ~= "number" then return end
    end
    if scale == 0 then return end
    WriteMinimap("angle", math.deg(math.atan2(py / scale - my, px / scale - mx)) % 360)
    UpdateMinimapButton()
end

local function EnsureMinimapButton()
    if type(Minimap) ~= "table" then return nil end
    local button = LP.frames.minimap
    if not button then
        button = CreateFrame("Button", "LibPardonaMinimapButton", Minimap)
        button:SetSize(31, 31)
        button:SetFrameStrata("MEDIUM")
        button:SetFrameLevel(8)
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        button:RegisterForDrag("LeftButton")
        button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

        local function RoundMask(texture)
            local mask = button:CreateMaskTexture()
            mask:SetTexture(MASK_TEXTURE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(texture)
            texture:AddMaskTexture(mask)
        end

        local background = button:CreateTexture(nil, "BACKGROUND")
        background:SetSize(24, 24)
        background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
        background:SetPoint("CENTER", button, "CENTER")
        RoundMask(background)

        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetSize(18, 18)
        icon:SetPoint("CENTER", button, "CENTER")
        RoundMask(icon)
        button.lpIcon = icon

        local border = button:CreateTexture(nil, "OVERLAY")
        border:SetSize(50, 50)
        border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
        border:SetPoint("TOPLEFT", button, "TOPLEFT")

        button:Hide()
        LP.frames.minimap = button
    end

    -- scripts are (re)assigned so that a newer MINOR takes over an existing button
    button:SetScript("OnMouseDown", function(self) SetIconPressed(self, true) end)
    button:SetScript("OnMouseUp", function(self) SetIconPressed(self, false) end)
    button:SetScript("OnClick", function(self, mouseButton) HandleClick(self, mouseButton) end)
    button:SetScript("OnEnter", function(self) ShowTooltip(self, "minimap") end)
    button:SetScript("OnLeave", function(self) HideTooltip(self) end)
    button:SetScript("OnDragStart", function(self)
        HideMenu()
        HideTooltip(self)
        self:SetScript("OnUpdate", DragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        SetIconPressed(self, false)
        LP:RefreshStatus()
    end)
    button:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
        SetIconPressed(self, false)
    end)
    button:SetScript("OnUpdate", nil)
    return button
end

---------------------------------------------------------------------------
-- Addon compartment
---------------------------------------------------------------------------
-- The compartment keeps the registered closures, so they dispatch through LP and
-- always reach the code of the newest MINOR.
function LP:_CompartmentClick(_, inputData)
    local buttonName = (type(inputData) == "table" and inputData.buttonName) or "LeftButton"
    HandleClick(AddonCompartmentFrame, buttonName)
end

function LP:_CompartmentEnter(owner)
    if type(owner) ~= "table" or type(owner.GetCenter) ~= "function" then owner = AddonCompartmentFrame end
    ShowTooltip(owner, "launcher")
end

function LP:_CompartmentLeave()
    if type(GameTooltip) == "table" then GameTooltip:Hide() end
end

local function EnsureCompartment()
    if LP.compartmentRegistered then return end
    local compartment = AddonCompartmentFrame
    if type(compartment) ~= "table" or type(compartment.RegisterAddon) ~= "function" then return end
    local data = {
        text = L.TITLE,
        icon = EmblemTexture(),
        notCheckable = true,
        registerForAnyClick = true,
        func = function(...) LP:_CompartmentClick(...) end,
        funcOnEnter = function(...) LP:_CompartmentEnter(...) end,
        funcOnLeave = function(...) LP:_CompartmentLeave(...) end,
    }
    local ok = pcall(compartment.RegisterAddon, compartment, data)
    if ok then
        LP.compartmentRegistered = true
        LP.compartmentData = data
    end
end

---------------------------------------------------------------------------
-- LibDataBroker launcher (only if LibDataBroker-1.1 is loaded by someone else)
---------------------------------------------------------------------------
local function BrokerText()
    local parts = {}
    for _, id in ipairs(LP.order) do
        local status = GetStatus(LP.entries[id])
        if status then parts[#parts + 1] = status end
    end
    if #parts == 0 then return L.TITLE end
    return table.concat(parts, " | ")
end

local function EnsureLDB()
    local ldb = LibStub("LibDataBroker-1.1", true)
    if not ldb then return end
    local obj = LP.ldbObject
    if not obj then
        local ok, created = pcall(ldb.NewDataObject, ldb, "Pardona", {
            type = "launcher",
            label = L.TITLE,
            icon = MinimapTexture(),
            text = L.TITLE,
        })
        if not ok or not created then return end
        obj = created
        LP.ldbObject = obj
    end
    obj.icon = MinimapTexture()
    obj.OnClick = function(frame, button) HandleClick(frame, button) end
    obj.OnTooltipShow = function(tooltip) FillTooltip(tooltip, "launcher") end
end

---------------------------------------------------------------------------
-- Texture refresh of already created elements (an addon with info.addon may register later)
---------------------------------------------------------------------------
local function UpdateTextures()
    local button = LP.frames.minimap
    if button and button.lpIcon then button.lpIcon:SetTexture(MinimapTexture()) end
    local overview = LP.frames.overview
    local content = overview and overview.lpContent
    if content and content.lpEmblem then content.lpEmblem:SetTexture(EmblemTexture()) end
    if LP.ldbObject then LP.ldbObject.icon = MinimapTexture() end
    if LP.compartmentData then LP.compartmentData.icon = EmblemTexture() end
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------
function LP:RegisterAddon(id, info)
    if type(id) ~= "string" or id == "" then error(MAJOR .. ": id must be a non-empty string", 2) end
    if type(info) ~= "table" then error(MAJOR .. ": info must be a table", 2) end
    if type(info.name) ~= "string" then error(MAJOR .. ": info.name must be a string", 2) end
    if type(info.icon) ~= "string" and type(info.icon) ~= "number" then error(MAJOR .. ": info.icon must be a texture path", 2) end
    if type(info.onClick) ~= "function" then error(MAJOR .. ": info.onClick must be a function", 2) end
    if type(info.db) ~= "table" then error(MAJOR .. ": info.db must be a table", 2) end
    if info.status ~= nil and type(info.status) ~= "function" then error(MAJOR .. ": info.status must be a function", 2) end
    if info.migrate ~= nil and type(info.migrate) ~= "function" then error(MAJOR .. ": info.migrate must be a function", 2) end
    if info.addon ~= nil and type(info.addon) ~= "string" then error(MAJOR .. ": info.addon must be a string", 2) end
    -- info.menu (function or list of entries) is optional; any other type is ignored by CollectMenu

    local entry = self.entries[id]
    if not entry then
        entry = { id = id }
        self.entries[id] = entry
        table.insert(self.order, id)
    end
    entry.info = info
    entry.addon = info.addon

    EnsureCategory()
    EnsureMinimapButton()
    if self.loggedIn then
        EnsureCompartment()
        SyncAll()
        EnsureLDB()
        UpdateMinimapButton()
    end
    UpdateTextures()
    self:RefreshStatus()
    return true
end

function LP:GetSettingsCategory()
    return EnsureCategory()
end

function LP:RegisterSettingsCanvas(id, frame, name)
    if type(frame) ~= "table" then error(MAJOR .. ": frame must be a frame", 2) end
    return RegisterSubcategory("RegisterCanvasLayoutSubcategory", id, frame, name or id)
end

function LP:RegisterSettingsVertical(id, name)
    return RegisterSubcategory("RegisterVerticalLayoutSubcategory", id, name or id)
end

-- Opens the addon's subcategory (id) or the overview (nil). Returns true if something opened.
function LP:OpenSettings(id)
    HideMenu()
    local category
    if id ~= nil then
        local sub = self.subcategories[id]
        category = sub and sub.category
    end
    category = category or EnsureCategory()
    if category then
        if type(Settings) == "table" and type(Settings.OpenToCategory) == "function" then
            local okId, categoryID = pcall(category.GetID, category)
            if okId and categoryID and pcall(Settings.OpenToCategory, categoryID) then return true end
        end
        return false
    end
    if id == nil then
        ToggleStandaloneOverview()
        return true
    end
    return false
end

-- Writes hide into every registered db (changed = time()) and updates button, overview and tooltip.
-- Returns the new hidden state.
function LP:SetMinimapHidden(hide)
    if IsSecret(hide) then error(MAJOR .. ": hide must not be a secret value", 2) end
    hide = hide and true or false
    WriteMinimap("hide", hide)
    self:RefreshStatus()
    return self:IsMinimapHidden()
end

function LP:IsMinimapHidden()
    return MinimapState().hide == true
end

function LP:ToggleMinimap()
    return self:SetMinimapHidden(not self:IsMinimapHidden())
end

-- Re-anchors the shared minimap button (follows GetMinimapShape(), including "SQUARE").
function LP:RefreshMinimapButton()
    UpdateMinimapButton()
end

-- New table on every call: active copy, registered addons with their library MINOR, recorded copies.
function LP:GetDiagnostics()
    return BuildDiagnostics()
end

-- /pardona: diagnostics in the chat; "/pardona show" opens the overview.
function LP:_Slash(msg)
    local command = ""
    if not IsSecret(msg) and type(msg) == "string" then command = msg:match("^%s*(.-)%s*$"):lower() end
    if command == "show" then
        self:OpenSettings()
    else
        PrintDiagnostics()
    end
end

-- Applies the panel style to the library's own windows (menu, standalone overview).
function LP:_StyleOwnFrames()
    local menu = self.frames.menu
    if menu then StyleOwnFrame(menu) end
    local overview = self.frames.overview
    if overview and overview.lpStandalone then StyleOwnFrame(overview) end
end

function LP:RefreshStatus()
    local overview = self.frames.overview
    if overview and overview:IsVisible() then RefreshOverview() end
    UpdateMinimapButton()
    local button = self.frames.minimap
    if button and type(GameTooltip) == "table" and GameTooltip:GetOwner() == button then
        if button:IsShown() then ShowTooltip(button, "minimap") else GameTooltip:Hide() end
    end
    local menu = self.frames.menu
    if button and menu and menu.lpOwner == button and not button:IsShown() then menu:Hide() end
    if self.ldbObject then self.ldbObject.text = BrokerText() end
end

---------------------------------------------------------------------------
-- Login and upgrade handling
---------------------------------------------------------------------------
local function OnLogin()
    LP.loggedIn = true
    SyncAll()
    EnsureMinimapButton()
    EnsureCompartment()
    EnsureLDB()
    UpdateTextures()
    LP:RefreshStatus()
end

local events = LP.frames.events
if not events then
    events = CreateFrame("Frame")
    LP.frames.events = events
end
events:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        SafeUnregisterEvent(self, "PLAYER_LOGIN")
        OnLogin()
    end
end)

-- Installed once (marker in LP.hooks); the hook dispatches through LP, so it always runs the
-- code of the newest MINOR.
if not LP.hooks.minimapSize and type(Minimap) == "table" and type(Minimap.HookScript) == "function" then
    if pcall(Minimap.HookScript, Minimap, "OnSizeChanged", function() LP:RefreshMinimapButton() end) then
        LP.hooks.minimapSize = true
    end
end

if not LP.loggedIn then
    if type(IsLoggedIn) == "function" and IsLoggedIn() then
        OnLogin()
    else
        SafeRegisterEvent(events, "PLAYER_LOGIN")
    end
end

-- Set again by every winning copy; the handler dispatches through LP, so it always runs the newest MINOR.
if type(SlashCmdList) == "table" then
    SLASH_PARDONA1 = "/pardona"
    SlashCmdList.PARDONA = function(msg) LP:_Slash(msg) end
end

-- A newer MINOR takes over frames created by an older copy.
if oldMinor then
    -- MINOR 1/2 guessed entry.addon from debugstack (or fell back to the id); only info.addon counts now.
    for _, id in ipairs(LP.order) do
        local entry = LP.entries[id]
        if entry and type(entry.info) == "table" then
            entry.addon = type(entry.info.addon) == "string" and entry.info.addon or nil
        end
    end
    -- MINOR 1/2 did not keep the compartment data table; find it so its icon can be updated.
    if LP.compartmentRegistered and not LP.compartmentData and type(AddonCompartmentFrame) == "table" then
        local registered = AddonCompartmentFrame.registeredAddons
        if type(registered) == "table" then
            for _, data in ipairs(registered) do
                if type(data) == "table" and not IsSecret(data.text) and data.text == L.TITLE then
                    LP.compartmentData = data
                    break
                end
            end
        end
    end
    if LP.frames.menu then EnsureMenu() end
    if LP.frames.overview then EnsureOverview() end
    -- Removes backdrops of older MINORs now; the panel style itself follows as soon as the
    -- Style.lua of this MINOR is loaded (it calls LP:_StyleOwnFrames() at its end).
    LP:_StyleOwnFrames()
    if #LP.order > 0 then EnsureMinimapButton() end
    if LP.loggedIn then EnsureLDB() end
    UpdateTextures()
    if LP.loggedIn then LP:RefreshStatus() end
end
