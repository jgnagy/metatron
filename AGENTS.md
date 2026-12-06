# AGENTS.md

Context for agents working in this repository. Keep changes minimal and match the
surrounding code; this file is conventions, not a task list.

## What this is

A Ruby library for writing [Metacontroller](https://metacontroller.github.io/metacontroller/)
controllers. `Metatron::Controller` and friends handle the HTTP/Rack side;
`Metatron::Templates::*` render the Kubernetes manifests a controller returns.
One template class per resource kind; `Metatron::Template` is the base.

## Layout

- `lib/metatron/template.rb` — base template (`api_version`, `kind`, labels, initializer DSL)
- `lib/metatron/templates/` — one class per Kubernetes kind (39 today)
- `lib/metatron/controllers/`, `lib/metatron/controller.rb` — webhook/Rack controllers
- `lib/metatron/middleware/` — opt-in request-body and auth middleware
- `spec/` — RSpec unit tests; `spec/integration/` + `integration/` — cluster-backed fixture
- `script/integration` — k3d + Metacontroller harness (CI job `integration`)

## Toolchain

- Ruby target is pinned in `.ruby-version` (**4.0.10**). Use any version manager
  that honors it — asdf, mise, rbenv, chruby, whichever you already use.
- Minimum supported Ruby is **3.4** (`metatron.gemspec`, CI matrix
  `3.4`/`4.0`, and RuboCop `AllCops.TargetRubyVersion`). Do not raise the minimum
  without the owner's say-so; it is a compatibility change for users.
- Bundler 2.7.x per `Gemfile.lock`.

## Gates

Run these before committing:

```sh
bundle exec rake            # default: spec + rubocop + yard
```

- `bundle exec rake spec` — unit tests only (fast; do this while iterating)
- `bundle exec rake rubocop` — style (rubocop-rake, rubocop-rspec; 100-char lines)
- `bundle exec rake yard` — documentation must generate
- `bundle exec rake integration` — needs Docker, `k3d`, and `kubectl`; builds the
  fixture image, creates a throwaway cluster, installs a pinned Metacontroller, runs
  `spec/integration`, and deletes the cluster. CI runs it; you do not need it for
  doc-only or pure-unit changes.

## Conventions

- **American English** in all documentation, comments, identifiers, commit
  messages, and pull-request text: behavior (the -our variant is never used),
  color, initialize, organization, license, catalog, canceled, honor.
- RSpec for behavior: add examples for every behavior change; prefer real objects
  over doubles unless the dependency is genuinely external.
- RuboCop is the style source of truth. `frozen_string_literal: true` in every file.
  Comments only where they add meaning.
- Conventional Commits (`feat:`, `fix:`, `chore:`, `docs:`, `refactor:`, `test:`),
  because release-please derives releases and changelogs from them.
- **Release-please owns** `CHANGELOG.md`, `lib/metatron/version.rb`, and
  `.release-please-manifest.json`. Never edit them by hand.
- Keep changes small and focused; one concern per PR. CI must be green (lint, yard,
  spec on both Rubies, dependency audit, integration).

## Kubernetes resource versioning

Templates currently hardcode their `api_version`; issue #30 adds support for
multiple versions with per-version parameter awareness and validation. Do not add
new hardcoded versions without using that mechanism once it exists.

## Security

The webhook endpoint is unauthenticated by default; the README documents the
`Metatron::Middleware::Auth` and `BodyLimit` opt-ins. Do not add
`Rack::ShowExceptions` to a production stack, and keep error responses generic
with details in `Metatron.logger`.
