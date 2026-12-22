-- LibPardonaTest – in-game test addon for the LibPardona-1.0 style API, menu entries, diagnostics and profiles.
-- Developer tool (English only), not packaged. Install with tools\install-test.ps1.

local ADDON = ...
local LP = LibStub and LibStub("LibPardona-1.0", true)
if not LP then return end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local PREFIX = "|cffd9ad40LibPardona Test:|r"

local function Print(...)
    local parts = { PREFIX }
    for i = 1, select("#", ...) do
        parts[#parts + 1] = tostring((select(i, ...)))
    end
    print(table.concat(parts, " "))
end

local function IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) == true
end

local function Index(t, key)
    return t[key]
end

-- Protected field read; secret values and non-tables count as missing.
local function Field(t, key)
    if type(t) ~= "table" then return nil end
    local ok, value = pcall(Index, t, key)
    if not ok or IsSecret(value) then return nil end
    return value
end

-- Global frame by name (nil if it does not exist in this client).
local function G(name)
    local value = _G[name]
    if IsSecret(value) or type(value) ~= "table" then return nil end
    return value
end

local function SafeRegisterEvent(frame, event)
    if type(C_EventUtils) == "table" and type(C_EventUtils.IsEventValid) == "function" then
        local okValid, valid = pcall(C_EventUtils.IsEventValid, event)
        if not okValid or not valid then return false end
    end
    return (pcall(frame.RegisterEvent, frame, event))
end

local HELP = {
    "/lptest demo - demo window (1st: create and style, 2nd: RemoveStyle, 3rd: style again)",
    "/lptest char - panel style on CharacterFrame on/off",
    "/lptest tip - tooltip style on the game tooltips on/off",
    "/lptest border <r> <g> <b> | border reset - border colour of GameTooltip and ItemRefTooltip",
    "/lptest alpha <0-1> - reapply the tooltip style with this alpha",
    "/lptest bar - StyleStatusBar on GameTooltipStatusBar on/off",
    "/lptest combat - thin style on PlayerFrame on/off (prints true / queued / false)",
    "/lptest minimap - RefreshMinimapButton and print GetMinimapShape()",
    "/lptest status - LP.minor, versions, LP.activeFrom and IsStyled of all test targets",
    "/lptest diag - LP:GetDiagnostics() field by field (active copy, addons, recorded copies)",
    "/lptest audit - checks every styled frame for a backdrop border (expected: none)",
    "/lptest nomenu - menu entries of the test addon on/off (registers again)",
    "/lptest profile - current profile, character key, list, values, migrated",
    "/lptest profile set|copy|del <name> - SetProfile / CopyProfile / DeleteProfile",
    "/lptest profile reset - ResetProfile",
    "/lptest profile exp - expTest in the current profile: nil -> false -> true -> nil",
    "/lptest profile block - canChange block on/off",
    "/lptest profile legacy - delete profileData, write legacy values (then /reload)",
    "/lptest profile open - open the test addon's settings page",
}

local function PrintHelp()
    Print("commands:")
    for _, line in ipairs(HELP) do Print(line) end
end

---------------------------------------------------------------------------
-- demo
---------------------------------------------------------------------------
local demo -- { frame, box, button, bar, icon, fonts }
local demoStyled = false

local function BuildDemo()
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(360, 250)
    frame:SetPoint("CENTER", UIParent, "CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)

    local fonts = {}
    local function Font(role, text, y)
        local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, y)
        fs:SetText(text)
        fonts[role] = fs
    end
    Font("title", "LibPardona style demo", -16)
    Font("text", "Text: panel, thin, button, status bar, icon", -36)
    Font("hint", "Hint: drag to move, /lptest demo toggles", -54)
    Font("number", "12345", -72)

    local box = CreateFrame("Frame", nil, frame)
    box:SetSize(150, 60)
    box:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -100)

    local button = CreateFrame("Button", nil, frame)
    button:SetSize(150, 26)
    button:SetPoint("TOPLEFT", frame, "TOPLEFT", 190, -100)
    local label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("CENTER", button, "CENTER")
    label:SetText("Button")
    button:SetScript("OnClick", function() Print("button clicked") end)

    local icon = CreateFrame("Button", nil, frame)
    icon:SetSize(36, 36)
    icon:SetPoint("TOPLEFT", frame, "TOPLEFT", 190, -136)
    icon.Icon = icon:CreateTexture(nil, "ARTWORK")
    icon.Icon:SetAllPoints(icon)
    icon.Icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")

    -- the test addon owns this bar, so it may set its value; the library never does
    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetSize(324, 14)
    bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -200)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetMinMaxValues(0, 100)
    bar:SetValue(65)

    return { frame = frame, box = box, button = button, icon = icon, bar = bar, fonts = fonts }
