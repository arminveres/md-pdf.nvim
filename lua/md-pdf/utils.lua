local M = {}

---@class SemanticVersion
---@field major integer
---@field minor integer
---@field patch integer?
---@field build_num integer?
---@field prerelease string?
---@field build string?
local SemanticVersion = {}
SemanticVersion.__index = SemanticVersion

M.log = {}

---@param str string Log Message
function M.log.info(str)
    if type(str) ~= "string" then
        str = tostring(str)
    end
    pcall(vim.notify, "md-pdf: " .. str)
end

---@param str string Log Message
function M.log.warn(str)
    if type(str) ~= "string" then
        str = tostring(str)
    end
    pcall(vim.notify, "md-pdf: " .. str, vim.log.levels.WARN)
end

---@param str string Log Message
function M.log.error(str)
    if type(str) ~= "string" then
        str = tostring(str)
    end
    pcall(vim.notify, "md-pdf: " .. str, vim.log.levels.ERROR)
end

--- Parse semver into a table with components. Support following formats:
--- - `1.2`
--- - `v1.2.3`
--- - `1.2.3`
--- - `v1.2.3.4`
--- - `1.2.3.4`
--- - `1.2.3.4-beta`
--- - `1.2.3-alpha.1`
---@param version string
---@return SemanticVersion?
function M.parse_semver(version)
    local full = version:match("%d+%.%d+[%.%d]*[%-%.%w]*[%+%.%w]*")
    if not full then
        return nil
    end
    local core, prerelease, build = full:match("^([%d%.]+)%-?([^%+]*)%+?(.*)$")
    local parts = vim.split(core, ".", { plain = true, trimempty = true })

    return {
        major = tonumber(parts[1]),
        minor = tonumber(parts[2]),
        patch = tonumber(parts[3]),
        build_num = tonumber(parts[4]),
        prerelease = prerelease ~= "" and prerelease or nil,
        build = build ~= "" and build or nil,
        full = full,
    }
end

return M
