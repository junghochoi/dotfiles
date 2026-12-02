# commit-history.nvim

`:CommitHistoryView` opens a new tab for reviewing your Fig or jj stack as
side-by-side diffs: every draft commit around the checked-out commit, the Piper
base it sits on, and your uncommitted local changes.

Running it again refreshes the open view and jumps to its tab: the stack, local
changes, and the working copy pane are re-read, so amends, commits, evolves, and
edits made outside Neovim show up. `R` in the sidebar does the same, and
switching to the tab refreshes it automatically.

```
 Commit History IngestTaskCleanup       BEFORE  parent: Add MediaAcquisitionTask to TaskInfo (cl/1023036825)
 google3/contentads/drx/video/creatives/ AFTER   Add MediaAcquisitionTask handler (cl/1023036826)
 Commits
 ○   Route a fraction of ingest v1 jobs…  1
 │ ◌ Local changes                  clean
 ├─╯
▌@   Add MediaAcquisitionTask handler…   2
 ○   Add MediaAcquisitionTask to Task… ✓ ✉
 ◆   Piper 1023841825

 Files · Add MediaAcquisitionTask handl… (5)
▸ M BUILD  ingest
  A mediaacquisition.go  ingest/handlers
```

- `@` is the checked-out commit. Local changes always branch off it, because
  that's what they're diffed against; commits above `@` are shown separately.
- `▌` marks the rows included in the current diff. The pane headers name both
  sides by title and CL number.
- Badges: `✓` LGTM, `✉` mailed, `` unresolved comments, `empty` no file
  changes.

## Unified diff

