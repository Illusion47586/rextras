# rextras

![A terminal in Rex beside an artifact that asks which checkout to ship. The choice has reached the terminal, and the reply shows in the page.](docs/screenshot.png)

HTML previews, interactive agent artifacts, and git worktrees for
[Rex](https://www.superlogical.com/rex), the terminal. Unofficial, and not
affiliated with Superlogical.

- **Previews.** Show an HTML file, a URL or a dev server in a pane. You can click, type,
  scroll and zoom, and local files reload when they change.
- **Artifacts.** A skill teaches Claude Code and Codex to make pages in Rex's style and
  open them beside your terminal. Pages can send events to the agent and get updates back.
- **Worktrees.** Create one in a new tab with an agent running, set it up automatically, and have
  finished ones cleaned up.

## Install

Needs macOS, Rex 1.0.1 or later, Node, git and Google Chrome. The GitHub CLI (`gh`) is
optional: it lets cleanup recognize squash-merged pull requests.

```sh
git clone https://github.com/Illusion47586/rextras.git
cd rextras && ./install.sh
```

This links two commands into `~/.local/bin` and the skill into `~/.claude/skills` and
`~/.agents/skills`, and adds a line to `~/.config/rex/init.lua`. Keep the folder where it
is, or run the installer again after moving it. `./install.sh --remove` undoes it.

## Use it from Rex

Everything is in the command palette. Four actions also have shortcuts, which you
can change with `rex.bind` in `init.lua`.

| Action | Shortcut | |
|---|---|---|
| Artifact: Open… | Ctrl+Cmd+P | Pick a saved artifact or nearby HTML file, or type a path, URL or port |
| Artifact: Reload | | |
| Artifact: Open in Browser | | |
| Artifact: Close | | |
| Artifact: Delete… | | Moves saved artifacts to the Trash |
| Worktree: New… | Ctrl+Cmd+N | Starts from the latest default branch |
| Worktree: New from Current Branch… | | Starts from this pane's commit |
| Worktree: Open… | Ctrl+Cmd+O | |
| Worktree: Choose What to Remove… | Ctrl+Cmd+W | Finished ones are already ticked |
| Worktree: Clean Up Finished | | Shows what will go, then asks |
| Worktree: Daily Cleanup… | | On or off, the idle limit, and what was removed |
| Worktree: Setup Command… | | What to run in each new worktree of this repo |
| Worktree: Files to Copy… | | Ignored files, such as `.env`, to copy into each one |
| Worktree: Run Setup Again | | |

In a preview pane: Ctrl+R reloads, Ctrl+O opens the browser, Ctrl+B goes back and Ctrl+C
closes. Zoom with Cmd +/- or Ctrl+scroll.

The same features are available to scripts and agents as `rex-preview` and `rex-wt`.
Run either with `--help`.

## Cleanup rules

Only worktrees in `~/.rex/worktrees` are touched.

| A worktree that | is |
|---|---|
| has uncommitted or untracked files | kept |
| has a program running in it | kept |
| is on a merged branch | removed, with its local branch |
| has been idle for 7 days | removed, and its branch is kept |

Git-ignored files, such as `node_modules` and `.env`, are deleted with a worktree. A branch
that was kept is deleted once it is merged, if rextras created it. Cleanup runs after each new
worktree, and daily if you turn that on.

## Talking to a page

```js
window.rex?.send('choice', { plan: 'b' });       // the agent reads it with: rex-preview --wait
window.rex?.on('progress', ({ done }) => {});    // called by: rex-preview --send progress '{"done": 3}'
```

Only local files and localhost pages can do this. Events are only printed for the agent to
read. They are never run or typed into a terminal.

## How the preview works

Rex 1.0.1 has no web pane, so `rex-preview` runs headless Chrome with a temporary profile
and draws its video frames in the pane with the Kitty graphics protocol. It has none
of your logins or extensions, and its storage is erased when the pane closes. It opens no network port.

## License

[MIT](LICENSE)
