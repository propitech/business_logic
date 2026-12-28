# Business Logic Changelog

## [Unreleased]

- `BaseCommand#execute` and `Seed#call` now raise
  `BusinessLogic::AbstractMethodError` where a subclass does not implement
  them, with the same messages as before. `rescue NotImplementedError` and
  `rescue ScriptError` no longer catch the error. `rescue StandardError`,
  `rescue NameError` and `rescue NoMethodError` now do, and
  `rescue_from(StandardError)` on a command with no `#execute` turns it into
  a `Failure`.

- Where two `.with` calls of a chain name the same dependency, the last one
  now wins, also across a `.bind_form` between them. Before, the earliest
  one won. Dependencies named by only one call are all kept, and a `.with`
  override still wins over the same keyword passed to `.call`.

- **Breaking:** `Form.required_attributes` now reads only the schema of the
  bound Contract, so this change does not belong in a patch release. A field
  counts as required when it is a top-level `required(...)` key that the
  schema reports missing on an empty hash, or when the form declares a
  presence validator on it. The Contract is no longer built and its rules no
  longer run. Required markers can therefore appear or disappear on upgrade.
  The marker also sets `aria-required` and the HTML5 `required` attribute;
  server-side validation is unchanged.
  - An `optional(...)` key that only a `rule(...)` makes mandatory loses its
    marker. To keep it, pass `required: true` to the input or declare the key
    with `required(...)` in the Contract.
  - A Contract whose rule raised on the empty hash, or whose constructor takes
    arguments, now marks its required keys. For a required key that may be
    blank, pass `required: false` to the input.
  - A Contract with no schema used to raise. It now gives an empty set.
  - An `ArgumentError` or `NoMethodError` from a schema `before` or `after`
    step was swallowed and now reaches the caller when the form renders. The
    gem calls the schema with an empty hash, so a step has to tolerate absent
    keys.

- New cop `Propitech/CommandActorPolicy` flags a class that inherits
  `ApplicationCommand` and calls none of the configured policy macros in its
  body. The macros are the `PolicyMacros` setting, a list of method names;
  an entry written `option :actor` matches `option` only when its first
  argument is `:actor`. The cop is disabled by default; an app enables it and sets
  `PolicyMacros` in its own `.rubocop.yml`. The shipped list (`option :actor`,
  `runs_as_system`, `runs_inside`, `runs_signed_out`) is an example, and the
  cop applies to `app/business_logic/commands/**/*.rb`. The check is static, so a
  declaration inherited from a parent class or a concern is not seen.

- The command generator now emits `option :actor` at the top of the class, a
  policy declaration to keep or replace with `runs_as_system`, `runs_inside`
  or `runs_signed_out`.

- `Form.from_params` finds the nested attributes in a plain Hash whichever
  key type it uses. It converts the params to indifferent access before the
  lookup, so `Form.from_params({user: {name: "Ada"}})` from the console or a
  spec builds the form; before, `model_name.param_key` being a String meant a
  Symbol key missed and the form came back blank. Controller params were
  never affected.

- `config.business_logic.test_dir` now moves the generated specs. The
  generators read `tests_dir`, a key nothing set, so the documented setting
  fell through to the default `spec/business_logic`.

- `business_logic:install` no longer writes
  `app/business_logic/application_operation.rb` and no longer adds
  `dry-operation` to the Gemfile. The command is the shape the Propitech Rails
  baseline mandates for every state-changing operation, and the installer now
  sets up that shape alone: `ApplicationCommand`, `ApplicationContract`,
  `ApplicationForm` and the generators helper. The `business_logic:operation`
  generator stays as an opt-in for a project that adds `dry-operation` and its
  own `ApplicationOperation < Dry::Operation`; the README says how. A project
  that ran the installer before this change keeps what it has, since the
  installer copies files and appends gems rather than removing either.

- Add `BusinessLogic::Command::RescueFrom` and
  `BusinessLogic::Command::ContractValidation`, both pre-mixed into
  `BusinessLogic::Command`. `.rescue_from(exception_class, with:)` maps an
  exception raised inside `#execute` onto the command's `Failure` channel — a
  Symbol becomes `Failure(symbol)`, a Hash becomes
  `Failure(key => [I18n.t(value)])` — accumulating into a frozen per-class
  registry that subclasses inherit, and leaving an unregistered exception to
  propagate. `ContractValidation` supplies the private `#validate` that runs a
  command's `contract` over `attrs.to_h`. Both behaviours were duplicated in
  the consuming apps; they now live next to `Command` so each app inherits
  them. The rescue mapping wraps `#call` outside the `HALT` catch, so an
  auto-yielded `Failure` still returns normally, and it never maps
  `AlreadyCalled`, which is a caller bug rather than a domain outcome. The
  Hash form translates through `I18n`, now a declared runtime dependency.

