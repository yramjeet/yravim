# yravim

Personal Neovim config — minimal, dark, no plugin manager.

Lives at `~/fafo/yravim`, symlinked to `~/.config/nvim`.

## LSP setup

Each language server is configured in `lua/lsp/init.lua`. Servers are
gated by `vim.fn.executable()`, so a missing tool silently no-ops —
install only what you use. Run `:LspStatus` inside nvim to see what's
detected and what's attached.

### Tool dirs on PATH

`init.lua` prepends these to nvim's own `$PATH` at startup, so installed
tools are findable without touching your shell rc:

```
~/go/bin       ~/.bun/bin       ~/.cargo/bin
```

If you install a tool elsewhere, add its dir to the loop in `init.lua`.

### Install commands

JS uses the bun-as-node shim (`~/.bun/bin/node` → bun). Python likewise.
Bun's Node.js compatibility covers what these LSPs need.

| Language        | Server          | Install                                                                  |
| --------------- | --------------- | ------------------------------------------------------------------------ |
| TypeScript / JS | `ts_ls`         | `bun install -g typescript typescript-language-server`                   |
| HTML            | `html`          | `bun install -g vscode-langservers-extracted`                            |
| Python          | `pyright`       | `bun install -g pyright`                                                 |
| Go              | `gopls`         | `go install golang.org/x/tools/gopls@latest`                             |
| Rust            | `rust_analyzer` | `rustup component add rust-analyzer`                                     |
| C / C++         | `clangd`        | `brew install llvm` (clangd ships with the toolchain)                    |

### bun-as-node shim

JS-based LSPs ship as `#!/usr/bin/env node` scripts. Bun replaces `node`
via a shell shim at `~/.bun/bin/node`:

```sh
#!/bin/sh
exec /Users/ramjeet.yadav/.bun/bin/bun "$@"
```

If a JS tool ever misbehaves under bun, install real node alongside
(`brew install node`) — `env node` will pick the real one first if it's
earlier on PATH, or you can delete the shim.

### Per-buffer keymaps (active when an LSP attaches)

| Key          | Action                |
| ------------ | --------------------- |
| `gd`         | go to definition      |
| `gD`         | go to declaration     |
| `gi`         | go to implementation  |
| `gr`         | find references       |
| `K`          | hover docs            |
| `<leader>rn` | rename symbol         |
| `<leader>ca` | code action           |
| `<leader>F`  | format buffer (async) |

### Verifying

```
:LspStatus              " configured servers + clients on current buffer
:checkhealth vim.lsp    " deep diagnostic from Neovim itself
:LspLog                 " path to ~/.local/state/nvim/lsp.log
```
