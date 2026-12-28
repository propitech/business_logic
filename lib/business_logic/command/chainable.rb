# frozen_string_literal: true

module BusinessLogic
  class Command
    # Shared mixin for {Proxy} and {FormBindingProxy} that lets call
    # chains compose in any order:
    #
    #   Cmd.with(contract: X).bind_form(form: f, attrs: :attributes)
    #   Cmd.bind_form(form: f, attrs: :attributes).with(contract: X)
    #
    # Each proxy carries `@root_class` — the original Command class
    # the chain started from — so `.with`'s dependency validation
    # always checks against the declarations on the real class, not
    # the wrapping proxy.
    #
    # {Proxy} documents which value a dependency supplied more than
    # once runs with.
    module Chainable
      attr_reader :root_class

      def with(**dependency_overrides)
        @root_class.validate_dependency_overrides(dependency_overrides)
        Proxy.new(replacing(dependency_overrides), dependency_overrides, root_class: @root_class)
      end

      def bind_form(form:, **attribute_mappings)
        FormBindingProxy.new(self, form: form, attribute_mappings: attribute_mappings, root_class: @root_class)
      end

      protected

      # A copy of this chain in which each name already overridden
      # takes its value from `later_overrides`.
      def replacing(later_overrides)
        inner = @callable.equal?(@root_class) ? @callable : @callable.replacing(later_overrides)
        rebuilt(inner, later_overrides)
      end
    end
  end
end
