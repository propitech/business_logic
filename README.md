# BusinessLogic

BusinessLogic gives a Rails app one place for the code that changes its data,
`app/business_logic/`. A contract checks the input, a form carries the input and
its errors to the view, and a command does the work and returns a success or a
failure. The gem has the base classes, the generators and the RSpec matchers.

## Install

You need Ruby 3.3 or later, Rails 7 or later, and RSpec.

Add the gem to your `Gemfile`, outside the `development` and `test` groups.
Your app's classes inherit from it, so production needs it too.

```ruby
gem "business_logic", github: "propitech/business_logic"
```

Then run the installer. It adds `dry-initializer`, `dry-validation` and
`ammeter` to your `Gemfile`, so run `bundle install` again after it. If you want
other folders than the ones below, [set them](#use-other-folders) first.

```bash
bundle install
bin/rails generate business_logic:install
bundle install
```

Now generate your first contract, form and command:

```bash
bin/rails generate business_logic:contract CreateUser
bin/rails generate business_logic:form CreateUser
bin/rails generate business_logic:command CreateUser
```

That gives you `create_user.rb` in the `contracts/`, `forms/` and `commands/`
folders of `app/business_logic/`, and a spec for each in `spec/business_logic/`.

The installer also creates `application_command.rb`, `application_contract.rb`
and `application_form.rb` in `app/business_logic/`. Put the code that all your
commands, contracts or forms share there. If you write generators of your own,
require `spec/business_logic/generators_helper.rb` in their specs.

### Use other folders

Set them before you run the installer:

```ruby
# config/application.rb
config.business_logic.install_dir = "app/domain"
config.business_logic.test_dir = "spec/domain"
```

### Update the gem

Your app stays on the commit of `main` that it installed. To get what was merged
since then, run:

```bash
bundle update business_logic
```

## Write a command, a contract and a form

This example creates a user from a web form. It fills in the files you just
generated. The app already has a `User` model with an email and an age, a
`UserMailer`, and a `current_user` method in its controllers.

The contract says which input is valid, with
[dry-validation](https://dry-rb.org/gems/dry-validation/) rules:

```ruby
# app/business_logic/contracts/create_user.rb
class Contracts::CreateUser < ApplicationContract
  params do
    required(:email).filled(:string, format?: URI::MailTo::EMAIL_REGEXP)
    required(:age).filled(:integer, gteq?: 18)
  end
end
```

The form lists the fields the view shows:

```ruby
# app/business_logic/forms/create_user.rb
class Forms::CreateUser < ApplicationForm
  attribute :email, :string
  attribute :age, :integer
end
```

The command does the work in `execute`:

```ruby
# app/business_logic/commands/create_user.rb
class Commands::CreateUser < ApplicationCommand
  option :actor
  option :attrs
  dependency :form
  dependency :contract, default: -> { Contracts::CreateUser.new }
  dependency :mailer, default: -> { UserMailer }

  def execute
    valid_attrs = yield validate
    user = yield_model(User.new(valid_attrs)) { save }
    mailer.welcome(user).deliver_later
    Success(user)
  end
end
```

`validate` comes with the gem. It runs `contract` on `attrs`. If the input is
invalid or the user can't be saved, the command stops there and returns a
`Failure`. Read what a result holds with `result.value!` on a success, and
`result.failure` on a failure, which here is the hash of errors.

The controller builds the form from the params and gives it to the command with
`bind_form`, which is why the command declares `dependency :form`. Here
`attrs: :attributes` passes `@form.attributes` as `attrs`. If the command fails
with a hash of errors, `bind_form` copies them to the form.

```ruby
# app/controllers/users_controller.rb
class UsersController < ApplicationController
  def new
    @form = Forms::CreateUser.new
  end

  def create
    @form = Forms::CreateUser.from_params(params)
    result = Commands::CreateUser
      .bind_form(form: @form, attrs: :attributes)
      .call(actor: current_user)

    if result.success?
      redirect_to result.value!, notice: "User created"
    else
      render :new, status: :unprocessable_content
    end
  end
end
```

Keep that status (422) on a failure. With a 200, Turbo doesn't show the page and
the user sees no errors. Rack before 3.1 calls it `:unprocessable_entity`.

The view uses [simple_form](https://github.com/heartcombo/simple_form), which
shows each error beside its field:

```erb
<%# app/views/users/new.html.erb %>
<%= simple_form_for @form, url: users_path do |f| %>
  <%= f.input :email %>
  <%= f.input :age %>
  <%= f.submit %>
<% end %>
```

### Test the command

Load the matchers in `spec/rails_helper.rb`:

```ruby
require "business_logic/matchers"

RSpec.configure do |config|
  config.include BusinessLogic::Matchers
end
```

Then write the spec:

```ruby
# spec/business_logic/commands/create_user_spec.rb
require "rails_helper"

RSpec.describe Commands::CreateUser do
  subject(:result) do
    described_class.bind_form(form:, attrs: :attributes).call(actor: User.new)
  end

  context "with valid input" do
    let(:form) { Forms::CreateUser.new(email: "ada@example.com", age: 36) }

    it "creates the user" do
      expect(result).to succeed_command.with_value(have_attributes(email: "ada@example.com"))
    end
  end

  context "when the user is too young" do
    let(:form) { Forms::CreateUser.new(email: "ada@example.com", age: 17) }

    it "fails with an error on the age" do
      expect(result).to fail_command.with_error(age: ["must be greater than or equal to 18"])
    end
  end
end
```

`with_error` compares the whole hash of errors. Use `a_hash_including(:age)` to
check only one of them.

`succeed_contract`, `succeed_validation` and `succeed_operation` are other names
for `succeed_command`, and `fail_contract`, `fail_validation` and
`fail_operation` for `fail_command`. Use the one that fits what you test:

```ruby
expect(Contracts::CreateUser.new.call(email: "ada@example.com")).to fail_contract.with_error(age: ["is missing"])
```

## More on commands

A command runs once. Call it with `Commands::CreateUser.call(...)` or
`Commands::CreateUser.new(...).call`. A second `call` on the same object raises
`BusinessLogic::Command::AlreadyCalled`. Write `execute` in your class, never
`call`.

Declare what it takes at the top of the class:

- `option :user` is a keyword argument, and `param :user` a positional one.
- `dependency :mailer, default: -> { UserMailer }` is a keyword argument that a
  caller or a test can replace using `with`.

```ruby
Commands::CreateUser
  .with(mailer: OtherMailer)
  .bind_form(form: @form, attrs: :attributes)
  .call(actor: current_user)
```

`with` raises `BusinessLogic::Command::UnknownDependency` for a name that isn't
a `dependency`.

These helpers are for use inside `execute`:

- `yield_model(record) { save }` saves the record and returns it, or stops the
  command with the record's errors.
- `with_model(record) { save }` returns a `Success` with the record or a
  `Failure` with its errors, and doesn't stop the command. It fits the last line
  of `execute`.
- `yield_result(result)` returns the value of another command's result, or stops
  this command with its failure.
- `transaction { ... }` runs the block in a database transaction and returns the
  block's result, so end the block with a `Success` or a `Failure`. On a failure
  it rolls the block back, but the command goes on with the next line, even if
  the failure came from `yield_model` or `yield_result`. When more code follows,
  write `yield transaction { ... }`, which stops the command too.
- `new_transaction { ... }` does the same, and is the one to use inside another
  transaction, for example in a command that another command calls. There, a
  failure undoes only its own block. A plain `transaction` would keep what the
  block saved, unless the outer transaction fails too. With `yield` in front, a
  failure also undoes a transaction around it in the same command.

Write your own `validate` if the contract needs something other than `attrs`. It
has to return a `Success` or a `Failure`.

For a command without `dependency`, `with`, `bind_form`, `rescue_from` and
`validate`, inherit from `BusinessLogic::Command::Base`. You can add them back
one by one, as the end of
[`lib/business_logic/command.rb`](lib/business_logic/command.rb) does.

### Turn an exception into a failure

```ruby
# app/business_logic/commands/update_rate.rb
class Commands::UpdateRate < ApplicationCommand
  rescue_from ArgumentError, with: {base: "rates.errors.invalid_selection"}
  rescue_from AASM::InvalidTransition, with: :invalid_transition

  option :actor
  option :rate
  option :attrs

  def execute
    new_attrs = attrs
    with_model(rate) { update(new_attrs) }
  end
end
```

A hash names I18n keys, and gives a `Failure` with the translated messages, as a
form expects them. A symbol gives a `Failure` with that symbol. Any other
exception is raised as usual.

The block of `with_model` and `yield_model` runs on the record, so it can't see
the command's methods. That's why `attrs` goes into a local variable first.

## More on forms

`from_params` reads the fields under the form's own key, `forms_create_user`
here, which is also what `simple_form_for` sends. Pass another one with
`from_params(params, key: :user)`. Fields the form doesn't declare are ignored.

`assign_errors` puts a hash of errors on the form, for when you don't use
`bind_form`. Errors on fields the form doesn't have go to `:base`.

To know which fields are required, a form finds its contract by name:
`Forms::CreateUser` goes with `Contracts::CreateUser`, and
`Forms::Users::ProfileForm` with `Contracts::Users::ProfileContract`. The form
doesn't run the contract. Your command does that. If your names don't match like
this, name the contract in the form:

```ruby
# app/business_logic/forms/sign_up.rb
class Forms::SignUp < ApplicationForm
  validates_with_contract Contracts::CreateUser

  attribute :email, :string
  attribute :age, :integer
end
```

If several commands share fields, put them in a parent contract and a parent
form, and inherit from those:

```ruby
# app/business_logic/contracts/create_admin.rb
class Contracts::CreateAdmin < Contracts::CreateUser
  params do
    required(:team).filled(:string)
  end
end

# app/business_logic/forms/create_admin.rb
class Forms::CreateAdmin < Forms::CreateUser
  attribute :team, :string
end
```

### simple_form integration

Add this to mark the fields that the contract requires:

```ruby
# config/initializers/simple_form.rb
require "business_logic/simple_form/required"

SimpleForm::Inputs::Base.prepend(BusinessLogic::SimpleForm::Required)
```

A field is required if the contract has it as `required(...)` at the top level,
or if the form validates its presence. To change the mark on one input, pass
`required: false` or `required: true` to `f.input`. The contract still checks
the field. In a builder of your own, call `form.required?(:email)`.

## Generate a view component

Your app needs
[view_component-contrib](https://github.com/palkan/view_component-contrib) and
two base classes, which this gem doesn't create: `ApplicationViewComponent`,
with `extend Dry::Initializer` in it, and `ApplicationViewComponentPreview`.

```bash
bin/rails generate business_logic:view_component Listings::Card listing
```

This creates `Listings::Card::Component` in `app/components/listings/card/`,
with its template and its preview, and a spec in
`spec/components/listings/card/`. The names after the component, here `listing`,
are the options it takes. Pass `--skip-preview` or `--skip-test` to leave those
files out.

The spec needs the `capybara` gem and this in `spec/rails_helper.rb`:

```ruby
require "view_component/test_helpers"

RSpec.configure do |config|
  config.include ViewComponent::TestHelpers, type: :component
end
```

## Build a wizard

`BusinessLogic::Wizard` runs a form of several steps and remembers in the
database which ones are done. It needs PostgreSQL. Create its table once:

```bash
bin/rails generate business_logic:wizard_install
bin/rails db:migrate
```

Write a class for each wizard. Each step returns a `Success` or a `Failure`,
usually from a command:

```ruby
# app/wizards/organization_setup.rb
class OrganizationSetup < BusinessLogic::Wizard
  step(:identity) { |attrs| Commands::SaveIdentity.call(organization: subject, attrs:) }
  step(:contacts) { |attrs| Commands::SaveContacts.call(organization: subject, attrs:) }
end
```

Then run its steps on a saved record, which the steps get as `subject`:

```ruby
wizard = OrganizationSetup.new(organization)
wizard.process(:identity, attrs)
wizard.furthest_incomplete # => :contacts
wizard.completed? # => false
```

`process` returns the step's result. It returns `Failure(prerequisites: [...])`
if an earlier step isn't done, and `Success(:skipped)` if this one already is.
To run a finished step again, call `reprocess`.

To remember that someone doesn't want to be reminded of a wizard:

```ruby
key = OrganizationSetup.wizard_key
BusinessLogic::WizardStepState.dismiss!(subject: organization, wizard_key: key)
BusinessLogic::WizardStepState.dismissed?(subject: organization, wizard_key: key) # => true
```

## Generate an operation

If you'd rather write a pipeline of steps with
[dry-operation](https://dry-rb.org/gems/dry-operation/), use
`business_logic:operation`. Set it up first, as the
[operation generator's README](lib/generators/business_logic/operation/README.md)
says.

## Turn on the RuboCop cops

```yaml
# .rubocop.yml
plugins:
  - business_logic
```

| Cop                                 | What to write                                                         |
| ----------------------------------- | --------------------------------------------------------------------- |
| `Propitech/PreferFailValidation`    | `to fail_command.with_error(...)`, not `not_to succeed_command`       |
| `Propitech/PreferSucceedValidation` | `to succeed_command.with_value(...)`, not `not_to fail_command`       |
| `Propitech/PreferBeDeleted`         | `expect(user).to be_deleted`, not a check on `user.deleted_at`        |
| `Propitech/NoNotImplementedError`   | `raise BusinessLogic::AbstractMethodError`, not `NotImplementedError` |
| `Propitech/SeedUsesFactory`         | `FactoryBot.create(:user)` in seeds, not `User.create!` or a command  |
| `Propitech/SeedUsesContainer`       | `container.get(:admin)` in seeds, not `User.find_by`                  |
| `Propitech/CommandActorPolicy`      | `option :actor`, or another line that says who runs the command       |

`be_deleted` works on models that have a `deleted?` method, such as those that
use Paranoia. `CommandActorPolicy` is off by default. Turn it on with the lines
your own `ApplicationCommand` accepts:

```yaml
Propitech/CommandActorPolicy:
  Enabled: true
  PolicyMacros:
    - option :actor
    - runs_as_system
```

## Seed registry

`BusinessLogic::Seed` runs the files in `db/seeds/` in the order they depend on
each other. Create a base class in your app:

```ruby
# app/lib/seed.rb
class Seed < BusinessLogic::Seed
  def self.default_seeds_dir = Rails.root.join("db/seeds")
end
```

Write one class for each seed. `depends_on` names the seeds that run first, and
`container` hands records from one to the next. The records come from your
FactoryBot factories, so keep `factory_bot_rails` in the `development` group too.

```ruby
# db/seeds/users.rb
module Seeds
  class Users < Seed
    def call
      say "Seeding users..."
      container.set(:admin, FactoryBot.create(:user))
    end
  end
end

# db/seeds/companies.rb
module Seeds
  class Companies < Seed
    depends_on :users

    def call
      say "Seeding companies..."
      FactoryBot.create(:company, owner: container.get(:admin))
    end
  end
end
```

Run them all from `db/seeds.rb`, with `bin/rails db:seed`:

```ruby
# db/seeds.rb
Seed.run_all
```

In a test, load the seed files yourself and keep the output quiet:

```ruby
container = BusinessLogic::Seed::Container.new(output: StringIO.new)

Seed.run_all(container, dir: nil) # every seed that is loaded
Seed.run([Seeds::Companies], container) # one seed and those it depends on
```

## Development

```bash
bin/setup            # install the gems
bundle exec rspec    # run the tests
bundle exec rake     # run the tests, RuboCop and Reek
bin/console          # open IRB with the gem loaded
```

[AGENTS.md](AGENTS.md) has the rules for a change and the other checks to run
before you open a pull request. Decisions about the gem's own architecture go in
[docs/adr/](docs/adr/README.md), and [CHANGELOG.md](CHANGELOG.md) lists what
changed.

Report bugs and send pull requests on
[GitHub](https://github.com/propitech/business_logic). Please follow the
[code of conduct](CODE_OF_CONDUCT.md). The gem has an [MIT license](LICENSE.txt).