end

local function StyleDemo()
    Print("ApplyStyle panel:", LP:ApplyStyle(demo.frame, { variant = "panel" }))
    Print("ApplyStyle thin:", LP:ApplyStyle(demo.box, { variant = "thin" }))
    Print("ApplyStyle button:", LP:ApplyStyle(demo.button, { variant = "button" }))
    Print("StyleStatusBar:", LP:StyleStatusBar(demo.bar, { fill = LP.Style.colors.gold }))
    Print("StyleIconBorder:", LP:StyleIconBorder(demo.icon))
    for _, role in ipairs({ "title", "text", "hint", "number" }) do
        Print("StyleFontString " .. role .. ":", LP:StyleFontString(demo.fonts[role], role, demo.frame))
    end
end

local function UnstyleDemo()
    Print("RemoveStyle panel (+ fonts):", LP:RemoveStyle(demo.frame))
    Print("RemoveStyle thin:", LP:RemoveStyle(demo.box))
    Print("RemoveStyle button:", LP:RemoveStyle(demo.button))
    Print("RemoveStyle status bar:", LP:RemoveStyle(demo.bar))
    Print("RemoveStyle icon:", LP:RemoveStyle(demo.icon))
end

local function CmdDemo()
    if not demo then demo = BuildDemo() end
    demo.frame:Show()
    if demoStyled then
        UnstyleDemo()
    else
        StyleDemo()
    end
    demoStyled = not demoStyled
end

