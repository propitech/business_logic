# Operation generator

The command is the shape the Propitech Rails baseline mandates, and it is what
`business_logic:install` sets up. A [dry-operation](https://dry-rb.org/gems/dry-operation/1.0/)
pipeline is an opt-in: add `gem "dry-operation", "~> 1.0"` to the Gemfile, run
`bundle install`, and write the base class. `extend Dry::Initializer` lets your
operations declare an `option`, as commands do.

```ruby
# app/business_logic/application_operation.rb
class ApplicationOperation < Dry::Operation
  extend Dry::Initializer
end
```

To generate an operation:

```bash
./bin/rails g business_logic:operation CreateUser
```

End its `call` with the plain value, such as `user`. dry-operation wraps it in a
`Success` for you.
