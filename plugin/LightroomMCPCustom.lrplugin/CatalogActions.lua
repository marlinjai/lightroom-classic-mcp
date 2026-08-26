local ActionUtils = require "ActionUtils"

local CatalogActions = {}

local function findFolderByPath(catalog, path)
    local function walk(folders)
        for _, folder in ipairs(folders or {}) do
            if folder:getPath() == path then
                return folder
            end
            local found = walk(folder:getChildren())
            if found then
                return found
            end
        end
        return nil
    end
    return walk(catalog:getFolders())
end

function CatalogActions.getSelectedPhotos(params)
    local catalog = ActionUtils.getCatalog()
    local limit = 200
    if params and params.limit then
        local parsed = tonumber(params.limit)
        if parsed and parsed > 0 then
            limit = math.floor(parsed)
        end
    end

    local result = {}
    local total = 0

    catalog:withReadAccessDo(function()
        local photos = catalog:getTargetPhotos() or {}
        total = #photos
        local count = math.min(total, limit)
        for i = 1, count do
            result[#result + 1] = ActionUtils.photoToSummary(photos[i])
        end
    end)

    return {
        total_selected = total,
        returned = #result,
        photos = result,
    }
end

function CatalogActions.getActivePhoto(_)
    local catalog = ActionUtils.getCatalog()
    local summary = nil

    catalog:withReadAccessDo(function()
        local active = catalog:getTargetPhoto()
        if not active then
            error("No active photo selected")
        end
        summary = ActionUtils.photoToSummary(active)
    end)

    if not summary then
        error("No active photo selected")
    end

    return {
        photo = summary,
    }
end

function CatalogActions.findPhotoByPath(params)
    if not params or type(params.path) ~= "string" or params.path == "" then
        error("path is required")
    end

    local catalog = ActionUtils.getCatalog()
    local photo = nil

    catalog:withReadAccessDo(function()
        photo = catalog:findPhotoByPath(params.path)
    end)

    if not photo then
        return {
            found = false,
            path = params.path,
        }
    end

    return {
        found = true,
        photo = ActionUtils.photoToSummary(photo),
    }
end

function CatalogActions.getFolders(params)
    local catalog = ActionUtils.getCatalog()
    local includeCounts = params and params.include_photo_counts == true
    local parentPath = nil
    if params and type(params.parent_path) == "string" and params.parent_path ~= "" then
        parentPath = params.parent_path
    end

    local result = {}

    catalog:withReadAccessDo(function()
        local folders
        if parentPath then
            local parent = findFolderByPath(catalog, parentPath)
            if not parent then
                error("Folder not found: " .. parentPath)
            end
            folders = parent:getChildren() or {}
        else
            folders = catalog:getFolders() or {}
        end

        for _, folder in ipairs(folders) do
            local entry = {
                name = folder:getName(),
                path = folder:getPath(),
            }
            local okChildren, children = pcall(function()
                return folder:getChildren()
            end)
            if okChildren and children then
                entry.child_folder_count = #children
            end
            if includeCounts then
                local okPhotos, photos = pcall(function()
                    return folder:getPhotos(false)
                end)
                if okPhotos and photos then
                    entry.photo_count = #photos
                end
            end
            result[#result + 1] = entry
        end
    end)

    return {
        folders = result,
        count = #result,
        parent_path = parentPath,
    }
end

function CatalogActions.getFolderPhotos(params)
    if not params or type(params.path) ~= "string" or params.path == "" then
        error("path is required")
    end

    local catalog = ActionUtils.getCatalog()
    local offset = 0
    if params.offset then
        local parsed = tonumber(params.offset)
        if parsed and parsed > 0 then
            offset = math.floor(parsed)
        end
    end
    local limit = 200
    if params.limit then
        local parsed = tonumber(params.limit)
        if parsed and parsed > 0 then
            limit = math.floor(parsed)
        end
    end
    local includeChildren = params.include_children == true

    local result = {}
    local total = 0

    catalog:withReadAccessDo(function()
        local folder = findFolderByPath(catalog, params.path)
        if not folder then
            error("Folder not found: " .. params.path)
        end
        local photos = folder:getPhotos(includeChildren) or {}
        total = #photos
        local lastIndex = math.min(total, offset + limit)
        for i = offset + 1, lastIndex do
            result[#result + 1] = ActionUtils.photoToSummary(photos[i])
        end
    end)

    return {
        path = params.path,
        total = total,
        offset = offset,
        returned = #result,
        photos = result,
    }
end

function CatalogActions.setSelection(params)
    if not params or type(params.local_ids) ~= "table" or #params.local_ids == 0 then
        error("local_ids is required")
    end

    local photos = ActionUtils.resolvePhotos(params)
    if not photos or #photos == 0 then
        error("No photos resolved from local_ids")
    end

    local active = photos[1]
    local others = {}
    for i = 2, #photos do
        others[#others + 1] = photos[i]
    end

    local catalog = ActionUtils.getCatalog()
    catalog:setSelectedPhotos(active, others)

    return {
        selected = #photos,
        active_local_id = active.localIdentifier,
    }
end

function CatalogActions.createVirtualCopy(params)
    local catalog = ActionUtils.getCatalog()
    local photos = ActionUtils.resolvePhotos(params)
    if not photos or #photos == 0 then
        error("No target photos found")
    end

    local created = 0
    local failures = {}

    catalog:withWriteAccessDo("MCP Create Virtual Copies", function()
        for _, photo in ipairs(photos) do
            local ok, err = pcall(function()
                catalog:createVirtualCopies(nil)
            end)
            if ok then
                created = created + 1
            else
                failures[#failures + 1] = {
                    local_id = photo.localIdentifier,
                    error = tostring(err),
                }
            end
        end
    end)

    return {
        requested = #photos,
        created = created,
        failures = failures,
    }
end

return CatalogActions
