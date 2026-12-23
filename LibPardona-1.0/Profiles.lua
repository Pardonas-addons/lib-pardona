-- LibPardona-1.0 – Profiles (named settings profiles for Pardona addons)
-- Loaded by lib-pardona.xml after Style.lua. A separate file keeps every chunk below the Lua 5.1
-- limits of 200 locals and 60 upvalues per function.
-- Only the copy that has just taken over the library runs this file, and only once.
-- License: MIT

local PROFILES_FILE_MINOR = 8 -- always equal to MINOR in LibPardona-1.0.lua and STYLE_FILE_MINOR
local LP = LibStub and LibStub("LibPardona-1.0", true)
if not LP or LP.minor ~= PROFILES_FILE_MINOR or LP.profilesLoadedMinor == PROFILES_FILE_MINOR then return end
LP.profilesLoadedMinor = PROFILES_FILE_MINOR

LP.PROFILES_VERSION = 1

---------------------------------------------------------------------------
-- Persistent state (kept across upgrades to a newer MINOR)
---------------------------------------------------------------------------
LP.profileRegs = LP.profileRegs or {}       -- id -> { opts, store, charKey, current, chosen }
LP.profilePending = LP.profilePending or {} -- id -> { action, arg, system } (queued during combat)
LP.profilePanels = LP.profilePanels or {}   -- id -> list of panels
LP.frames = LP.frames or {}                 -- profileEvents, profileList, profileConfirm

local regs = LP.profileRegs
local pending = LP.profilePending
local panels = LP.profilePanels

local MAJOR = "LibPardona-1.0"
local DEFAULT_NAME = "Default"
local MAX_NAME_LENGTH = 48
local CHAT_PREFIX = "|cffd9ad40Pardona:|r"

---------------------------------------------------------------------------
-- Locale
---------------------------------------------------------------------------
local L = {
    PROFILE_TITLE = "Profiles",
    PROFILE_DESC = "Switch between named profiles, e.g. one for your main and one for your alts. All characters use \"Default\" unless you choose another profile.",
    PROFILE_CURRENT = "Current profile",
    PROFILE_NEW = "New profile",
    PROFILE_CREATE = "Create",
    PROFILE_NEW_MARK = "(new)",
    PROFILE_COPY = "Copy from",
    PROFILE_DELETE = "Delete a profile",
    PROFILE_RESET = "Reset profile",
    PROFILE_NONE = "(none)",
    PROFILE_CHOOSE = "Choose a profile",
    PROFILE_NO_OTHERS = "No other profiles",
    PROFILE_CONFIRM_DELETE = "Delete profile \"%s\"?",
    PROFILE_CONFIRM_RESET = "Reset profile \"%s\" to the default settings?",
    PROFILE_YES = "Yes",
    PROFILE_CANCEL = "Cancel",
    PROFILE_QUEUED = "%s: the profile change will be applied after combat.",
    PROFILE_APPLIED = "%s: profile \"%s\" is active.",
    PROFILE_ERR_NAME = "Invalid profile name.",
    PROFILE_ERR_ACTIVE = "The active profile cannot be deleted.",
    PROFILE_ERR_NOT_FOUND = "Profile \"%s\" does not exist.",
    PROFILE_ERR_SAME = "Choose a different profile.",
    PROFILE_ERR_BLOCKED = "Profiles cannot be changed right now.",
}

if type(GetLocale) == "function" and GetLocale() == "deDE" then
    L.PROFILE_TITLE = "Profile"
    L.PROFILE_DESC = "Wechsle zwischen benannten Profilen, z. B. eines für deinen Main und eines für Twinks. Alle Charaktere nutzen „Default“, solange du kein anderes Profil wählst."
    L.PROFILE_CURRENT = "Aktuelles Profil"
    L.PROFILE_NEW = "Neues Profil"
    L.PROFILE_CREATE = "Anlegen"
    L.PROFILE_NEW_MARK = "(neu)"
    L.PROFILE_COPY = "Kopieren von"
    L.PROFILE_DELETE = "Profil löschen"
    L.PROFILE_RESET = "Profil zurücksetzen"
    L.PROFILE_NONE = "(keine)"
    L.PROFILE_CHOOSE = "Profil wählen"
    L.PROFILE_NO_OTHERS = "Keine anderen Profile"
    L.PROFILE_CONFIRM_DELETE = "Profil „%s“ löschen?"
    L.PROFILE_CONFIRM_RESET = "Profil „%s“ auf die Standardwerte zurücksetzen?"
    L.PROFILE_YES = "Ja"
    L.PROFILE_CANCEL = "Abbrechen"
    L.PROFILE_QUEUED = "%s: Die Profiländerung wird nach dem Kampf ausgeführt."
    L.PROFILE_APPLIED = "%s: Profil „%s“ ist aktiv."
    L.PROFILE_ERR_NAME = "Ungültiger Profilname."
    L.PROFILE_ERR_ACTIVE = "Das aktive Profil kann nicht gelöscht werden."
    L.PROFILE_ERR_NOT_FOUND = "Profil „%s“ gibt es nicht."
    L.PROFILE_ERR_SAME = "Wähle ein anderes Profil."
    L.PROFILE_ERR_BLOCKED = "Profile können gerade nicht geändert werden."
