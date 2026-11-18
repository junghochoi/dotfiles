# commit-history.nvim

`:CommitHistoryView` opens a new tab for reviewing your Fig stack as side-by-side
diffs: every draft commit around the checked-out commit, the Piper base it sits
on, and your uncommitted local changes.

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
- Badges: `✓` LGTM, `✉` mailed, `` unresolved comments.

## Keys

| Key            | Where          | Action                                                 |
| -------------- | -------------- | ------------------------------------------------------ |
| `<CR>`         | sidebar        | Select a commit / Local changes, or open a file        |
| `V` … `<CR>`   | sidebar        | Combine the highlighted rows into one diff             |
| `<Tab>` `<S-Tab>` | anywhere    | Next / previous file                                   |
| `]c` `[c`      | diff panes     | Next / previous hunk                                   |
| `do`           | working copy   | Revert a hunk (the working copy pane is the real file) |
| `i`            | sidebar        | Commit details                                         |
| `gf`           | sidebar file   | Open the file in the previous tab                      |
| `R`            | sidebar        | Refresh                                                |
| `q`            | sidebar        | Close                                                  |
| `g?`           | sidebar        | Help                                                   |

Combined selections must be one line of history; the diff is the parent of the
oldest row against the newest row (the working copy if Local changes is in the
selection).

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

## Configuration

Defaults, passed through lazy.nvim `opts`:

```lua
{
  stack = "full",           -- "ancestors" hides commits above the checked-out one
  panel_width = 50,
  max_jobs = 3,             -- concurrent hg processes
  max_buffers = 60,         -- read-only revision buffers kept around
  max_highlight_bytes = 2 * 1024 * 1024,
  cache = { dir = vim.fn.stdpath("cache") .. "/commit-history", max_age_days = 7 },
  fig = { cmd = nil, base_revset = "p4base" },  -- cmd defaults to chg, then hg
  icons = { ... },
  keymaps = { select = "<CR>", next_file = "<Tab>", prev_file = "<S-Tab>", refresh = "R",
              close = "q", info = "i", open_file = "gf", help = "g?" },  -- false disables
}
```

## Adding git or jj

Version control access lives behind the adapter interface documented in
`lua/commit-history/vcs/init.lua` (`load`, `status`, `fetch`, `describe`). Add
`lua/commit-history/vcs/<name>.lua` with `find_root(dir)` and `new(root)`, then
append it to `backends`. Everything else works on the adapter's data.

## Tests

```sh
nvim --clean -l tests/run.lua   # model, graph, parsing
nvim --clean -l tests/e2e.lua   # builds a scratch hg repo and drives the UI
```
