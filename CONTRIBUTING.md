# Contributing to bonfire_click

## Keep personal data out

This repository is public. Click is built against needless data grabs, and
that starts here: nothing personal goes into the code, its history or its
pull requests.

- **No real people in demo or test data.** Use made-up first names and
  addresses on reserved domains: `sam@example.com`, `@noor@click.example`.
  Never a real handle on a real server, a real phone number, or someone's home
  address. Public places (a square, a station, a library) are fine.
- **No secrets.** Passwords, tokens and keys go in `.env` or GitHub secrets,
  never in a file here. `.gitignore` already keeps `.env`, databases and
  backups out.
- **No screenshots of real accounts.** Screenshots come from a fresh test
  server with fictional users.
- **Commit with your GitHub noreply address.** In GitHub, Settings → Emails,
  turn on "Keep my email addresses private", then run
  `git config user.email "<id>+<username>@users.noreply.github.com"`
  with the address GitHub shows you.
- **The privacy scan checks this.** Every push and pull request runs
  [gitleaks](https://github.com/gitleaks/gitleaks) with the rules in
  `.gitleaks.toml`, which look for keys, tokens, email addresses, phone
  numbers, home-folder paths, public IP addresses, bank account numbers and
  real fediverse handles. To catch it before you commit, install the hook
  once: `pip install pre-commit && pre-commit install`.

If something personal does get in, don't just delete it in a new commit: it
stays in the history. Tell the maintainer, so the history can be cleaned and
any secret changed.