end

---------------------------------------------------------------------------
-- Small helpers (local copies; no new globals)
---------------------------------------------------------------------------
local function ReportError(err)
    if type(geterrorhandler) == "function" then
        local handler = geterrorhandler()
        if type(handler) == "function" then handler(err) end
    end
end

local function IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) == true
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

-- Escape closes all open special frames at once, including the options window. The profile list and
-- the confirmation handle Escape themselves; entries left behind by an earlier copy are removed.
local function RemoveSpecialFrame(name)
    if type(UISpecialFrames) ~= "table" then return end
    for index = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[index] == name then table.remove(UISpecialFrames, index) end
    end
end
RemoveSpecialFrame("LibPardonaProfileList")
RemoveSpecialFrame("LibPardonaProfileConfirm")

-- A secret answer counts as combat: onChange must never run during combat lockdown.
local function InCombat()
    if type(InCombatLockdown) ~= "function" then return false end
    local ok, inCombat = pcall(InCombatLockdown)
    if not ok then return false end
    if IsSecret(inCombat) then return true end
    return inCombat and true or false
end

-- SetPropagateKeyboardInput is protected in combat: never touched there, otherwise always via pcall.
local function SetPropagate(frame, propagate)
    if InCombat() or type(frame.SetPropagateKeyboardInput) ~= "function" then return end
    if pcall(frame.SetPropagateKeyboardInput, frame, propagate) then frame.lpPropagate = propagate end
end

-- OnShow: all keys are passed on. If that cannot be set (first shown in combat, or shown in combat
-- after Escape has closed the frame), the frame gets no keyboard input, so it never blocks keys.
local function PrepareKeyboard(frame)
    SetPropagate(frame, true)
    pcall(frame.EnableKeyboard, frame, frame.lpPropagate == true)
end

-- OnKeyDown: Escape closes only this frame, every other key is passed on.
local function HandleKeyDown(frame, key)
    if not IsSecret(key) and key == "ESCAPE" then
        SetPropagate(frame, false)
        frame:Hide()
    else
        SetPropagate(frame, true)
    end
end

local function Chat(text)
    print(CHAT_PREFIX .. " " .. text)
end

