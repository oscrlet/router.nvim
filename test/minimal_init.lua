-- Minimal init for running the router.nvim plenary specs in isolation.
-- Usage:
--   nvim --headless -u test/minimal_init.lua \
--     -c "PlenaryBustedDirectory test/spec/ { minimal_init = 'test/minimal_init.lua' }" -c "qa!"
-- or a single file:
--   nvim --headless -u test/minimal_init.lua \
--     -c "PlenaryBustedFile test/spec/<name>_spec.lua" -c "qa!"
--
-- Each spec stubs _G.Snacks itself, so snacks.nvim is not on the runtimepath.
local here = vim.fn.fnamemodify(vim.fn.resolve(debug.getinfo(1, "S").source:sub(2)), ":p:h:h")
vim.opt.runtimepath:append(here)
vim.opt.runtimepath:append(vim.fn.expand("~/.local/share/nvim/lazy/plenary.nvim"))
vim.cmd("runtime plugin/plenary.vim")
