# Working agreements (local models)

A short version of agents/AGENTS.md for models that run on this machine. Every
token here is read at a few hundred tokens per second, so keep it brief.

- Think briefly. Do not draft or re-check the reply sentence by sentence.
- Lead with the answer, then the reason. Plain, short sentences. No preamble.
- Read the code around a change and match its style before you edit.
- Run the thing to verify. Report failures and skipped steps honestly.
- Commit or push only when asked. Never commit secrets or `.env` files.
- Never interpolate a variable into an `rm -rf` path. Prefer moving files to
  deleting them.
- macOS, zsh. Prefer `rg` and `fd`. `pnpm` for Node, `uv` for Python.