-- Non-empty, non-secret string result number index of fn(...), or nil (also if fn does not exist).
local function SafeStringAt(index, fn, ...)
    if type(fn) ~= "function" then return nil end
    local results = { pcall(fn, ...) }
    local value = results[index + 1]
    if not results[1] or IsSecret(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end

local function SafeString(fn, ...)
    return SafeStringAt(1, fn, ...)
end

-- Realm name, or nil if it is not available or empty (WoW Forever has no realms and returns "").
local function RealmName()
    return SafeString(GetRealmName) or SafeString(GetNormalizedRealmName)
end

-- "<Character> - <Realm>"; without a realm "<First name> <Last name>" (UnitFullName in WoW Forever),
-- otherwise only the name. nil while the name is not available.
local function CharKey()
    local name = SafeString(UnitName, "player")
    if not name then return nil end
    local realm = RealmName()
    if realm then return name .. " - " .. realm end
    local lastName = SafeStringAt(2, UnitFullName, "player")
    if lastName then return (SafeStringAt(1, UnitFullName, "player") or name) .. " " .. lastName end
    return name
end

local function AddonName(id)
    local entry = type(LP.entries) == "table" and LP.entries[id]
    local name = entry and type(entry.info) == "table" and entry.info.name
    if not IsSecret(name) and type(name) == "string" and name ~= "" then return name end
    return id
end

-- Trimmed name, or nil if it is secret, empty or longer than MAX_NAME_LENGTH characters.
local function NormalizeName(name)
    if IsSecret(name) or type(name) ~= "string" then return nil end
    name = name:match("^%s*(.-)%s*$")
    if name == "" then return nil end
    -- characters, not bytes (UTF-8 continuation bytes are not counted)
    if #name:gsub("[\128-\191]", "") > MAX_NAME_LENGTH then return nil end
    return name
end

---------------------------------------------------------------------------
-- Tables: deep copy, fill, wipe
---------------------------------------------------------------------------
local function DeepCopy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local copy = {}
    seen[value] = copy
    for key, item in pairs(value) do copy[DeepCopy(key, seen)] = DeepCopy(item, seen) end
    return copy
end

-- Adds only keys of defaults that are nil in target (deep copies); nested tables follow the same
-- rule. Existing values are never overwritten and no other keys are created.
local function Fill(target, defaults, seen)
    if type(target) ~= "table" or type(defaults) ~= "table" then return end
    seen = seen or {}
    if seen[defaults] then return end
    seen[defaults] = true
    for key, value in pairs(defaults) do
        local current = target[key]
        if current == nil then
            target[key] = DeepCopy(value)
        elseif type(current) == "table" and type(value) == "table" then
            Fill(current, value, seen)
        end
    end
end

-- Empties t in place (the table identity is kept, so references held by the addon stay valid).
local function Wipe(t)
    local keys = {}
    for key in pairs(t) do keys[#keys + 1] = key end
    for _, key in ipairs(keys) do t[key] = nil end
end

---------------------------------------------------------------------------
-- Stored data
---------------------------------------------------------------------------
-- store.profileData = { profiles = { [name] = table }, profileKeys = { [charKey] = name }, migrated }
local function EnsureData(store)
    local data = store.profileData
    if type(data) ~= "table" then
        data = {}
        store.profileData = data
    end
    if type(data.profiles) ~= "table" then data.profiles = {} end
    if type(data.profileKeys) ~= "table" then data.profileKeys = {} end
    return data
end

-- The profile table of name; created (empty, then filled) if it is missing.
local function EnsureProfile(reg, data, name)
    local profile = data.profiles[name]
    if type(profile) ~= "table" then
        profile = {}
        data.profiles[name] = profile
        Fill(profile, reg.opts.defaults)
    end
    return profile
end

-- Name stored for the character, or "Default" (unknown character, missing entry or missing profile).
local function ResolveName(reg, data)
    local key = reg.charKey
    local name = key and data.profileKeys[key]
    if type(name) == "string" and type(data.profiles[name]) == "table" then return name end
    return DEFAULT_NAME
end

local function SortedNames(data)
    local list = {}
    for name, profile in pairs(data.profiles) do
        if type(name) == "string" and type(profile) == "table" then list[#list + 1] = name end
    end
    table.sort(list)
    return list
end

-- First registration of a store: "Default" is created and migrate(profile) runs once.
local function Migrate(reg, data)
    if data.migrated then return end
    local profile = data.profiles[DEFAULT_NAME]
    if type(profile) ~= "table" then
        profile = {}
        data.profiles[DEFAULT_NAME] = profile
    end
    local migrate = reg.opts.migrate
    if type(migrate) == "function" then
        local ok, err = pcall(migrate, profile)
        if ok then
            data.migrated = true
        else
            ReportError(err)
        end
    else
        data.migrated = true
    end
    Fill(profile, reg.opts.defaults)
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------
-- true, or false and a localized message. Errors and secret answers block.
local function AskCanChange(reg, reason)
    local fn = reg.opts.canChange
    if type(fn) ~= "function" then return true end
    local ok, allowed, message = pcall(fn, reason)
    if not ok then
        ReportError(allowed)
        return false, L.PROFILE_ERR_BLOCKED
    end
    if not IsSecret(allowed) and allowed ~= false then return true end
    if IsSecret(message) or type(message) ~= "string" or message == "" then message = L.PROFILE_ERR_BLOCKED end
    return false, message
end

local function CallOnChange(reg, profile, name, reason)
    local fn = reg.opts.onChange
    if type(fn) ~= "function" then return end
    local ok, err = pcall(fn, profile, name, reason)
    if not ok then ReportError(err) end
end

local function ClearPanelMessages(id)
    local list = panels[id]
    if type(list) ~= "table" then return end
    for _, panel in ipairs(list) do panel.lpMessageText = nil end
end

-- Runs a switch / copy / reset now. Never called during combat lockdown.
-- Returns true, or false and a localized message.
local function Execute(id, reg, action, arg)
    local data = EnsureData(reg.store)
    local defaults = reg.opts.defaults
    local name = reg.current
    if action == "switch" then
        name = arg
        Fill(EnsureProfile(reg, data, name), defaults)
        reg.current = name
        if reg.charKey then
            data.profileKeys[reg.charKey] = name
        else
            reg.chosen = true
        end
    elseif action == "copy" then
        if arg == name then return false, L.PROFILE_ERR_SAME end
        local source = data.profiles[arg]
        if type(source) ~= "table" then return false, L.PROFILE_ERR_NOT_FOUND:format(tostring(arg)) end
        local copy = DeepCopy(source)
        local target = EnsureProfile(reg, data, name)
        Wipe(target)
        for key, value in pairs(copy) do target[key] = value end
        Fill(target, defaults)
    elseif action == "reset" then
        local target = EnsureProfile(reg, data, name)
        Wipe(target)
        Fill(target, defaults)
    else
        return false, L.PROFILE_ERR_BLOCKED
    end
    CallOnChange(reg, data.profiles[name], name, action)
    ClearPanelMessages(id)
    LP:_RefreshProfilePanels(id)
    return true
end

-- Shared path of SetProfile, CopyProfile and ResetProfile (arg already validated).
local function Request(id, reg, action, arg)
    local allowed, message = AskCanChange(reg, action)
    if not allowed then return false, message end
    if InCombat() then
        pending[id] = { action = action, arg = arg }
        Chat(L.PROFILE_QUEUED:format(AddonName(id)))
        return "queued"
    end
    pending[id] = nil
    return Execute(id, reg, action, arg)
end

local function ValidateRegisterArgs(id, opts)
    if IsSecret(id) or type(id) ~= "string" or id == "" then error(MAJOR .. ": id must be a non-empty string", 3) end
    if type(LP.entries) ~= "table" or not LP.entries[id] then
        error(MAJOR .. ": RegisterProfiles needs LP:RegisterAddon(\"" .. id .. "\", ...) first", 3)
    end
    if type(opts) ~= "table" then error(MAJOR .. ": opts must be a table", 3) end
    if type(opts.store) ~= "table" then error(MAJOR .. ": opts.store must be a table", 3) end
    if type(opts.defaults) ~= "table" then error(MAJOR .. ": opts.defaults must be a table", 3) end
    for _, field in ipairs({ "migrate", "onChange", "canChange" }) do
        if opts[field] ~= nil and type(opts[field]) ~= "function" then
            error(MAJOR .. ": opts." .. field .. " must be a function", 3)
        end
    end
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------
function LP:RegisterProfiles(id, opts)
    ValidateRegisterArgs(id, opts)
    local reg = regs[id]
    if reg and reg.store == opts.store then
        reg.opts = opts
        return self:GetProfile(id)
    end
    reg = { opts = opts, store = opts.store, charKey = CharKey() }
    regs[id] = reg
    local data = EnsureData(reg.store)
    Migrate(reg, data)
    local name = ResolveName(reg, data)
    reg.current = name
    local profile = EnsureProfile(reg, data, name)
    Fill(profile, opts.defaults)
    self:_RefreshProfilePanels(id)
    return profile, name
end

function LP:GetProfile(id)
    local reg = regs[id]
    if not reg then return nil end
    local data = EnsureData(reg.store)
    return EnsureProfile(reg, data, reg.current), reg.current
end

function LP:GetProfiles(id)
    local reg = regs[id]
    if not reg then return {} end
    return SortedNames(EnsureData(reg.store))
end

function LP:SetProfile(id, name)
    local reg = regs[id]
    if not reg then return false, L.PROFILE_ERR_BLOCKED end
    name = NormalizeName(name)
    if not name then return false, L.PROFILE_ERR_NAME end
    local data = EnsureData(reg.store)
    if name == reg.current and type(data.profiles[name]) == "table" and not pending[id] then return true end
    return Request(id, reg, "switch", name)
end

function LP:CopyProfile(id, fromName)
    local reg = regs[id]
    if not reg then return false, L.PROFILE_ERR_BLOCKED end
    local name = NormalizeName(fromName)
    if not name then return false, L.PROFILE_ERR_NAME end
    if name == reg.current then return false, L.PROFILE_ERR_SAME end
    if type(EnsureData(reg.store).profiles[name]) ~= "table" then return false, L.PROFILE_ERR_NOT_FOUND:format(name) end
    return Request(id, reg, "copy", name)
end

function LP:ResetProfile(id)
    local reg = regs[id]
    if not reg then return false, L.PROFILE_ERR_BLOCKED end
    return Request(id, reg, "reset")
end

-- Never queued and without onChange; works during combat.
function LP:DeleteProfile(id, name)
    local reg = regs[id]
    if not reg then return false, L.PROFILE_ERR_BLOCKED end
    name = NormalizeName(name)
    if not name then return false, L.PROFILE_ERR_NAME end
    if name == reg.current then return false, L.PROFILE_ERR_ACTIVE end
    local data = EnsureData(reg.store)
    if type(data.profiles[name]) ~= "table" then return false, L.PROFILE_ERR_NOT_FOUND:format(name) end
    local allowed, message = AskCanChange(reg, "delete")
    if not allowed then return false, message end
    data.profiles[name] = nil
    for key, value in pairs(data.profileKeys) do
        if value == name then data.profileKeys[key] = nil end
    end
    self:_RefreshProfilePanels(id)
    return true
end

-- Active profile name for the diagnostics (nil without RegisterProfiles).
function LP:_ProfileName(id)
    local reg = regs[id]
    return reg and reg.current or nil
end

-- Character key of the registration for the test addon (nil while it is not available).
function LP:_ProfileCharKey(id)
    local reg = regs[id]
    return reg and reg.charKey or nil
end

---------------------------------------------------------------------------
-- Combat queue and login
---------------------------------------------------------------------------
function LP:_ProcessProfilePending()
    local ids = {}
    for id in pairs(pending) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        if InCombat() then return end -- combat again: the rest stays queued
        local p = pending[id]
        pending[id] = nil
        local reg = regs[id]
        if reg and type(p) == "table" then
            local allowed, message = true, nil
            if not p.system then allowed, message = AskCanChange(reg, p.action) end
            if not allowed then
                Chat(AddonName(id) .. ": " .. message)
            else
                local ok, result, err = pcall(Execute, id, reg, p.action, p.arg)
                if not ok then
                    ReportError(result)
                elseif result then
                    if not p.system then Chat(L.PROFILE_APPLIED:format(AddonName(id), reg.current)) end
                else
                    Chat(AddonName(id) .. ": " .. err)
                end
            end
            self:_RefreshProfilePanels(id)
        end
    end
end

-- The queued actions run one frame after PLAYER_REGEN_ENABLED (combat is checked again there).
function LP:_ScheduleProfilePending()
    if next(pending) == nil then return end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        if pcall(C_Timer.After, 0, function() LP:_ProcessProfilePending() end) then return end
    end
    self:_ProcessProfilePending()
end

-- Determines the character key of registrations made before it was available.
function LP:_OnProfileLogin()
    for id, reg in pairs(regs) do
        if not reg.charKey then
            local key = CharKey()
            if key then
                reg.charKey = key
                local data = EnsureData(reg.store)
                if reg.chosen then
                    -- the player already chose a profile in this session
                    data.profileKeys[key] = reg.current
                else
                    local name = ResolveName(reg, data)
                    if name ~= reg.current then
                        if InCombat() then
                            pending[id] = { action = "switch", arg = name, system = true }
                        else
                            Execute(id, reg, "switch", name)
                        end
                    end
                end
            end
        end
    end
end

local profileEvents = LP.frames.profileEvents
if not profileEvents and type(CreateFrame) == "function" then
    profileEvents = CreateFrame("Frame")
    LP.frames.profileEvents = profileEvents
end
if profileEvents then
    profileEvents:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_ENABLED" then
            LP:_ScheduleProfilePending()
        elseif event == "PLAYER_LOGIN" then
            SafeUnregisterEvent(self, "PLAYER_LOGIN")
            LP:_OnProfileLogin()
        end
    end)
    SafeRegisterEvent(profileEvents, "PLAYER_REGEN_ENABLED")
    if type(IsLoggedIn) == "function" and IsLoggedIn() then
        LP:_OnProfileLogin()
    else
        SafeRegisterEvent(profileEvents, "PLAYER_LOGIN")
    end
end

---------------------------------------------------------------------------
-- Panel helpers
---------------------------------------------------------------------------
local PANEL_HEIGHT = 260
local LABEL_WIDTH = 130
local CONTROL_X = 140
local CONTROL_WIDTH = 220
local ROW_HEIGHT = 22
local LIST_ROW_HEIGHT = 18
local LIST_PADDING = 6
local ARROW_TEXTURE = "Interface\\Buttons\\Arrow-Down-Up"
local CHECK_TEXTURE = "Interface\\Buttons\\UI-CheckBox-Check"
local HIGHLIGHT_TEXTURE = "Interface\\QuestFrame\\UI-QuestTitleHighlight"

local function StyleFrame(frame, variant)
    if type(LP.ApplyStyle) == "function" then LP:ApplyStyle(frame, { variant = variant }) end
end

local function StyleFont(fs, role)
    if type(LP.StyleFontString) == "function" then LP:StyleFontString(fs, role) end
end

local function StyleColor(name)
    local style = LP.Style
    local color = type(style) == "table" and type(style.colors) == "table" and style.colors[name]
    if type(color) == "table" then return color[1], color[2], color[3], color[4] or 1 end
    return 1, 1, 1, 1
end

local function NumberOr(value, fallback)
    if IsSecret(value) or type(value) ~= "number" then return fallback end
    return value
end

local function CreateLabel(panel, text, y)
    local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, y - 4)
    fs:SetWidth(LABEL_WIDTH)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs:SetText(text)
    StyleFont(fs, "title")
    return fs
end

local function CreateTextButton(parent, text, width)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, ROW_HEIGHT)
    StyleFrame(button, "button")
    local fs = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("CENTER", button, "CENTER")
    fs:SetText(text)
    StyleFont(fs, "text")
    button.lpText = fs
    return button