- Add a `Propitech/PreferBeDeleted` cop that flags a Paranoia soft-delete
  assertion written against the `deleted_at` timestamp column
  (`expect(record.deleted_at).to be_present` / `be_nil`, and their negations)
  and autocorrects it to the gem's own `be_deleted` matcher
  (`expect(record).to be_deleted`), preserving polarity. `deleted_at` is the
  storage detail; `be_deleted` states the behaviour Paranoia guarantees, reads
  clearly, and mirrors how the models are queried. The cop keys off the
  `deleted_at` receiver pattern and cannot prove the receiver is a paranoid
  model, so its autocorrect is marked `SafeAutoCorrect: false` — `rubocop -a`
  reports and only an explicit `rubocop -A` applies it.
- Add `BusinessLogic::AbstractMethodError` (a `NoMethodError`, hence a rescuable
  `StandardError`) and a `Propitech/NoNotImplementedError` cop that flags
  `raise NotImplementedError` and autocorrects it to
  `raise BusinessLogic::AbstractMethodError`. `NotImplementedError` is a
  `ScriptError`, not a `StandardError`: a bare `rescue` misses it, and Ruby
  reserves it for features the platform does not implement (a missing
  `fork(2)`). The cop ships enabled; its autocorrect is marked
  `SafeAutoCorrect: false`, because rewriting to a `StandardError` changes what
  surrounding `rescue` clauses catch, so only an explicit `rubocop -A` applies
  it.
- Add a `business_logic:view_component` generator, so the ViewComponent sidecar
  layout every Propitech Rails app shares is scaffolded from one place instead
  of from a per-app copy of the same generator. It writes the component, its
  template, its Lookbook preview with one example template under `preview/`, and
  the component spec — in the documented layout, with no `_component` or
  `_preview` suffix anywhere. Each argument after the name becomes a
  `dry-initializer` `option`. `--skip-preview` and `--skip-test` opt out.
- Declare the gem's runtime dependencies (`activemodel`, `dry-initializer`,
  `dry-monads`) in the gemspec. `require "business_logic"` loads them
  unconditionally, but they previously resolved only through the host app's
  Gemfile — a standalone install (such as qlty's sandboxed RuboCop pulling
  the cops plugin) crashed with `cannot load such file -- active_model`.