`gu` (in the sidebar or a read-only diff pane; the editable working copy keeps
Vim's `gu`) swaps the side-by-side panes for one
full-width pane, which suits narrow screens. Removed lines sit above the lines
that replaced them, the gutter shows old and new line numbers, and unchanged
stretches fold beyond `diffopt`'s `context:` (6 by default). `]c` / `[c` jump
between hunks, and the cursor stays on the same source line when you toggle.
The choice sticks across files; set `diff_view = "unified"` to start in it.
The unified pane is read-only, so toggle back to edit the working copy or use
`do`. Merge conflicts keep their merge layouts.

## jj

```
 Commits
 @ (no description set)                    empty
▌○ Move ingest safety-control checks into…
 ○ Move ingest quota enforcement into a… ↑ ✉
 ◆ Piper 1026481385
```

- There is no Local changes row: in jj the working copy is the `@` commit, so
  it's drawn like any other commit, with its title, CL, and badges.
- The stack is the mutable commits on `@`'s line of history, on top of
  `heads(::@ & immutable())`.
- When a diff ends at `@`, the AFTER pane is the real file, so you can edit it
  there and `do` reverts a hunk. Every other diff, including commits above a
  mid-stack `@`, is read-only.
- An empty `@` (after `jj new`) opens the view on its parent instead.
- Saving a file rewrites `@` and rebases what's above it, so a save reloads the
  whole stack, not just the working copy.
- jj keeps conflicts inside commits, so there's no interrupted-operation
  banner; a conflicted commit gets a `conflict` badge and `[conflict]` in the
  pane header. `↑` marks a CL whose local commit needs `jj upload`.

## Resolving merge conflicts

```
 ⚠ evolve in progress · 1 unresolved file
   hg resolve --mark, then hg evolve --continue
 Commits
▌◌   Local changes          1 unresolved · 1 file
 @   B: edit f line 1
 │ * C: edit f line 3                      orphan
 │ x B: edit f line 1                    obsolete
 ├─╯
 ○   A: edit g
 Conflicts · Local changes (1)
▸ U f.go 1
```

- Unresolved files are listed in a `Conflicts` section above `Files` with their
  live remaining marker count (`1`, or `✓` once cleared) and open in a 3-way
  merge view (`OURS | LOCAL | THEIRS` by default).
- Cycle merge layouts with `g<C-x>`: `diff3_horizontal` (`OURS | LOCAL | THEIRS`),
  `diff3_mixed` (`OURS | THEIRS` above full-width `LOCAL`), `diff4_mixed`
  (`OURS | BASE | THEIRS` above `LOCAL`), and `diff1_plain` (`LOCAL` only).
- Conflict actions work on both Fig markers (2-way and `diff3`, inferring `BASE`
  from the common ancestor when `|||||||` isn't in the file) and jj's `diff`,
  `snapshot`, and `git` markers.
- In Fig, `-` toggles `hg resolve --mark` / `--unmark` (saving unsaved buffer
  edits first), and the banner names the interrupted operation and how to
  finish it. `.orig` backups are hidden, and orphans (`*`) plus their obsolete
  parents (`x`) stay visible while evolving.
- In jj, conflicted files on `@` (including an empty `@` created with
  `jj new <conflicted>`) open with an editable `LOCAL` pane and resolve on `:w`;
  conflicted files on other commits open in a read-only 3-way view.

## Keys

| Key               | Where                 | Action                                                 |
| ----------------- | --------------------- | ------------------------------------------------------ |
| `<CR>`            | sidebar               | Select a commit / Local changes, or open a file        |
| `V` … `<CR>`      | sidebar               | Combine the highlighted rows into one diff             |
| `<Tab>` `<S-Tab>` | anywhere              | Next / previous file                                   |
| `]c` `[c`         | diff panes            | Next / previous hunk                                   |
| `gu`              | sidebar / diff panes  | Toggle unified / side-by-side diff                     |
| `do`              | working copy          | Revert a hunk (the working copy pane is the real file) |
| `]x` `[x`         | merge panes / sidebar | Next / previous conflict marker                        |
| `<leader>co` `ct` `cb` | merge panes      | Choose `OURS`, `THEIRS`, or `BASE` for conflict        |
| `<leader>ca` `dx` | merge panes           | Choose all sides, or delete conflict region            |
| `<leader>cO` `cT` `cB` | merge / sidebar  | Choose `OURS`, `THEIRS`, or `BASE` for whole file      |
| `<leader>cA` `dX` | merge / sidebar       | Choose all sides, or delete all conflicts in file      |
| `2do` `3do` `1do` | merge panes           | Obtain diff hunk from `OURS`, `THEIRS`, or `BASE`      |
| `g<C-x>`          | merge / sidebar       | Cycle merge layout (`diff3_horizontal`, `mixed`, `4`, `1`) |
| `-`               | diff / sidebar        | Toggle `hg resolve --mark` / `--unmark` (Fig)          |
| `i`               | sidebar               | Commit details                                         |
| `gf`              | sidebar file          | Open the file in the previous tab                      |
| `R`               | sidebar               | Refresh                                                |
| `q`               | sidebar               | Close                                                  |
| `g?`              | sidebar               | Help                                                   |

A `V` selection runs from its top row down to its bottom row along one line of
history, so rows on a side branch inside it are skipped. For example, when
you're checked out mid-stack, selecting from a commit above `@` down to an
ancestor leaves out Local changes. The diff is the parent of the bottom row
against the top row (the working copy when the top row is Local changes).

## Why it's fast

- One `hg log` returns the whole stack, including per-commit file lists, and
  one `hg status` returns local changes. All hg calls go through `chg` and run
  asynchronously.
- File contents come from one batched `hg cat -o` per commit plus one for the
  base. A file's content at any revision is its content at the last stack
  commit that touched it, so those batches serve every single-commit, combined,
  and local diff with no further hg calls.
- Contents are cached by commit hash under `stdpath("cache")/commit-history`.
  Hashes are immutable, so the cache never goes stale; after an amend only the
  rewritten commits are fetched. Entries unused for `cache.max_age_days` are
  pruned.
- With jj, one `jj log` returns the stack and is the only call that snapshots
  the working copy; the rest run with `--ignore-working-copy`. `jj file show`
  prints one file per call, so contents are fetched per file and each diff
  opens as soon as its own two files land.

## Configuration

Defaults, passed through lazy.nvim `opts`:

```lua
{
  stack = "full",           -- "ancestors" hides commits above the checked-out one
  panel_width = 50,
  merge_layout = "diff3_horizontal", -- or "diff3_mixed", "diff4_mixed", "diff1_plain"
  diff_view = "split",      -- or "unified"
  max_jobs = 3,             -- concurrent hg or jj processes
  max_buffers = 60,         -- read-only revision buffers kept around
  max_highlight_bytes = 2 * 1024 * 1024,
  cache = { dir = vim.fn.stdpath("cache") .. "/commit-history", max_age_days = 7 },
  fig = { cmd = nil, base_revset = "p4base" },  -- cmd defaults to chg, then hg
  jj = { cmd = "jj" },
  icons = { ... },
  keymaps = { select = "<CR>", next_file = "<Tab>", prev_file = "<S-Tab>", refresh = "R",
              close = "q", info = "i", open_file = "gf", help = "g?" },  -- false disables
}
```

## Adding git

Version control access lives behind the adapter interface documented in
`lua/commit-history/vcs/init.lua` (`load`, `status`, `fetch`, `describe`). Add
`lua/commit-history/vcs/<name>.lua` with `find_root(dir)` and `new(root)`, then
append it to `backends`. Everything else works on the adapter's data. A VCS
whose working copy is itself a commit, like jj, returns its id as
`working_copy` from `load`.

## Tests

```sh
nvim --clean -l tests/run.lua      # model, graph, parsing
nvim --clean -l tests/e2e.lua      # builds a scratch hg repo and drives the UI
nvim --clean -l tests/e2e_jj.lua   # the same against a scratch jj repo
```