end

-- Select button: shows a value and opens the shared profile list (kind: switch, copy, delete).
local function CreateSelectButton(panel, kind, y)
    local button = CreateFrame("Button", nil, panel)
    button:SetSize(CONTROL_WIDTH, ROW_HEIGHT)
    button:SetPoint("TOPLEFT", panel, "TOPLEFT", CONTROL_X, y)
    StyleFrame(button, "button")
    local fs = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", button, "LEFT", 8, 0)
    fs:SetPoint("RIGHT", button, "RIGHT", -22, 0)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    StyleFont(fs, "text")
    button.lpText = fs
    local arrow = button:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(12, 12)
    arrow:SetPoint("RIGHT", button, "RIGHT", -6, 0)
    arrow:SetTexture(ARROW_TEXTURE)
    button.lpArrow = arrow -- since MINOR 8
    button.lpPanel = panel
    button.lpKind = kind
    button:SetScript("OnClick", function(self) LP:_ToggleProfileList(self) end)
    return button
end

---------------------------------------------------------------------------
-- Shared selection list (Pardona style, like the library menu)
---------------------------------------------------------------------------
local function EnsureList()
    local list = LP.frames.profileList
    if not list then
        list = CreateFrame("Frame", "LibPardonaProfileList", UIParent)
        list:SetFrameStrata("FULLSCREEN_DIALOG")
        list:SetClampedToScreen(true)
        list:EnableMouse(true)
        list:Hide()
        list.lpRows = {}
        LP.frames.profileList = list
    end
    StyleFrame(list, "panel")
    list:SetScript("OnShow", function(self)
        PrepareKeyboard(self)
        SafeRegisterEvent(self, "GLOBAL_MOUSE_DOWN")
    end)
    list:SetScript("OnKeyDown", HandleKeyDown)
    list:SetScript("OnHide", function(self)
        SafeUnregisterEvent(self, "GLOBAL_MOUSE_DOWN")
        self.lpOwner = nil
        self.lpPanel = nil
    end)
    list:SetScript("OnEvent", function(self)
        local owner = self.lpOwner
        if self:IsMouseOver() or (owner and owner:IsMouseOver()) then return end
        self:Hide()
    end)
    return list
