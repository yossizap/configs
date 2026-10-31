-- Load Anavim's Packer declarations without loading plugin configuration first.
local config_dir = assert(os.getenv('ANAVIM_CONFIG_DIR'), 'ANAVIM_CONFIG_DIR is required')
local path = config_dir .. '/lua/plugins.lua'
local file = assert(io.open(path, 'r'))
local source = file:read('*a')
file:close()
local declarations = source:match('(.-)%-%- plugin specific configs go here')
assert(declarations, 'Anavim plugin declaration marker is missing: ' .. path)

-- Anavim uses the pre-rewrite nvim-treesitter API. Its current main branch
-- removed that API; upstream keeps the master branch for this configuration.
local old_spec = "use {'nvim-treesitter/nvim-treesitter', run = ':TSUpdate'}"
local new_spec = "use {'nvim-treesitter/nvim-treesitter', branch = 'master', run = ':TSUpdate'}"
if declarations:find(old_spec, 1, true) then
  declarations = declarations:gsub(old_spec:gsub('([^%w])', '%%%1'), new_spec)
else
  assert(declarations:find(new_spec, 1, true), 'Anavim Treesitter declaration changed: ' .. path)
end

DATA_PATH = vim.fn.stdpath('data')
assert(loadstring(declarations .. '\nreturn packer\n', '@' .. path))()

vim.api.nvim_create_autocmd('User', {
  pattern = 'PackerComplete',
  once = true,
  callback = function()
    vim.cmd('quitall')
  end,
})
