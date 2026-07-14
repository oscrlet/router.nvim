# Snacks source preview audit

Reference for which snacks.nvim picker source each router subtree wraps and
the preview behaviour we expect snacks to provide. The renderer never
injects a `format` or `preview` field for source-backed nodes — snacks
owns the per-source pipeline, defined in
`lua/snacks/picker/config/sources.lua` upstream — so the table below is
also the regression checklist after a snacks upgrade.

The automated counterpart lives at
`test/spec/preview_audit_spec.lua` (plenary busted). It walks every
registered source-backed leaf and asserts that the renderer:

* forwards `opts.source` unchanged,
* never populates `opts.items` or `opts.format`,
* never sets `opts.preview = false`,
* uses a source name that snacks recognises.

## Source coverage

| Subtree node id              | Snacks source           | Preview rendering (snacks default)              |
| ---------------------------- | ----------------------- | ----------------------------------------------- |
| `files_find_files`           | `files`                 | file contents w/ syntax highlight + cursor jump |
| `files_oldfiles`             | `recent`                | file contents (recent files)                    |
| `files_buffers`              | `buffers`               | buffer contents w/ ft + cursor                  |
| `search_grep`                | `grep`                  | match line context in file                      |
| `search_find`                | `files`                 | file contents                                   |
| `search_symbol`              | `lsp_workspace_symbols` | symbol location in file                         |
| `lsp_definitions`            | `lsp_definitions`       | definition site, file ft                        |
| `lsp_references`             | `lsp_references`        | reference site, file ft                         |
| `lsp_implementations`        | `lsp_implementations`   | impl site, file ft                              |
| `lsp_type_definitions`       | `lsp_type_definitions`  | type def site, file ft                          |
| `lsp_doc_symbols`            | `lsp_symbols`           | symbol location in current buffer               |
| `lsp_ws_symbols`             | `lsp_workspace_symbols` | symbol location across workspace                |
| `lsp_diagnostics`            | `diagnostics`           | diagnostic location + message panel             |
| `git_status`                 | `git_status`            | `git diff` for file                             |
| `git_log`                    | `git_log`               | `git show` for commit                           |
| `git_branches`               | `git_branches`          | `git log` for branch                            |
| `git_stash`                  | `git_stash`             | stash diff                                      |
| `git_bcommits`               | `git_log_file`          | `git show` for buffer commit                    |
| `git_diff`                   | `git_diff`              | unified diff hunk view                          |
| `buffers`                    | `buffers`               | buffer contents                                 |
| `diagnostics`                | `diagnostics`           | diagnostic location + message panel             |
| `help_keymaps`               | `keymaps`               | mapping descriptor preview                      |
| `help_commands`              | `commands`              | command descriptor preview                      |
| `help_help_tags`             | `help`                  | `:help` topic body                              |
| `utility_notifications`      | `notifications`         | notification message body                       |
| `utility_pickers`            | `pickers`               | picker meta info                                |

## Custom-item nodes (router owns format, preview off unless opted in)

| Node id                      | Behaviour                                                    |
| ---------------------------- | ------------------------------------------------------------ |
| `root`, `files`, `search`, `lsp`, `git`, `help`, `utility`, `search_kind` | menu list, no preview |
| `clipboard`                  | text preview via `picker_opts.preview = "preview"` + items carry `preview = { text, ft }` |

## Manual smoke procedure

Run inside a real buffer with a colorscheme loaded:

1. `:Router` → step into each top-level subtree and confirm the root menu
   has no preview pane (`layout.preview = false`).
2. From `files`: confirm `Find files (cwd)`, `Recent files`, `Open buffers`
   each open with the snacks file preview pane (right or bottom depending
   on layout preset).
3. From `search`: pick scope `cwd` → kind `grep`; type a query; confirm
   match-line preview with surrounding context. Repeat with `find` and
   `symbol`.
4. From `git`: walk through `status`, `log`, `branches`, `stash`,
   `bcommits`, `diff`; confirm each has its standard preview (diff for
   status/diff, `git show` for log/bcommits, `git log` for branches,
   stash diff for stash).
5. From `lsp` (in a buffer with an LSP attached): walk
   `definitions`/`references`/`implementations`/`type_definitions`/
   `doc_symbols`/`ws_symbols`/`diagnostics`; preview must show file +
   highlighted location.
6. From `help`: `keymaps` previews mapping descriptor; `commands`
   previews command spec; `help_tags` previews `:help` body.
7. From `utility`: `notifications` previews message; `pickers` previews
   meta. `zoxide` opens custom item list (no preview pane expected).
8. From `clipboard`: confirm preview pane shows the full yanked text with
   text filetype.
9. `Q`/`<Esc>` returns through stack; reopening reuses previous prompt
   (snapshot restore).

If any step shows the snacks "no preview available" placeholder for a
source-backed node, that is a regression — file an issue with the node id.