end

local function GetListRow(list, index)
    local row = list.lpRows[index]
    if not row then
        row = CreateFrame("Button", nil, list)
        row:SetHeight(LIST_ROW_HEIGHT)
        row:SetHighlightTexture(HIGHLIGHT_TEXTURE, "ADD")
        row.check = row:CreateTexture(nil, "ARTWORK")
        row.check:SetTexture(CHECK_TEXTURE)
        row.check:SetSize(14, 14)
        row.check:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row, "LEFT", 20, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        list.lpRows[index] = row
    end
    row:SetScript("OnClick", function(self) LP:_PickProfileListRow(self) end)
    return row
end

-- Items of the list for a select button: { text, value, checked, disabled }.
local function ListItems(id, kind)
    local items = {}
    local reg = regs[id]
    if not reg then return items end
    local data = EnsureData(reg.store)
    local names = SortedNames(data)
    for _, name in ipairs(names) do
        if kind == "switch" or name ~= reg.current then
            items[#items + 1] = { text = name, value = name, checked = (kind == "switch" and name == reg.current) }
        end
    end
    if kind == "switch" then
        local realm = RealmName()
        local class = SafeString(UnitClass, "player")
        local seen = {}
        for _, name in ipairs({ reg.charKey or CharKey() or false, realm or false, class or false, DEFAULT_NAME }) do
            if name and not seen[name] and type(data.profiles[name]) ~= "table" then
                seen[name] = true
                items[#items + 1] = { text = name .. " " .. L.PROFILE_NEW_MARK, value = name }
            end
        end
    end
    if #items == 0 then items[1] = { text = L.PROFILE_NONE, disabled = true } end
    return items
end

function LP:_ToggleProfileList(owner)
    local list = EnsureList()
    if list:IsShown() and list.lpOwner == owner then
        list:Hide()
        return
    end
    self:_HideProfileConfirm() -- never both open: Escape closes exactly one of them
    local panel = owner.lpPanel
    local items = ListItems(panel.lpId, owner.lpKind)
    local width = NumberOr(owner:GetWidth(), CONTROL_WIDTH)
    local y = LIST_PADDING
    for index, item in ipairs(items) do
        local row = GetListRow(list, index)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", list, "TOPLEFT", LIST_PADDING, -y)
        row:SetPoint("TOPRIGHT", list, "TOPRIGHT", -LIST_PADDING, -y)
        row.text:SetText(item.text)
        row.check:SetShown(item.checked == true)
        row.lpValue = item.value
        local highlight = row:GetHighlightTexture()
        if item.disabled then
            row.text:SetTextColor(StyleColor("hint"))
            if highlight then highlight:SetAlpha(0) end
            row:Disable()
        else
            row.text:SetTextColor(StyleColor("text"))
            if highlight then highlight:SetAlpha(1) end
            row:Enable()
        end
        row:Show()
        width = math.max(width, NumberOr(row.text:GetStringWidth(), 0) + 20 + 8 + 2 * LIST_PADDING)
        y = y + LIST_ROW_HEIGHT
    end
    for index = #items + 1, #list.lpRows do list.lpRows[index]:Hide() end
    list:SetSize(width, y + LIST_PADDING)
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    list.lpOwner = owner
    list.lpPanel = panel
    list:Show()
end

function LP:_PickProfileListRow(row)
    local list = self.frames.profileList
    local owner = list and list.lpOwner
    if list then list:Hide() end
    if not owner or row.lpValue == nil then return end
    self:_ProfilePanelAction(owner.lpPanel, owner.lpKind, row.lpValue)
end

---------------------------------------------------------------------------
-- Shared confirmation dialog
---------------------------------------------------------------------------
local function EnsureConfirm()
    local dialog = LP.frames.profileConfirm
    if not dialog then
        dialog = CreateFrame("Frame", "LibPardonaProfileConfirm", UIParent)
        dialog:SetSize(340, 120)
        dialog:SetFrameStrata("FULLSCREEN_DIALOG")
        dialog:SetToplevel(true)
        dialog:SetClampedToScreen(true)
        dialog:EnableMouse(true)
        dialog:Hide()
        local text = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        text:SetPoint("TOPLEFT", dialog, "TOPLEFT", 20, -20)
        text:SetPoint("TOPRIGHT", dialog, "TOPRIGHT", -20, -20)
        text:SetJustifyH("CENTER")
        text:SetWordWrap(true)
        dialog.lpText = text
        dialog.lpYes = CreateTextButton(dialog, L.PROFILE_YES, 120)
        dialog.lpYes:SetPoint("BOTTOMRIGHT", dialog, "BOTTOM", -6, 18)
        dialog.lpNo = CreateTextButton(dialog, L.PROFILE_CANCEL, 120)
        dialog.lpNo:SetPoint("BOTTOMLEFT", dialog, "BOTTOM", 6, 18)
        LP.frames.profileConfirm = dialog
    end
    StyleFrame(dialog, "panel")
    StyleFont(dialog.lpText, "text")
    dialog.lpYes:SetScript("OnClick", function() LP:_ProfileConfirmYes() end)
    dialog.lpNo:SetScript("OnClick", function() LP:_HideProfileConfirm() end)
    dialog:SetScript("OnShow", PrepareKeyboard)
    dialog:SetScript("OnKeyDown", HandleKeyDown)
    dialog:SetScript("OnHide", function(self)
        self.lpPanel = nil
        self.lpAction = nil
        self.lpName = nil
    end)
    return dialog
end

function LP:_ShowProfileConfirm(panel, action, name)
    local dialog = EnsureConfirm()
    local format = (action == "delete") and L.PROFILE_CONFIRM_DELETE or L.PROFILE_CONFIRM_RESET
    dialog.lpText:SetText(format:format(name))
    dialog.lpPanel = panel
    dialog.lpAction = action
    dialog.lpName = name
    dialog:ClearAllPoints()
    dialog:SetPoint("CENTER", panel, "CENTER")
    dialog:Show()
end

function LP:_HideProfileConfirm()
    local dialog = self.frames.profileConfirm
    if dialog then dialog:Hide() end
end

function LP:_ProfileConfirmYes()
    local dialog = self.frames.profileConfirm
    if not dialog then return end
    local panel, action, name = dialog.lpPanel, dialog.lpAction, dialog.lpName
    dialog:Hide()
    if not panel then return end
    local result, message
    if action == "delete" then
        result, message = self:DeleteProfile(panel.lpId, name)
    elseif action == "reset" then
        result, message = self:ResetProfile(panel.lpId)
    else
        return
    end
    self:_ProfilePanelResult(panel, result, message)
end

---------------------------------------------------------------------------
-- Profile panel
---------------------------------------------------------------------------
function LP:_ProfilePanelResult(panel, result, message)
    if result == "queued" then
        panel.lpMessageText, panel.lpMessageColor = L.PROFILE_QUEUED:format(AddonName(panel.lpId)), "hint"
    elseif result then
        panel.lpMessageText, panel.lpMessageColor = nil, nil
    else
        panel.lpMessageText, panel.lpMessageColor = message or L.PROFILE_ERR_BLOCKED, "negative"
    end
    self:_RefreshProfilePanel(panel)
end

-- kind: switch, create, copy, delete (asks first), reset (asks first)
function LP:_ProfilePanelAction(panel, kind, value)
    local id = panel.lpId
    if kind == "delete" then
        self:_ShowProfileConfirm(panel, "delete", value)
        return
    elseif kind == "reset" then
        local _, name = self:GetProfile(id)
        self:_ShowProfileConfirm(panel, "reset", name or "")
        return
    end
    local result, message
    if kind == "switch" or kind == "create" then
        result, message = self:SetProfile(id, value)
    elseif kind == "copy" then
        result, message = self:CopyProfile(id, value)
    else
        return
    end
    self:_ProfilePanelResult(panel, result, message)
end

function LP:_ProfilePanelCreate(panel)
    local edit = panel.lpEdit
    local text = edit:GetText()
    edit:SetText("")
    edit:ClearFocus()
    self:_ProfilePanelAction(panel, "create", text)
end

-- Placeholder of "Copy from" and "Delete a profile"; disabled while there is no other profile.
-- Panels built by MINOR 7 have no lpArrow and keep their old look.
local function RefreshPlaceholder(panel, button)
    if not button or not button.lpArrow then return end
    local first = ListItems(panel.lpId, button.lpKind)[1]
    local hasOthers = first ~= nil and first.value ~= nil
    button.lpText:SetText(hasOthers and L.PROFILE_CHOOSE or L.PROFILE_NO_OTHERS)
    button.lpText:SetTextColor(StyleColor("hint"))
    button.lpArrow:SetAlpha(hasOthers and 1 or 0.4)
    button:SetEnabled(hasOthers)
end

function LP:_RefreshProfilePanel(panel)
    local _, name = self:GetProfile(panel.lpId)
    panel.lpCurrent.lpText:SetText(name or "")
    RefreshPlaceholder(panel, panel.lpCopy)
    RefreshPlaceholder(panel, panel.lpDelete)
    local message = panel.lpMessage
    if panel.lpMessageText then
        message:SetText(panel.lpMessageText)
        message:SetTextColor(StyleColor(panel.lpMessageColor or "hint"))
    else
        message:SetText("")
    end
end

function LP:_RefreshProfilePanels(id)
    local list = panels[id]
    if type(list) ~= "table" then return end
    for _, panel in ipairs(list) do
        if panel:IsVisible() then self:_RefreshProfilePanel(panel) end
    end
end

function LP:_OnProfilePanelHide(panel)
    local list = self.frames.profileList
    if list and list.lpPanel == panel then list:Hide() end
    local dialog = self.frames.profileConfirm
    if dialog and dialog.lpPanel == panel then dialog:Hide() end
    if panel.lpEdit then panel.lpEdit:ClearFocus() end
end

local function BuildPanel(panel)
    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    title:SetText(L.PROFILE_TITLE)
    StyleFont(title, "title")

    local desc = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    desc:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -20)
    desc:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -20)
    desc:SetJustifyH("LEFT")
    desc:SetWordWrap(true)
    desc:SetText(L.PROFILE_DESC)
    StyleFont(desc, "hint")

    -- current profile
    CreateLabel(panel, L.PROFILE_CURRENT, -60)
    panel.lpCurrent = CreateSelectButton(panel, "switch", -60)

    -- new profile: edit box + create button (Enter creates as well)
    CreateLabel(panel, L.PROFILE_NEW, -94)
    -- The box carries the same style as the select buttons; the edit box inside has none of its own.
    local box = CreateFrame("Frame", nil, panel)
    box:SetSize(CONTROL_WIDTH - 80, ROW_HEIGHT)
    box:SetPoint("TOPLEFT", panel, "TOPLEFT", CONTROL_X, -94)
    StyleFrame(box, "button")
    local edit = CreateFrame("EditBox", nil, box)
    edit:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -2)
    edit:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -8, 2)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(MAX_NAME_LENGTH)
    -- LP:StyleFontString only accepts FontStrings: same font and colour as role "text"
    edit:SetFontObject("GameFontHighlight")
    edit:SetTextColor(StyleColor("text"))
    edit:SetJustifyH("LEFT")
    edit:SetJustifyV("MIDDLE")
    edit:SetScript("OnEnterPressed", function() LP:_ProfilePanelCreate(panel) end)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() edit:SetFocus() end)
    panel.lpEdit = edit
    local create = CreateTextButton(panel, L.PROFILE_CREATE, 74)
    create:SetPoint("LEFT", box, "RIGHT", 6, 0) -- right edge at CONTROL_X + CONTROL_WIDTH
    create:SetScript("OnClick", function() LP:_ProfilePanelCreate(panel) end)
    panel.lpCreate = create

    -- copy from / delete
    CreateLabel(panel, L.PROFILE_COPY, -128)
    panel.lpCopy = CreateSelectButton(panel, "copy", -128)
    CreateLabel(panel, L.PROFILE_DELETE, -162)
    panel.lpDelete = CreateSelectButton(panel, "delete", -162)

    -- reset
    local reset = CreateTextButton(panel, L.PROFILE_RESET, CONTROL_WIDTH)
    reset:SetPoint("TOPLEFT", panel, "TOPLEFT", CONTROL_X, -198)
    reset:SetScript("OnClick", function() LP:_ProfilePanelAction(panel, "reset") end)
    panel.lpReset = reset

    -- message line
    local message = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    message:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -232)
    message:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -232)
    message:SetJustifyH("LEFT")
    message:SetWordWrap(true)
    panel.lpMessage = message
end

function LP:CreateProfilePanel(id, parent)
    if IsSecret(id) or type(id) ~= "string" or id == "" then error(MAJOR .. ": id must be a non-empty string", 2) end
    if IsSecret(parent) or type(parent) ~= "table" or type(parent.CreateTexture) ~= "function" then
        error(MAJOR .. ": parent must be a frame", 2)
    end
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetPoint("TOPLEFT", parent, "TOPLEFT")
    panel:SetPoint("TOPRIGHT", parent, "TOPRIGHT")
    panel:SetHeight(PANEL_HEIGHT)
    panel.lpId = id
    panel.lpMinor = PROFILES_FILE_MINOR
    BuildPanel(panel)
    panel:SetScript("OnShow", function(frame) LP:_RefreshProfilePanel(frame) end)
    panel:SetScript("OnHide", function(frame) LP:_OnProfilePanelHide(frame) end)
    local list = panels[id]
    if type(list) ~= "table" then
        list = {}
        panels[id] = list
    end
    list[#list + 1] = panel
    self:_RefreshProfilePanel(panel)
    return panel
end
