--[[
    Gakusen Hub Launcher (Auto-Fish & Auto-Delivery)
    Target: Gakusen (PlaceId: 134236830050671)
    UI: Rayfield Gen2 (https://sirius.menu/gen2)
]]

local s_format = string.format
local s_lower = string.lower
local s_match = string.match
local s_find = string.find
local os_clock = os.clock

--=====================================================================
-- 1. Cross-Executor Environment & Primitives
--=====================================================================

local function getEnv()
    local ok, g = pcall(function() return getgenv() end)
    if ok and type(g) == "table" then
        return g
    end
    return _G
end

local G = getEnv()

local function svc(name)
    local okSvc, s = pcall(game.GetService, game, name)
    if not okSvc or not s then return nil end
    if type(cloneref) == "function" then
        local okRef, c = pcall(cloneref, s)
        if okRef and c then return c end
    end
    if type(clonereference) == "function" then
        local okRef, c = pcall(clonereference, s)
        if okRef and c then return c end
    end
    return s
end

local Players = svc("Players")
local LocalizationService = svc("LocalizationService")

local LP = Players and Players.LocalPlayer
if (not LP) and Players then
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LP = Players.LocalPlayer
end

local function httpGet(url)
    local req = (type(request) == "function" and request)
        or (type(http_request) == "function" and http_request)
        or (type(syn) == "table" and type(syn.request) == "function" and syn.request)
        or (type(http) == "table" and type(http.request) == "function" and http.request)
    if req then
        local okReq, res = pcall(req, { Url = url, Method = "GET" })
        if okReq and type(res) == "table" then
            local code = tonumber(res.StatusCode) or 0
            if type(res.Body) == "string" and #res.Body > 0 and (res.StatusCode == nil or (code >= 200 and code < 300)) then
                return res.Body, (res.StatusCode or 200)
            end
            if code > 0 then
                return nil, code
            end
        end
    end
    local okHttp, body = pcall(function() return game:HttpGet(url) end)
    if okHttp and type(body) == "string" and #body > 0 then
        return body, 200
    end
    return nil, 0
end

local function safeLoadstring(src)
    if type(loadstring) == "function" then
        return loadstring(src)
    end
    if type(load) == "function" then
        return load(src)
    end
    return nil, "No loadstring/load available"
end

local function ensureFolder(path)
    if type(isfolder) == "function" and type(makefolder) == "function" then
        pcall(function()
            if not isfolder(path) then
                makefolder(path)
            end
        end)
    end
end

local function isFileSafe(path)
    if type(isfile) ~= "function" then return false end
    local ok, res = pcall(isfile, path)
    return ok and res == true
end

local function readFileSafe(path)
    if type(readfile) ~= "function" then return nil end
    if type(isfile) == "function" and not isFileSafe(path) then return nil end
    local ok, data = pcall(readfile, path)
    if ok and type(data) == "string" and #data > 0 then
        return data
    end
    return nil
end

local function writeFileSafe(folder, path, data)
    if type(writefile) ~= "function" then return false end
    if folder and #folder > 0 then
        ensureFolder(folder)
    end
    if isFileSafe(path) then
        local existing = readFileSafe(path)
        if existing == data then
            return true
        end
    end
    local ok = pcall(writefile, path, data)
    return ok == true
end

local function removeFileSafe(path)
    if type(delfile) == "function" and isFileSafe(path) then
        pcall(delfile, path)
    end
end

--=====================================================================
-- 2. Single-Instance Guard & Constants
--=====================================================================

local LAUNCHER_STATE_KEY = "__GakusenLauncherState"
if type(G[LAUNCHER_STATE_KEY]) == "table" and type(G[LAUNCHER_STATE_KEY].unload) == "function" then
    pcall(G[LAUNCHER_STATE_KEY].unload)
end

local EXPECTED_PLACE_ID = 134236830050671

local LAUNCHER_DIR = "GakusenLauncher"
local RAYFIELD_CACHE_PATHS = {
    "GakusenLauncher/rayfield_gen2.lua",
    "GakusenDelivery/rayfield_gen2.lua",
    "GakusenFishing/rayfield_gen2_cache.lua",
}

local MODULES = {
    fish = {
        key = "fish",
        titleEn = "Auto-Fish (Safe Zone)",
        titlePt = "Auto-Fish (Zona Segura)",
        folder = "GakusenFishing",
        autoloadFile = "GakusenFishing/autoload.lua",
        primaryUrl = "https://raw.githubusercontent.com/bloodysouls/xxlolxx/main/gakusen/fish_d9117e.lua",
        mirrorUrl = "https://cdn.jsdelivr.net/gh/bloodysouls/xxlolxx@main/gakusen/fish_d9117e.lua",
    },
    delivery = {
        key = "delivery",
        titleEn = "Auto-Delivery (Tofu)",
        titlePt = "Auto-Delivery (Tofu)",
        folder = "GakusenDelivery",
        autoloadFile = "GakusenDelivery/autoload.lua",
        primaryUrl = "https://raw.githubusercontent.com/bloodysouls/xxlolxx/main/gakusen/delivery_dbd6c0.lua",
        mirrorUrl = "https://cdn.jsdelivr.net/gh/bloodysouls/xxlolxx@main/gakusen/delivery_dbd6c0.lua",
    },
}

local function detectInitialLang()
    local loc = ""
    pcall(function()
        loc = s_lower((LP and LP.LocaleId) or (LocalizationService and LocalizationService.RobloxLocaleId) or "")
    end)
    if s_find(loc, "pt", 1, true) then
        return "PT-BR"
    end
    return "EN"
end

local Config = {
    preferCache = false,
    language = detectInitialLang(),
}

local Runtime = {
    unloaded = false,
    launching = false,
}

local UI = {
    window = nil,
    statusTag = nil,
    statusText = nil,
}

local function trPair(enText, ptText)
    return (Config.language == "PT-BR") and ptText or enText
end

--=====================================================================
-- 3. Rayfield Gen2 Loader & Theme
--=====================================================================

local RAYFIELD_URL = "https://sirius.menu/gen2"
local RAYFIELD_FALLBACK_URL = "https://sirius.menu/rayfield"

local function tryCompileRayfield(src)
    if type(src) ~= "string" or #src < 5000 then return nil end
    if s_match(src, "^%s*<") then return nil end
    local fn = safeLoadstring(src)
    if type(fn) ~= "function" then return nil end
    local okLib, lib = pcall(fn)
    if okLib and type(lib) == "table" and type(lib.CreateWindow) == "function" then
        return lib
    end
    return nil
end

local function loadRayfield()
    if type(writefile) == "function" and type(getcustomasset) == "function" then
        G.RAYFIELD_SECURE = true
    end

    for _, cachePath in ipairs(RAYFIELD_CACHE_PATHS) do
        local cached = readFileSafe(cachePath)
        if cached then
            local lib = tryCompileRayfield(cached)
            if lib then
                return lib
            end
        end
    end

    local body = httpGet(RAYFIELD_URL) or httpGet(RAYFIELD_FALLBACK_URL)
    if body then
        local lib = tryCompileRayfield(body)
        if lib then
            writeFileSafe(LAUNCHER_DIR, RAYFIELD_CACHE_PATHS[1], body)
            return lib
        end
    end

    error("[GakusenLauncher] Failed to load Rayfield Gen2 UI.")
end

local FrutigerMetro = {
    CornerRoundness     = UDim.new(0, 14),
    WindowColor         = ColorSequence.new(Color3.fromRGB(16, 6, 13), Color3.fromRGB(2, 1, 2)),
    ShadowColor         = Color3.fromRGB(0, 0, 0),
    LiveAnimation       = false,
    PillCornerRadius    = UDim.new(1, 0),
    ElementCornerRadius = UDim.new(0, 10),
    SurfaceStroke       = Color3.fromRGB(90, 24, 66),
    ContentColor          = Color3.fromRGB(255, 238, 247),
    TitlingColor          = Color3.fromRGB(255, 255, 255),
    ElementTextHoverColor = Color3.fromRGB(255, 179, 224),
    ActionColor           = Color3.fromRGB(255, 179, 224),
    TabColor      = Color3.fromRGB(255, 255, 255),
    TabBackground = ColorSequence.new(Color3.fromRGB(201, 0, 118), Color3.fromRGB(255, 52, 171)),
    TabStroke     = ColorSequence.new(Color3.fromRGB(255, 179, 224), Color3.fromRGB(255, 52, 171)),
    ElementStroke                  = Color3.fromRGB(110, 28, 80),
    ElementGradient                = ColorSequence.new(Color3.fromRGB(34, 12, 28), Color3.fromRGB(22, 8, 18)),
    ElementStrokeGradient          = ColorSequence.new(Color3.fromRGB(201, 0, 118), Color3.fromRGB(255, 52, 171)),
    ElementTransparency            = 0.05,
    ElementStrokeTransparency      = 0.55,
    ElementStrokeHover             = Color3.fromRGB(255, 52, 171),
    ElementStrokeHoverTransparency = 0.1,
    StatBackground                 = Color3.fromRGB(30, 10, 24),
    AccentColor               = Color3.fromRGB(255, 52, 171),
    AccentStroke              = Color3.fromRGB(255, 179, 224),
    AccentGlow                = 0.6,
    SliderBackground          = Color3.fromRGB(28, 10, 22),
    SliderBackgroundHover     = Color3.fromRGB(40, 14, 32),
    SliderProgress            = ColorSequence.new(Color3.fromRGB(201, 0, 118), Color3.fromRGB(255, 52, 171)),
    SliderStroke              = Color3.fromRGB(110, 30, 80),
    SliderHandle              = Color3.fromRGB(255, 255, 255),
    ToggleTrack               = Color3.fromRGB(44, 16, 36),
    ToggleTrackTransparency   = 0,
    ToggleKnobOff             = Color3.fromRGB(170, 120, 150),
    ToggleKnobOffTransparency = 0,
    DarkToggleOverlay         = false,
    DropdownHighlight         = Color3.fromRGB(120, 0, 72),
    FieldBackground     = Color3.fromRGB(12, 4, 10),
    FieldTransparency   = 0.05,
    FieldGlow           = Color3.fromRGB(201, 0, 118),
    PlaceholderColor    = Color3.fromRGB(150, 100, 130),
    NeutralButton       = Color3.fromRGB(44, 16, 36),
    NeutralButtonHover  = Color3.fromRGB(66, 22, 52),
    NeutralButtonStroke = Color3.fromRGB(120, 40, 90),
    ErrorColor          = Color3.fromRGB(255, 96, 96),
    ErrorStrokeColor    = Color3.fromRGB(255, 140, 130),
}

local PT_BR_UI = {
    ["Gakusen Suite"] = "Gakusen Suite",
    ["Launcher"] = "Launcher",
    ["Select Script"] = "Selecionar Script",
    ["Load Auto-Fish (Safe Zone)"] = "Carregar Auto-Fish (Zona Segura)",
    ["Starts the Gakusen Fishing automation suite with Staff Detector & Server-Hop."] = "Inicia a suite de pesca automatica com Detector de Staff & Server-Hop.",
    ["Load Auto-Delivery (Tofu)"] = "Carregar Auto-Delivery (Tofu)",
    ["Starts the Tofu Delivery automation suite with 195 preset No-Go zones & Server-Hop."] = "Inicia a suite de entregas Tofu com 195 zonas No-Go padrao & Server-Hop.",
    ["Cache & Updates"] = "Cache & Atualizacoes",
    ["Prefer Cached Build (Instant Offline Boot)"] = "Preferir Build em Cache (Boot Instantaneo)",
    ["Uses saved autoload.lua when available instead of fetching GitHub on every launch."] = "Usa o autoload.lua salvo quando disponivel sem baixar do GitHub toda vez.",
    ["Force Update Both Scripts"] = "Atualizar Cache dos 2 Scripts",
    ["Downloads fresh copies from GitHub into autoload.lua without launching."] = "Baixa copias novas do GitHub para autoload.lua sem abrir nenhum script ainda.",
    ["Clear Local Caches"] = "Limpar Caches Locais",
    ["Settings"] = "Configuracoes",
    ["Environment"] = "Ambiente",
    ["Preferences"] = "Preferencias",
    ["Language / Idioma"] = "Idioma / Language",
    ["Close Launcher"] = "Fechar Launcher",
    ["Status"] = "Status",
}

--=====================================================================
-- 4. Validation, Clean Unload & Script Boot
--=====================================================================

local function setStatus(text, tagText, tagColor)
    if UI.statusText and type(UI.statusText.Set) == "function" then
        pcall(UI.statusText.Set, UI.statusText, text)
    end
    if tagText and UI.statusTag and type(UI.statusTag.Set) == "function" then
        pcall(UI.statusTag.Set, UI.statusTag, {
            text = tagText,
            color = tagColor or Color3.fromRGB(235, 168, 70),
        })
    end
end

local function notify(title, content, duration)
    if UI.window and (not UI.window.unloaded) and type(UI.window.Notify) == "function" then
        pcall(UI.window.Notify, UI.window, {
            title = title,
            content = content,
            duration = duration or 4,
        })
    end
end

local function compileValidated(src)
    if type(src) ~= "string" or #src < 5000 then
        return nil, "Payload too small or empty"
    end
    if s_match(src, "^%s*<") then
        return nil, "Server returned HTML instead of Luau script"
    end
    local fn, loadErr = safeLoadstring(src)
    if type(fn) ~= "function" then
        return nil, tostring(loadErr or "loadstring failed")
    end
    return fn, nil
end

local function fetchAndCompileModule(mod, allowCacheFirst)
    if allowCacheFirst then
        local cached = readFileSafe(mod.autoloadFile)
        if cached then
            local fnC = compileValidated(cached)
            if fnC then
                return fnC, cached, "cache"
            end
        end
    end

    local lastErr = "Network request failed"
    for _, url in ipairs({ mod.primaryUrl, mod.mirrorUrl }) do
        local body, code = httpGet(url)
        if body then
            local fn, compErr = compileValidated(body)
            if fn then
                return fn, body, "network"
            end
            lastErr = compErr or "Invalid script payload"
        elseif code and code ~= 0 then
            lastErr = "HTTP " .. tostring(code)
        end
    end

    local fallback = readFileSafe(mod.autoloadFile)
    if fallback then
        local fnF = compileValidated(fallback)
        if fnF then
            return fnF, fallback, "cache-fallback"
        end
    end

    return nil, nil, lastErr
end

local function unloadLauncherWindow()
    if Runtime.unloaded then return end
    Runtime.unloaded = true
    if UI.window and (not UI.window.unloaded) and type(UI.window.Unload) == "function" then
        pcall(UI.window.Unload, UI.window)
    end
    local deadline = os_clock() + 0.45
    while UI.window and (not UI.window.unloaded) and os_clock() < deadline do
        task.wait(0.05)
    end
    -- Give Rayfield Gen2 & Roblox UI cleanup a moment to detach cleanly before next CreateWindow
    task.wait(0.25)
    G[LAUNCHER_STATE_KEY] = nil
end

local function launchModule(modKey)
    if Runtime.unloaded or Runtime.launching then return end
    local mod = MODULES[modKey]
    if not mod then return end

    Runtime.launching = true
    local label = trPair(mod.titleEn, mod.titlePt)
    setStatus(
        trPair("Downloading & compiling ", "Baixando e compilando ") .. label .. "...",
        "LOADING",
        Color3.fromRGB(95, 175, 255)
    )

    task.spawn(function()
        local fn, src, sourceOrErr = fetchAndCompileModule(mod, Config.preferCache)
        if not fn then
            Runtime.launching = false
            local errText = tostring(sourceOrErr or "Unknown error")
            setStatus(
                trPair("Failed to load ", "Falha ao carregar ") .. label .. ": " .. errText,
                "ERROR",
                Color3.fromRGB(255, 96, 96)
            )
            notify(
                trPair("Launch Failed", "Falha ao Carregar"),
                label .. ": " .. errText,
                6
            )
            return
        end

        if sourceOrErr == "network" then
            writeFileSafe(mod.folder, mod.autoloadFile, src)
        end

        setStatus(
            trPair("Unloading launcher & starting ", "Fechando launcher e iniciando ") .. label .. "...",
            "READY",
            Color3.fromRGB(80, 200, 120)
        )
        task.wait(0.08)

        -- Unload the launcher UI cleanly BEFORE executing the target script
        unloadLauncherWindow()

        local okRun, runErr = pcall(fn)
        if not okRun then
            warn("[GakusenLauncher] Module execution error (" .. mod.key .. "): " .. tostring(runErr))
        end
    end)
end

--=====================================================================
-- 5. Build Launcher UI
--=====================================================================

local function buildDiagSummary()
    local execName = "Unknown"
    if type(identifyexecutor) == "function" then
        local ok, n = pcall(identifyexecutor)
        if ok and type(n) == "string" and #n > 0 then execName = n end
    elseif type(getexecutorname) == "function" then
        local ok, n = pcall(getexecutorname)
        if ok and type(n) == "string" and #n > 0 then execName = n end
    end
    local hasHttp = (type(request) == "function" or type(http_request) == "function" or (type(syn) == "table" and type(syn.request) == "function")) and "request" or "HttpGet"
    local hasFs = (type(writefile) == "function" and type(readfile) == "function") and "OK" or "Missing"
    local hasLdr = (type(loadstring) == "function" or type(load) == "function") and "OK" or "Missing"
    local placeWarn = (game.PlaceId == EXPECTED_PLACE_ID) and "Gakusen (OK)" or ("PlaceId " .. tostring(game.PlaceId))
    return s_format("Executor: %s | HTTP: %s | FS: %s | Loader: %s | %s", execName, hasHttp, hasFs, hasLdr, placeWarn)
end

local Rayfield = loadRayfield()
local Window = Rayfield:CreateWindow({
    name = "Gakusen Suite",
    subtitle = "Hub Launcher",
    theme = FrutigerMetro,
    sidebarLayout = true,
    showName = "Gakusen",
    locale = (Config.language == "PT-BR") and "pt-br" or "en",
    translations = {
        ["pt-br"] = PT_BR_UI,
    },
    configuration = {
        autoSave = false,
        autoLoad = false,
    },
})

UI.window = Window
if type(Window.CreateTag) == "function" then
    UI.statusTag = Window:CreateTag({
        text = "STANDBY",
        color = Color3.fromRGB(235, 168, 70),
    })
end

G[LAUNCHER_STATE_KEY] = {
    unload = unloadLauncherWindow,
    runtime = Runtime,
    config = Config,
}

local TabLauncher = Window:CreateTab({ name = "Launcher" })
TabLauncher:CreateSection({ name = "Select Script" })

UI.statusText = TabLauncher:CreateText({
    name = "Status",
    text = trPair("Ready. Choose a module below to load.", "Pronto. Escolha um modulo abaixo para carregar."),
})

TabLauncher:CreateButton({
    name = "Load Auto-Fish (Safe Zone)",
    description = "Starts the Gakusen Fishing automation suite with Staff Detector & Server-Hop.",
    callback = function()
        launchModule("fish")
    end,
})

TabLauncher:CreateButton({
    name = "Load Auto-Delivery (Tofu)",
    description = "Starts the Tofu Delivery automation suite with 195 preset No-Go zones & Server-Hop.",
    callback = function()
        launchModule("delivery")
    end,
})

TabLauncher:CreateSection({ name = "Cache & Updates" })

TabLauncher:CreateToggle({
    name = "Prefer Cached Build (Instant Offline Boot)",
    description = "Uses saved autoload.lua when available instead of fetching GitHub on every launch.",
    value = Config.preferCache,
    callback = function(v)
        Config.preferCache = v == true
    end,
})

TabLauncher:CreateButton({
    name = "Force Update Both Scripts",
    description = "Downloads fresh copies from GitHub into autoload.lua without launching.",
    callback = function()
        if Runtime.launching or Runtime.unloaded then return end
        Runtime.launching = true
        setStatus(trPair("Updating caches from GitHub...", "Atualizando caches do GitHub..."), "UPDATING", Color3.fromRGB(95, 175, 255))
        task.spawn(function()
            local updated = {}
            for _, mod in pairs(MODULES) do
                local fn, src = fetchAndCompileModule(mod, false)
                if fn and src then
                    if writeFileSafe(mod.folder, mod.autoloadFile, src) then
                        table.insert(updated, mod.key)
                    end
                end
            end
            Runtime.launching = false
            if #updated == 2 then
                setStatus(trPair("Updated both scripts in autoload.lua.", "Ambos os scripts atualizados em autoload.lua."), "STANDBY", Color3.fromRGB(80, 200, 120))
                notify("Cache Updated", trPair("Fishing & Delivery cached cleanly.", "Fishing e Delivery atualizados no cache."), 4)
            else
                setStatus(trPair("Partial update (" .. tostring(#updated) .. "/2).", "Atualizacao parcial (" .. tostring(#updated) .. "/2)."), "WARN", Color3.fromRGB(235, 168, 70))
                notify("Cache Warning", trPair("Updated " .. tostring(#updated) .. "/2 scripts.", "Atualizados " .. tostring(#updated) .. "/2 scripts."), 5)
            end
        end)
    end,
})

TabLauncher:CreateButton({
    name = "Clear Local Caches",
    callback = function()
        if Runtime.launching or Runtime.unloaded then return end
        removeFileSafe(MODULES.fish.autoloadFile)
        removeFileSafe(MODULES.delivery.autoloadFile)
        for _, p in ipairs(RAYFIELD_CACHE_PATHS) do
            removeFileSafe(p)
        end
        setStatus(trPair("Cleared cached scripts & UI.", "Caches locais removidos."), "STANDBY", Color3.fromRGB(235, 168, 70))
        notify("Cache", trPair("Cleared cached scripts & UI.", "Caches locais removidos."), 3)
    end,
})

local TabSettings = Window:CreateTab({ name = "Settings" })
TabSettings:CreateSection({ name = "Environment" })
TabSettings:CreateText({
    name = "Diagnostics",
    text = buildDiagSummary(),
})

TabSettings:CreateSection({ name = "Preferences" })
TabSettings:CreateDropdown({
    name = "Language / Idioma",
    options = { "English (en)", "Portugues (pt-br)" },
    value = (Config.language == "PT-BR") and "Portugues (pt-br)" or "English (en)",
    callback = function(opt)
        local chosen = tostring(type(opt) == "table" and opt[1] or opt)
        local targetLocale = s_find(chosen, "pt-br", 1, true) and "pt-br" or "en"
        Config.language = (targetLocale == "pt-br") and "PT-BR" or "EN"
        pcall(function() Window:SetLocale(targetLocale) end)
        notify("Language", "Locale: " .. targetLocale, 3)
    end,
})

TabSettings:CreateButton({
    name = "Close Launcher",
    callback = function()
        task.spawn(unloadLauncherWindow)
    end,
})