- Ship a RuboCop plugin from the gem (enable with `plugins: [business_logic]`
  in a consuming repo's `.rubocop.yml`) carrying two spec cops that enforce the
  result-matcher standard. `Propitech/PreferFailValidation` flags
  `expect(x).not_to succeed_*` and steers to `fail_*.with_error(...)`;
  `Propitech/PreferSucceedValidation` flags `expect(x).not_to fail_*` and steers
  to `succeed_*.with_value(...)`. The negated-sibling form passes for any
  non-matching result and drops the error/value contract; the dedicated matcher
  pins it. Requiring the gem in an application does not load RuboCop — the plugin
  constant is autoloaded only when RuboCop resolves the `plugins:` entry.
- Add two seed-authoring cops to the plugin, scoped to `db/seeds.rb` and
  `db/seeds/**/*.rb`, that hold a seed to two moves: build rows with FactoryBot,
  and fetch a row another seed already built through the shared container.
  `Propitech/SeedUsesFactory` (extracted from `rubocop-propitech`) flags a
  hand-rolled `Model.create`/`create!` and any `Commands::….call` (a command
  runs operation side-effects a seed must not depend on).
  `Propitech/SeedUsesContainer` flags every other direct ActiveRecord
  persistence or lookup verb — on a model class or an instance — and routes it:
  lookup (`find`, `find_by`, …) to `container.get`; creation (any
  `create`/`initialize` verb, e.g. `find_or_create_by`) to `FactoryBot.create`;
  mutation (any `save`/`update`/`destroy`/`delete` verb) to a FactoryBot trait
  that builds the final state. Iteration (`find_each`, block-form `find { … }`),
  the `FactoryBot`/`FactoryGirl` builders, exact `create`/`create!` (owned by
  `SeedUsesFactory`), and non-verbs (`where`, `exists?`) are left alone.
- Add `BaseCommand#new_transaction`, a `requires_new: true` companion to
  `#transaction`. Inside an enclosing transaction it opens a savepoint, so
  a `Failure` (or a DB exception such as a constraint violation) rolls back
  only the nested write and leaves the surrounding transaction usable —
  for a write whose failure must not poison an outer command's transaction.
- Add the `business_logic:wizard_install` generator, which writes a
  `create_wizard_step_states` migration (polymorphic `subject`,
  `wizard_key`, `step_name`, `succeeded_at`, `dismissed_at`, `error`,
  `attempts`, and the unique `(subject, wizard, step)` index) so a host
  app can install the table backing `BusinessLogic::Wizard` with one
  command. README documents the install + per-flow subclassing.
- Add `BusinessLogic::Wizard`, a declarative, DB-backed step runner:
  subclasses declare an ordered `step` DSL and each step's success is
  recorded in `wizard_step_states` via the new
  `BusinessLogic::WizardStepState` model. Verify-only semantics — a step
  runs only once its prerequisites have succeeded, a succeeded step is
  skipped (idempotent) unless re-run via `#reprocess`, and
  `#furthest_incomplete` / `#completed?` drive resume across requests.
  Includes a wizard-level dismissal marker (`WizardStepState.dismiss!` /
  `.dismissed?`). The host owns the table (install it with the
  forthcoming `business_logic:wizard:install` generator); the model is
  required only when ActiveRecord is loaded.
- Split `BusinessLogic::Command` into a bare base
  (`BusinessLogic::Command::Base`, aliased from `BaseCommand`) and
  a batteries-included default. `BusinessLogic::Command` now
  inherits from `Base` and pre-extends
  `BusinessLogic::Command::DependencyInjection`, a new class-level
  mixin that owns the `.dependency` / `.with` DSL extracted from
  the old monolithic class. Existing apps see no change:
  `class ApplicationCommand < BusinessLogic::Command` still gets
  the same DSL out of the box. Apps that want a stripped-down
  base — no DI — may subclass `BusinessLogic::Command::Base` and
  `extend BusinessLogic::Command::DependencyInjection` per command.
- Add `BusinessLogic::Command::FormBinding`, a class-level mixin
  pre-extended on `BusinessLogic::Command` that exposes
  `.bind_form(form:, **mappings)`. The wrapped command must
  declare `dependency :form`; on call, the form is injected as
  that dependency, each `command_option => form_method` mapping
  is resolved by reading `form.public_send(method)` and passed as
  a keyword, and any `Failure` whose value is a Hash is
  side-routed through `form.assign_errors(failure.to_h)`. The
  returned `Result` is unchanged. Composes with `.with` in either
  order.
- Infer required form fields from the bound dry-validation
  Contract. `BusinessLogic::Form` resolves its Contract by the
  `Forms::Foo -> Contracts::Foo` naming convention (or by an
  explicit `validates_with_contract Contracts::Foo` declaration)
  and exposes `.contract_class`, `.required_attributes`,
  `.attribute_required?`, and instance `#required?` so any form
  builder can read the contract-driven required state. Forms stay
  pure `ActiveModel` objects — no validators are mutated under the
  hood, and `Form#valid?` is unaffected. A presence validator on the
  form marks its attribute required too, whether or not a Contract
  resolves.
  See README §"Convention-driven architecture".
- Add an opt-in `simple_form` integration:
  `BusinessLogic::SimpleForm::Required`. Prepending it onto
  `SimpleForm::Inputs::Base` from an initializer makes
  `simple_form_for @form` render the required marker (and
  `aria-required="true"`) for every contract-required attribute,
  while honouring per-input `required: true | false` overrides as
  presentation-only knobs. `simple_form` is not a runtime
  dependency of the gem. See README §"simple_form integration".

## [0.3.0] - 2026-05-23

- Extract `ApplicationForm` logic into a shipped base class:
  `BusinessLogic::Form`. Install template now scaffolds a one-line
  `class ApplicationForm < BusinessLogic::Form; end` — bug fixes and
  feature additions to the bridge logic propagate via `bundle update`
  instead of requiring a re-install in every consumer app.
  Existing 0.2.0 consumers must replace their generated
  `application_form.rb` body with the new one-liner.

## [0.2.0] - 2026-05-23

- Add `ApplicationForm` install template — `ActiveModel::Model` +
  `Attributes` base class that bridges dry-operation `Failure`
  results to Rails form helpers (`simple_form_for @form`). Ships
  `from_params` (strong-params extraction) and `assign_errors`
  (nested-hash → `ActiveModel::Errors` translator).
- Add `business_logic:form` generator. Scaffolds a form under
  `app/business_logic/forms/<name>.rb` + matching spec.
- Expand README with end-to-end usage (operation + contract + form
  - controller + view, including the Turbo 422 caveat).

## [0.1.0] - 2025-11-12

- Initial release
