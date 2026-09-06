# Standalone forms

## Host view attachment

`router.attach_view(owner, spec)` installs a single-owner presentation layer after
normal Router setup and returns an idempotent detach function. spec accepts
`options` (presentation/hints/keys/picker), `decorate_backend(base)`, and
`coordinator`. Only preview_toggle/allocation_cycle/preview_focus keys may be
overridden. It cannot register Nodes, change scopes or repeat setup.
Same-owner replacement invalidates older detach functions; a different owner
is rejected. Detach restores the underlying config and restores coordination only
if that attachment still owns it. Test: `tests/view_attachment.lua`.

`require('router.forms')` owns reusable menus outside the navigation tree.
Tree navigation still uses `router.open`; forms do not manufacture hidden nodes.
There is no Workbench dependency.

## Embedded target list

```lua
local form = require('router.forms').open({
  container = parent_window,
  row = 4, -- reserved host header; width and remaining height follow parent
  items = { { text = 'First', id = 'first' } },
  density = 'comfortable', -- three rows; otherwise one
  on_confirm = function(item, handle)
    activate(item.id, function() handle.close() end)
  end,
})
```

`form.win` and `form.buf` identify the owned surface. `close()` is idempotent.
Confirmation never closes automatically: a host transaction may retain outgoing
content until its incoming frontend commits. `q`/Esc dismiss; j/k/arrows select.
Closing the parent retires its form; resize follows the parent envelope. The form
mounts above descendant windows, without an empty transition shield.

Optional host policy: `filetype`, `empty_text`, `selection_hl`, `rail_hl`,
`style(win)`, `on_mount(handle)`, `on_close(handle)`, `on_dismiss(handle)`.
The host can acquire/release cursor policy through mount/close callbacks.
Neutral default highlight groups are Visual and Special.

## Floating menu

`forms.floating(opts)` routes a custom target source to the same Volt Picker engine
as Router. It returns the existing opaque picker handle (current, snapshot,
refresh, focus_list, set_status). `forms.is_alive(handle)` and
`forms.destroy(handle, reason)` manage its lifecycle. With no handle, is_alive
reports whether that engine already has an active view.

Presentation, formatting, hints and action callbacks are caller configuration.
Floating forms require Volt Picker and its Volt/Snacks dependencies; embedded
lists require only Neovim. Neither form loads Workbench or a user configuration.

## Isolated tests

Run from this repository with `nvim --headless -u NONE -i NONE` and dofile either
`tests/forms_standalone.lua` or `tests/forms_floating.lua`. Floating tests use the
sibling Volt Picker checkout and installed Volt/Snacks; `VOLT_RTP`/`SNACKS_RTP`
override those dependency paths. They remove the user's config from runtimepath.
