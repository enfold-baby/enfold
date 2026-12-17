# Enfold development

## Keep the roadmap current

Update the roadmap continuously as work progresses. Whenever a priority changes, a feature starts, implementation finishes or a release reaches users, update [ROADMAP.md](ROADMAP.md), [the public roadmap](landing/public/roadmap/index.html) and the [Open page summary](landing/public/open/index.html) in the same change. Keep [the work queue](feature/todos/README.md) and [version notes](feature/roadmaps/VERSION.md) aligned. Check all of them before committing.

Use the actual status and date. Keep unreleased features under Next, even after they pass tests. Move them to Shipped once availability is verified. Record deployment status in [the session handoff](feature/SESSION.md). Read-only research leaves files untouched.

## Working in this repo

- Start with [the handoff](feature/SESSION.md) and [maintenance checklist](feature/MAINTAIN.md).
- Keep user-facing app strings in English and Romanian. Regenerate Flutter localizations and test both languages.
- This repository is public. Review staged paths and scan for secrets before each push. Keep private keys, credentials, signing configuration, personal data and deployment access details out of Git.
