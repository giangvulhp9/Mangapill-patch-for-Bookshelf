-- This is the only file loaded automatically. Leave Bookshelf and MangaDex intact.
local patch = require("userpatch")
local logger = require("logger")
local root = require("datastorage"):getPatchesDir() .. "/mangapill/"
local spec, worker, store, bindReader
if type(patch.registerPatchPluginFunc) ~= "function" then
    logger.warn("MangaPill: KOReader user patch hook unavailable")
    return
end

local function register()
    -- The user-patch callback receives the prototype. Use the newly created instance.
    local bs = require("pluginloader"):getPluginInstance("bookshelf")
    if not bs or (bs.SOURCE_API or 0) < 1 or not bs.registerSource then
        logger.warn("MangaPill: Bookshelf source API v1 required")
        return
    end
    if not spec then
        local parser = dofile(root .. "parser.lua")
        local cache = require("datastorage"):getFullDataDir() .. "/cache/bookshelf-mangapill"
        assert(require("util").makePath(cache))
        worker = dofile(root .. "worker.lua")(parser, cache)
        store = dofile(root .. "store.lua")(cache)
        spec, bindReader = dofile(root .. "source.lua")(worker, store, dofile(root .. "batch.lua"),
            dofile(root .. "library.lua"), dofile(root .. "storage.lua"), dofile(root .. "progress.lua"),
            dofile(root .. "badges.lua"), dofile(root .. "reader.lua"))
    end
    local ok, reason = bs:registerSource("mangapill", spec)
    if not ok then logger.warn("MangaPill registration failed", reason) end
    -- Register only an event listener, never a Plugin Manager entry.
    if ok and bs.ui and bs.ui.registerModule and not bs.ui.mangapill_events then
        local listener = require("ui/widget/container/inputcontainer"):new{
            onCloseDocument=function()
                local doc, ds = bs.ui.document, bs.ui.doc_settings
                if doc and doc.file and ds then
                    local saved, why = pcall(store.recordProgress, doc.file, ds)
                    if not saved then logger.warn("MangaPill read status", why) end
                end
            end,
            onSuspend=worker.pause, onResume=worker.resume,
            onExit=worker.shutdown, onRestart=worker.shutdown,
            onPowerOff=worker.shutdown, onReboot=worker.shutdown,
        }
        bs.ui:registerModule("mangapill_events", listener)
        if bs.ui.document then bindReader(bs.ui, listener) end
    end
end

patch.registerPatchPluginFunc("bookshelf", function()
    local ok, err = pcall(register)
    if not ok then logger.warn("MangaPill initialization failed", err) end
end)