---------------------------------------------------------------------------
-- char
---------------------------------------------------------------------------
local function CmdChar()
    local frame = G("CharacterFrame")
    if not frame then
        Print("CharacterFrame does not exist")
        return
    end
    if LP:IsStyled(frame) then
        Print("CharacterFrame RemoveStyle:", LP:RemoveStyle(frame))
        return
    end
    local hide = {}
    for _, key in ipairs({ "Bg", "Background", "TopTileStreaks" }) do
        local region = Field(frame, key)
        if type(region) == "table" then hide[#hide + 1] = region end
    end
    local insetBg = Field(Field(frame, "Inset"), "Bg")
    if type(insetBg) == "table" then hide[#hide + 1] = insetBg end
    Print("CharacterFrame ApplyStyle panel (" .. #hide .. " hidden):", LP:ApplyStyle(frame, { variant = "panel", hide = hide }))
end

---------------------------------------------------------------------------
-- tooltips
---------------------------------------------------------------------------
local TOOLTIP_NAMES = { "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2", "EmbeddedItemTooltip" }
local tipOn = false
local tipAlpha = 1

local function ForEachTooltip(fn)
    for _, name in ipairs(TOOLTIP_NAMES) do
        local tooltip = G(name)
        if tooltip then fn(name, tooltip) end
    end
end

local function CmdTip()
    tipOn = not tipOn
    ForEachTooltip(function(name, tooltip)
        if tipOn then
            Print(name .. " ApplyStyle tooltip:", LP:ApplyStyle(tooltip, { variant = "tooltip", alpha = tipAlpha }))
        else
            Print(name .. " RemoveStyle:", LP:RemoveStyle(tooltip))
        end
    end)
end

local function CmdBorder(args)
    local r, g, b
    if args[1] ~= "reset" then
        r, g, b = tonumber(args[1] or ""), tonumber(args[2] or ""), tonumber(args[3] or "")
        if not r or not g or not b then
            Print("usage: /lptest border <r> <g> <b> | /lptest border reset")
            return
        end
    end
    for _, name in ipairs({ "GameTooltip", "ItemRefTooltip" }) do
        local tooltip = G(name)
        if tooltip then
            if r then
                Print(name .. " SetStyleBorderColor:", LP:SetStyleBorderColor(tooltip, r, g, b, 1))
            else
                Print(name .. " SetStyleBorderColor reset:", LP:SetStyleBorderColor(tooltip, nil))
            end
        end
    end
end

local function CmdAlpha(args)
    local alpha = tonumber(args[1] or "")
    if not alpha or alpha < 0 or alpha > 1 then
        Print("usage: /lptest alpha <0-1>")
        return
    end
    tipAlpha = alpha
    tipOn = true
    ForEachTooltip(function(name, tooltip)
        Print(name .. " ApplyStyle tooltip alpha " .. alpha .. ":", LP:ApplyStyle(tooltip, { variant = "tooltip", alpha = alpha }))
    end)
end

local function CmdBar()
    local bar = G("GameTooltipStatusBar")
    if not bar then
        Print("GameTooltipStatusBar does not exist")
        return
    end
    if LP:IsStyled(bar) then
        Print("GameTooltipStatusBar RemoveStyle:", LP:RemoveStyle(bar))
    else
        Print("GameTooltipStatusBar StyleStatusBar:", LP:StyleStatusBar(bar))
    end
end

---------------------------------------------------------------------------
-- combat, minimap, status
---------------------------------------------------------------------------
local combatOn = false

local function CmdCombat()
    local frame = G("PlayerFrame")
    if not frame then
        Print("PlayerFrame does not exist")
        return
    end
    local inCombat = type(InCombatLockdown) == "function" and InCombatLockdown() or false
    combatOn = not combatOn
    if combatOn then
        Print("PlayerFrame ApplyStyle thin (combat " .. tostring(inCombat) .. "):", LP:ApplyStyle(frame, { variant = "thin" }))
    else
        Print("PlayerFrame RemoveStyle (combat " .. tostring(inCombat) .. "):", LP:RemoveStyle(frame))
    end
end

local function CmdMinimap()
    LP:RefreshMinimapButton()
    local shape = "(GetMinimapShape missing)"
    if type(GetMinimapShape) == "function" then shape = tostring(GetMinimapShape()) end
    Print("RefreshMinimapButton done, GetMinimapShape():", shape)
end

local function StatusTargets()
    local list = {}
    if demo then
        list[#list + 1] = { "demo panel", demo.frame }
        list[#list + 1] = { "demo thin", demo.box }
        list[#list + 1] = { "demo button", demo.button }
        list[#list + 1] = { "demo status bar", demo.bar }
        list[#list + 1] = { "demo icon", demo.icon }
        for _, role in ipairs({ "title", "text", "hint", "number" }) do
            list[#list + 1] = { "demo font " .. role, demo.fonts[role] }
        end
    end
    for _, name in ipairs({ "CharacterFrame", "GameTooltip", "ItemRefTooltip", "ShoppingTooltip1",
        "ShoppingTooltip2", "EmbeddedItemTooltip", "GameTooltipStatusBar", "PlayerFrame" }) do
        local frame = G(name)
        if frame then list[#list + 1] = { name, frame } end
    end
    return list
end

local function CmdStatus()
    Print("LP.minor:", LP.minor, "LP.STYLE_VERSION:", LP.STYLE_VERSION, "LP.MENU_VERSION:", LP.MENU_VERSION,
        "LP.DIAGNOSTICS_VERSION:", LP.DIAGNOSTICS_VERSION, "LP.PROFILES_VERSION:", LP.PROFILES_VERSION,
        "LP.activeFrom:", LP.activeFrom)
    for _, target in ipairs(StatusTargets()) do
        local variant, queued = LP:IsStyled(target[2])
        Print(target[1] .. ":", variant, queued)
    end
end

---------------------------------------------------------------------------
-- diag
---------------------------------------------------------------------------
local function CmdDiag()
    if type(LP.GetDiagnostics) ~= "function" then
        Print("LP:GetDiagnostics() is missing (active MINOR " .. tostring(LP.minor) .. ")")
        return
    end
    local diag = LP:GetDiagnostics()
    Print("minor:", diag.minor, "from:", diag.from)
    Print("styleVersion:", diag.styleVersion, "menuVersion:", diag.menuVersion,
        "diagnosticsVersion:", diag.diagnosticsVersion)
    Print("addons:", #diag.addons)
    for i, info in ipairs(diag.addons) do
        Print("  addon " .. i .. ":", "id", info.id, "addon", info.addon, "version", info.version,
            "libMinor", info.libMinor, "profile", info.profile)
    end
    Print("copies:", #diag.copies)
    for i, copy in ipairs(diag.copies) do
        Print("  copy " .. i .. ":", "addon", copy.addon, "minor", copy.minor, "registered", copy.registered)
    end
end

---------------------------------------------------------------------------
-- audit
---------------------------------------------------------------------------
local function ObjectName(obj)
    if type(obj) == "table" and type(obj.GetName) == "function" then
        local ok, name = pcall(obj.GetName, obj)
        if ok and not IsSecret(name) and type(name) == "string" then return name end
    end
    return tostring(obj)
end

local function CmdAudit()
    local registry = LP.styleRegistry
    if type(registry) ~= "table" then
        Print("LP.styleRegistry does not exist")
        return
    end
    local entries, findings = 0, 0
    for obj, rec in pairs(registry) do
        entries = entries + 1
        local border = Field(Field(rec, "parts"), "border")
        local hasSetBackdrop = type(Field(border, "SetBackdrop")) == "function"
        local hasBackdropInfo = Field(border, "backdropInfo") ~= nil
        if hasSetBackdrop then findings = findings + 1 end
        if hasBackdropInfo then findings = findings + 1 end
        Print(ObjectName(obj) .. ":", "variant", tostring(Field(rec, "variant")),
            "SetBackdrop", tostring(hasSetBackdrop), "backdropInfo", tostring(hasBackdropInfo))
    end
    if findings == 0 then
        Print("audit ok (" .. entries .. " entries)")
    else
        Print("audit: " .. findings .. " finding(s) in " .. entries .. " entries")
    end
end

---------------------------------------------------------------------------
-- Profiles (LP.PROFILES_VERSION)
---------------------------------------------------------------------------
local PROFILE_ID = "LibPardonaTest"
local profile -- current profile table (set again by onChange)
local profileBlock = false
local settings -- { canvas, check, value, exp, nested }

local function Show(value)
    if value == nil then return "nil" end
    return tostring(value)
end

local function UpdateSettings()
    if not settings or not profile then return end
    settings.check:SetChecked(profile.optionA == true)
    settings.value:SetText("value: " .. Show(profile.value))
    settings.exp:SetText("expTest: " .. Show(profile.expTest))
    local nested = type(profile.nested) == "table" and profile.nested or {}
    settings.nested:SetText("nested.x: " .. Show(nested.x) .. "   nested.y: " .. Show(nested.y))
end

local function ChangeValue(delta)
    if not profile then return end
    profile.value = (type(profile.value) == "number" and profile.value or 0) + delta
    UpdateSettings()
end

local function SettingsText(canvas, y, font)
    local fs = canvas:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetPoint("TOPLEFT", canvas, "TOPLEFT", 16, y)
    fs:SetJustifyH("LEFT")
    return fs
end

local function BuildSettings()
    if settings or not LP.PROFILES_VERSION then return end
    local canvas = CreateFrame("Frame")
    local title = SettingsText(canvas, -16, "GameFontNormalLarge")
    title:SetText("LibPardona Test")

    local check = CreateFrame("CheckButton", nil, canvas, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    check:SetPoint("TOPLEFT", canvas, "TOPLEFT", 12, -44)
    local checkLabel = check:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    checkLabel:SetPoint("LEFT", check, "RIGHT", 4, 0)
    checkLabel:SetText("optionA")
    check:SetScript("OnClick", function(self)
        if profile then profile.optionA = self:GetChecked() and true or false end
        UpdateSettings()
    end)

    local value = SettingsText(canvas, -80)
    local minus = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
    minus:SetSize(26, 22)
    minus:SetPoint("TOPLEFT", canvas, "TOPLEFT", 120, -76)
    minus:SetText("-")
    minus:SetScript("OnClick", function() ChangeValue(-1) end)
    local plus = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
    plus:SetSize(26, 22)
    plus:SetPoint("LEFT", minus, "RIGHT", 4, 0)
    plus:SetText("+")
    plus:SetScript("OnClick", function() ChangeValue(1) end)

    local exp = SettingsText(canvas, -106)
    local nested = SettingsText(canvas, -126)

    local panel = LP:CreateProfilePanel(PROFILE_ID, canvas)
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", canvas, "TOPLEFT", 16, -156)
    panel:SetWidth(440)

    local hint = SettingsText(canvas, -156 - panel:GetHeight() - 12, "GameFontDisableSmall")
    hint:SetText("Hint: /lptest profile prints the stored data; /lptest profile block blocks changes.")

    settings = { canvas = canvas, check = check, value = value, exp = exp, nested = nested, panel = panel }
    canvas:SetScript("OnShow", UpdateSettings)
    LP:RegisterSettingsCanvas(PROFILE_ID, canvas, "LibPardona Test")
end

local function MigrateLegacy(p)
    local db = LibPardonaTestDB
    if db.legacyOptionA ~= nil then p.optionA = db.legacyOptionA end
    if db.legacyValue ~= nil then p.value = db.legacyValue end
    if db.legacyExp ~= nil then p.expTest = db.legacyExp end
    db.legacyOptionA, db.legacyValue, db.legacyExp = nil, nil, nil
end

local function RegisterProfiles()
    if not LP.PROFILES_VERSION then return end
    profile = LP:RegisterProfiles(PROFILE_ID, {
        store = LibPardonaTestDB,
        defaults = { optionA = true, value = 5, nested = { x = 1, y = 2 } },
        migrate = MigrateLegacy,
        onChange = function(p, name, reason)
            profile = p
            Print("onChange:", reason, name)
            UpdateSettings()
        end,
        canChange = function()
            if profileBlock then return false, "Test block active" end
            return true
        end,
    })
    BuildSettings()
end

local function PrintResult(label, ...)
    Print(label, ...)
    UpdateSettings()
end

local function CmdProfile(args, rest)
    if not LP.PROFILES_VERSION then
        Print("profiles are missing (active MINOR " .. tostring(LP.minor) .. ")")
        return
    end
    local sub = args[1]
    -- the name keeps its case and inner spaces: read it from the original text
    local name = rest:match("^%S+%s+(.-)%s*$")
    if sub == nil then
        local p, current = LP:GetProfile(PROFILE_ID)
        local data = LibPardonaTestDB.profileData
        local keys = type(data) == "table" and data.profileKeys or {}
        local charKey = "(unknown)"
        if type(UnitName) == "function" and type(GetRealmName) == "function" then
            local unit, realm = UnitName("player"), GetRealmName()
            if not IsSecret(unit) and not IsSecret(realm) and type(unit) == "string" and type(realm) == "string" then
                charKey = unit .. " - " .. realm
            end
        end
        Print("current:", current, "charKey:", charKey, "stored:", Show(keys[charKey]))
        Print("profiles:", table.concat(LP:GetProfiles(PROFILE_ID), ", "))
        if p then
            local nested = type(p.nested) == "table" and p.nested or {}
            Print("optionA:", Show(p.optionA), "value:", Show(p.value), "expTest:", Show(p.expTest),
                "nested.x:", Show(nested.x), "nested.y:", Show(nested.y))
        end
        Print("migrated:", Show(type(data) == "table" and data.migrated or nil), "block:", profileBlock)
    elseif sub == "set" then
        PrintResult("SetProfile:", LP:SetProfile(PROFILE_ID, name))
    elseif sub == "copy" then
        PrintResult("CopyProfile:", LP:CopyProfile(PROFILE_ID, name))
    elseif sub == "del" then
        PrintResult("DeleteProfile:", LP:DeleteProfile(PROFILE_ID, name))
    elseif sub == "reset" then
        PrintResult("ResetProfile:", LP:ResetProfile(PROFILE_ID))
    elseif sub == "exp" then
        local p = LP:GetProfile(PROFILE_ID)
        if not p then return end
        if p.expTest == nil then
            p.expTest = false
        elseif p.expTest == false then
            p.expTest = true
        else
            p.expTest = nil
        end
        PrintResult("expTest:", Show(p.expTest))
    elseif sub == "block" then
        profileBlock = not profileBlock
        Print("canChange block:", profileBlock)
    elseif sub == "legacy" then
        LibPardonaTestDB.profileData = nil
        LibPardonaTestDB.legacyOptionA, LibPardonaTestDB.legacyValue, LibPardonaTestDB.legacyExp = false, 9, false
        Print("profileData deleted, legacy values written - now /reload")
    elseif sub == "open" then
        Print("OpenSettings:", LP:OpenSettings(PROFILE_ID))
    else
        Print("usage: /lptest profile [set|copy|del <name> | reset | exp | block | legacy | open]")
    end
end

---------------------------------------------------------------------------
-- Registration and menu entries
---------------------------------------------------------------------------
local menuOn = true
local clickCount = 0

local function MenuEntries()
    return {
        {
            text = "Demo window",
            onClick = function() CmdDemo() end,
        },
        {
            text = "Tooltip style",
            checked = function() return tipOn end,
            onClick = function() CmdTip() end,
        },
        {
            text = function() return "Click counter: " .. clickCount end,
            tooltip = "Text is re-evaluated on every open.",
            onClick = function()
                clickCount = clickCount + 1
                Print("click counter:", clickCount)
            end,
        },
        {
            text = "Disabled entry",
            disabled = true,
            tooltip = "This entry is disabled.",
            onClick = function() Print("disabled entry clicked (should not happen)") end,
        },
        {
            text = "Error test",
            tooltip = "Shows a Lua error on purpose.",
            onClick = function() error("LibPardonaTest: intentional menu error") end,
        },
    }
end

local function Register()
    if type(LibPardonaTestDB) ~= "table" then LibPardonaTestDB = {} end
    LP:RegisterAddon("LibPardonaTest", {
        name = "LibPardona Test",
        addon = "LibPardonaTest",
        icon = "Interface\\Icons\\INV_Misc_QuestionMark",
        db = LibPardonaTestDB,
        onClick = function() PrintHelp() end,
        menu = menuOn and MenuEntries or nil,
    })
end

local function CmdNoMenu()
    menuOn = not menuOn
    Register()
    Print(menuOn and "menu entries on" or "menu entries off")
end

---------------------------------------------------------------------------
-- Slash command
---------------------------------------------------------------------------
local COMMANDS = {
    profile = CmdProfile,
    audit = CmdAudit,
    diag = CmdDiag,
    nomenu = CmdNoMenu,
    demo = CmdDemo,
    char = CmdChar,
    tip = CmdTip,
    border = CmdBorder,
    alpha = CmdAlpha,
    bar = CmdBar,
    combat = CmdCombat,
    minimap = CmdMinimap,
    status = CmdStatus,
}

local function OnSlash(msg)
    if type(msg) ~= "string" then msg = "" end
    local args = {}
    for word in msg:gmatch("%S+") do args[#args + 1] = word:lower() end
    local cmd = table.remove(args, 1)
    local handler = cmd and COMMANDS[cmd]
    if not handler then
        PrintHelp()
        return
    end
    -- original text after the command word (case and spaces kept)
    local rest = msg:match("^%s*%S+%s*(.-)%s*$") or ""
    local ok, err = pcall(handler, args, rest)
    if not ok then Print("error:", err) end
end

if type(SlashCmdList) == "table" then
    SLASH_LPTEST1 = "/lptest"
    SlashCmdList.LPTEST = OnSlash
end

---------------------------------------------------------------------------
-- Registration
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(self, event, name)
    if event ~= "ADDON_LOADED" or name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    Register()
    RegisterProfiles()
end)
SafeRegisterEvent(events, "ADDON_LOADED")
