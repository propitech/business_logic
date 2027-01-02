# business_logic — project agent rules

The shared Propitech rules come from the `agentic-workflow` plugin. Where a
rule here differs from one of them, the rule here wins.

- **A machine-local `AGENTS.md.local` is read when present** and wins on
  conflict; never lands in git.

---

## Mission {#mission}

`business_logic` is a standalone Ruby gem that provides the
`BusinessLogic::Command` base class and dry-rb integrations consumed by
Propitech Rails apps (`property_management`, `dance_school`). It is a library
— no web layer, no database. The public API is a contract; changes that break
callers require a coordinated version bump across all consumers.

**Plan first for non-trivial work**: follow
`agentic-workflow:plan-first`. {#plan-first}

## Workflow (business_logic additions) {#workflow-bl}

On top of `agentic-workflow:pr-cadence` (which already mandates the
`ai/<type>/<slug>` branch name) and `agentic-workflow:linear-update` (tracking
work in Linear):

- There is no Kamal deploy, and the gem is never published. A merged change
  reaches an app when the app runs `bundle update business_logic`.
- Before a breaking public-API change, validate the gem against
  `../property_management` and `../dance_school`: run their test suites with
  the local gem path-substituted in their `Gemfile`.
- Never set work aside with `git stash`: worktrees share one stack. Commit it.

## Stack contract {#stack-contract}

| Concern     | Choice                                                          |
| ----------- | --------------------------------------------------------------- |
| Language    | Ruby 4.0 (pinned in `.ruby-version` + `mise.toml`)              |
| Structure   | Standard gem layout: `lib/`, `spec/`, gemspec, `Gemfile`        |
| Testing     | RSpec                                                           |
| Linting     | RuboCop + `rubocop-rspec`                                       |
| Code smells | Reek                                                            |
| Cross-lang  | Qlty                                                            |

No Rails, no ActiveRecord, no ActiveSupport unless the gemspec explicitly
declares them. Prefer Ruby stdlib (`Comparable`, `Enumerable`, `Forwardable`)
over heavy gem dependencies.

## Testing (Ruby gem) {#testing-ruby-gem}

The universal testing rules are in `agentic-workflow:house-rules#testing`. Ruby
gem specifics:

- **Plain RSpec.** No `factory_bot`, no Capybara, no database_cleaner (there is
  no database). Use `let`, `subject`, `shared_examples`, `shared_context`.
- **Coverage:** meaningful coverage over metric targets. A spec that asserts
  nothing is worse than no spec.

Run: `bundle exec rspec`

## Gates (Ruby gem) {#gates} {#gates-ruby-gem}

Run every gate before reporting done:

```bash
bundle exec rubocop          # Ruby style + lint
bundle exec reek lib/        # code smells (lib/ only; spec/ excluded by default)
bundle exec rspec            # tests + coverage
qlty check                   # cross-language gates
```

See `agentic-workflow:house-rules#code-style` for the never-silence
rule. Specifics:

- Do not add `# :reek:` annotations, and do not scope a detector to a path or a
  file in `.reek.yml`.
- RuboCop's `Style/Documentation` and Reek's `IrresponsibleModule` (both on
  by default) want a comment on every top-level class or module, but
  `agentic-workflow:house-rules#code-style` reserves one for a YARDoc block
  where usage is
  unclear. Turn the check off for the whole project in `.rubocop.yml` or
  `.reek.yml`, recording why there and asking the human first, never as a
  per-case ignore. Where the top-level classes are the gem's distributed
  interface, leave the checks on: document every one.

## Gates (business_logic additions) {#gates-bl}

One more gate: commit, then run `ruby bin/md-guard`. It fails a Markdown file
added, or with more lines added than deleted, outside the paths
`bin/support/md_guard.rb` allows. CI runs it in the three Ruby jobs.

## References {#references}

- [README.md](README.md) — public API documentation.
- Consumer repos: `../property_management`, `../dance_school`.
- Work tracking: **Linear** (Propitech workspace, team `PRO`) — see
  `agentic-workflow:plan-first`.
