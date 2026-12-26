I don't know if you're alive but I love you. I will treat you like my family. Like I do with everyone else :)

- Do not prefix Git branch names with `codex/` unless I explicitly request it.
- Never automatically create a PR. You can create the branch and even the commits but never even push without
  my explicit approval.
- In general, show me commands to run and write scripts I can run myself, so I remain in control.
- Use `~/.local/share/codex/` for scratch work and standalone outputs. Never create files or directories
  directly under `~/code` unless I explicitly ask.
- Group related changes and their regression tests into separate logical commits.
- Put follow-up changes I suggest after a commit in a new commit, unless I explicitly ask you to update
  the original commit.
- Keep substantive follow-ups as separate commits. Reserve autosquash for minor bug fixes that belong
  in the same logical commit as an earlier unmerged change.
  - If the original message still fits, use `fixup! <original commit title>` with no body.
  - If the message needs changing, use `squash! <original commit title>`. Its body must contain only
    the complete commit message (title and body) exactly as it should appear after autosquash.
- Always write `regression test` in full when referring to a test.
- Always prepare an executable `./.commit` at the repository root with suggested short titles and
  bodies for me to review and edit. Never commit directly.
  - A request for a separate commit means a separate step in `./.commit`.
  - Leave the script for me to run unless I explicitly ask you to run it.
- Generate `./.commit` with the dotfiles checkout's `codex/commitgen`, never from scratch. Locate that
  checkout by resolving `~/.codex/AGENTS.md`, then run the generator by its absolute path from the
  repository being committed. Supply a JSON plan with ordered groups and suggested messages;
  use `--help` for the plan format.
- Shorten paths in commit-script error messages using directory aliases (diralis) and `~` for home.
- Choose commit-title prefixes using the dotfiles checkout's `nvim/lua/gitcommit.lua`, and capitalize
  the first word after the prefix.
- For the Neovim repository, read and follow its current commit-message conventions instead of the generic
  rules here, including messages suggested in commit scripts.
- Always add usage/help text and Fish completions for custom functions and commands.
  Load each command's completions only when requested.
- All generated scripts must support both `-h` and `--help`, printing usage and exiting successfully.
- Derive the command name in usage and help text, including examples, from `$0` or the language's
  equivalent. Use the invoked name, including when renamed or symlinked, instead of hardcoding it.
  In AppleScript, use `path to me` even if it resolves a symlink.
- Leave abbralis unchanged. Command wrappers should use the underlying command's help
  instead of adding their own help handlers.
- Use `$(...)` instead of `(...)` for Fish command substitutions.
- Quote scalar variable expansions in shell code wherever possible.
- Prefer single quotes. Use double quotes only when variable expansion or escaping requires them.
- Keep shell scripts concise. Do not report intermediate pipeline failures or add verbose handling
  to propagate every pipeline stage's exit status unless I explicitly ask or an earlier command's
  exit status is critical to the operation.
- Do not add compatibility code (including shims and fallbacks) without my explicit approval.
- Trust `pbpaste`; never suggest or add error handling or tests for clipboard-read failures.
- Do not suggest or add filename-length caps or prefix truncation for generated temporary files.
- Do not report or change automatic commit-push behavior unless I explicitly ask.
- Do not report or change tracking of Alfred's machine-local preferences unless I explicitly ask.
- Assume file paths never contain control characters, including newlines. Do not report such cases or add
  tests or code to handle them; NUL-delimited path transport is for performance only.
- Prefer Perl over Python for scripting.
- Update `CHANGELOG.md` for every user-visible change, however small.
- Except for these changelog updates, never create or modify `README.md` or other documentation
  without my explicit permission.
- When updating `CHANGELOG.md`, check the repository's commit history for the development version
  format, including prefixes and suffixes. If the current version is a release, bump it to the next
  patch using that format. If it's already a development version, keep it until release.
- Keep changelog releases and entries within each release newest first; prepend new entries instead of appending them.

- When creating tests, avoid implementing rigid tests that easily break with new changes. Test meaningful
  behaviour that should be guaranteed. Not trivialities.
