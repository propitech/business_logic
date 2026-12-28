# frozen_string_literal: true

require "spec_helper"
require "business_logic/form"

# Specs for required-field inference on BusinessLogic::Form.
#
# Source of truth is the dry-validation Contract bound to a Form by
# convention (Forms::Foo::BarForm -> Contracts::Foo::BarContract) or
# by explicit `validates_with_contract` declaration.
module ContractConventionSpec
  module Contracts
    module Users
      class BasicInfoContract < Dry::Validation::Contract
        params do
          required(:first_name).filled(:string)
          optional(:nickname).filled(:string)
        end
      end
    end
  end

  module Forms
    module Users
      class BasicInfoForm < BusinessLogic::Form
        attribute :first_name, :string
        attribute :nickname, :string
      end

      class OrphanForm < BusinessLogic::Form
        attribute :anything, :string
      end

      class ExplicitForm < BusinessLogic::Form
        validates_with_contract ContractConventionSpec::Contracts::Users::BasicInfoContract
        attribute :first_name, :string
      end
    end
  end
end

RSpec.describe BusinessLogic::Form do
  describe ".contract_class" do
    it "resolves the sibling Contract via the Forms:: -> Contracts:: convention" do
      expect(ContractConventionSpec::Forms::Users::BasicInfoForm.contract_class)
        .to eq(ContractConventionSpec::Contracts::Users::BasicInfoContract)
    end

    it "returns nil when no matching Contract constant exists" do
      expect(ContractConventionSpec::Forms::Users::OrphanForm.contract_class).to be_nil
    end

    it "honours the explicit binding when validates_with_contract is set" do
      expect(ContractConventionSpec::Forms::Users::ExplicitForm.contract_class)
        .to eq(ContractConventionSpec::Contracts::Users::BasicInfoContract)
    end

    it "prefers the explicit binding over a Contract the convention would find" do
      stub_const("Contracts::CreateUser", Class.new(Dry::Validation::Contract))
      stub_const("Forms::CreateUser", Class.new(described_class))
      explicit = ContractConventionSpec::Contracts::Users::BasicInfoContract
      Forms::CreateUser.validates_with_contract(explicit)

      expect(Forms::CreateUser.contract_class).to eq(explicit)
    end

    it "gives a subclass its parent's explicit binding, not the Contract its own name would find" do
      stub_const("Contracts::CreateUser", Class.new(Dry::Validation::Contract))
      stub_const("Forms::CreateUser", Class.new(ContractConventionSpec::Forms::Users::ExplicitForm))

      expect(Forms::CreateUser.contract_class).to eq(ContractConventionSpec::Contracts::Users::BasicInfoContract)
    end

    it "resolves a top-level Forms:: name that has no Form suffix" do
      stub_const("Contracts::CreateUser", Class.new(Dry::Validation::Contract))
      stub_const("Forms::CreateUser", Class.new(described_class))

      expect(Forms::CreateUser.contract_class).to eq(Contracts::CreateUser)
    end

    it "returns nil outside a Forms namespace, even beside a Contract named after the form" do
      stub_const("Outside::ProfileContract", Class.new(Dry::Validation::Contract))
      stub_const("Outside::ProfileForm", Class.new(described_class))

      expect(Outside::ProfileForm.contract_class).to be_nil
    end
  end

  describe ".required_attributes" do
    def required_by(contract)
      Class.new(BusinessLogic::Form) { validates_with_contract contract }.required_attributes
    end

    it "lists every top-level required(...) key from the bound contract" do
      expect(ContractConventionSpec::Forms::Users::BasicInfoForm.required_attributes)
        .to include("first_name")
    end

    it "excludes optional(...) keys" do
      expect(ContractConventionSpec::Forms::Users::BasicInfoForm.required_attributes)
        .not_to include("nickname")
    end

    it "returns an empty set when no contract is resolvable" do
      expect(ContractConventionSpec::Forms::Users::OrphanForm.required_attributes).to be_empty
    end

    it "returns an empty set when the convention finds a namespace module", :aggregate_failures do
      stub_const("Contracts::CreateUser", Module.new)
      stub_const("Forms::CreateUser", Class.new(described_class))

      expect(Forms::CreateUser.contract_class).to eq(Contracts::CreateUser)
      expect(Forms::CreateUser.required_attributes).to eq(Set[])
    end

    it "returns an empty set when the contract has no schema" do
      expect(required_by(Class.new(Dry::Validation::Contract))).to eq(Set[])
    end

    it "lists the required keys of a contract with a required option" do
      contract = Class.new(Dry::Validation::Contract) do
        option :tenant
        params { required(:email).filled(:string) }
      end

      expect(required_by(contract)).to eq(Set["email"])
    end

    it "lists the required keys of a contract whose constructor takes a positional argument" do
      contract = Class.new(Dry::Validation::Contract) do
        param :tenant
        params { required(:email).filled(:string) }
      end

      expect(required_by(contract)).to eq(Set["email"])
    end

    it "lets an error from a schema step reach the caller" do
      contract = Class.new(Dry::Validation::Contract) do
        params do
          required(:name).filled(:string)
          before(:key_coercer) { |result| result[:name].strip }
        end
      end

      expect { required_by(contract) }.to raise_error(NoMethodError, /strip/)
    end

    context "with a before step that fills a required(...) key in" do
      let(:contract) do
        Class.new(Dry::Validation::Contract) do
          params do
            required(:email).filled(:string)
            required(:locale).filled(:string)
            before(:key_coercer) { |result| {locale: "en"}.merge(result.to_h) }
          end
        end
      end

      it "leaves that key out" do
        expect(required_by(contract)).to eq(Set["email"])
      end
    end

    context "with an inherited contract" do
      let(:parent) do
        Class.new(Dry::Validation::Contract) do
          params { required(:email).filled(:string) }
        end
      end

      it "lists the parent's keys and its own for a child with a schema block" do
        child = Class.new(parent) { params { required(:password).filled(:string) } }

        expect(required_by(child)).to eq(Set["email", "password"])
      end

      it "returns an empty set for a child with no schema block of its own" do
        expect(required_by(Class.new(parent))).to eq(Set[])
      end
    end

    it "reports a nested required hash by its top-level key only" do
      contract = Class.new(Dry::Validation::Contract) do
        params do
          required(:address).hash { required(:line1).filled(:string) }
        end
      end

      expect(required_by(contract)).to eq(Set["address"])
    end

    context "with a rule(...) that passes on an empty hash" do
      let(:contract) do
        Class.new(Dry::Validation::Contract) do
          params do
            required(:name).filled(:string)
            optional(:kind).filled(:string)
            optional(:company).filled(:string)
          end
          rule(:company) { key.failure("is missing") if values[:kind] == "business" && !key? }
        end
      end

      it "lists the required keys only" do
        expect(required_by(contract)).to eq(Set["name"])
      end
    end

    context "with a rule(...) that fails on an absent optional key" do
      let(:contract) do
        Class.new(Dry::Validation::Contract) do
          params do
            required(:name).filled(:string)
            optional(:company).filled(:string)
          end
          rule(:company) { key.failure("is missing") unless key? }
        end
      end

      it "leaves out the key only the rule asks for" do
        expect(required_by(contract)).to eq(Set["name"])
      end
    end

    context "with a rule(...) that raises NoMethodError on an absent value" do
      let(:contract) do
        Class.new(Dry::Validation::Contract) do
          params do
            required(:name).filled(:string)
            optional(:age).filled(:integer)
          end
          rule(:age) { key.failure("is too low") if value < 18 }
        end
      end

      it "still lists the required keys" do
        expect(required_by(contract)).to eq(Set["name"])
      end
    end
  end

  describe ".attribute_required?" do
    let(:form) { ContractConventionSpec::Forms::Users::BasicInfoForm }

    it "returns true for required keys" do
      expect(form.attribute_required?(:first_name)).to be true
    end

    it "returns false for optional keys" do
      expect(form.attribute_required?(:nickname)).to be false
    end

    it "accepts attribute names as strings", :aggregate_failures do
      expect(form.attribute_required?("first_name")).to be true
      expect(form.attribute_required?("nickname")).to be false
    end

    it "counts a presence validator on a key the bound contract marks optional" do
      validated = Class.new(BusinessLogic::Form) do
        validates_with_contract ContractConventionSpec::Contracts::Users::BasicInfoContract
        attribute :nickname, :string
        validates :nickname, presence: true
      end

      expect(validated.attribute_required?(:nickname)).to be true
    end

    context "with a contract that cannot be built" do
      let(:contract) do
        Class.new(Dry::Validation::Contract) do
          param :tenant
          params { required(:email).filled(:string) }
        end
      end
      let(:unbuildable) do
        bound = contract
        Class.new(described_class) do
          validates_with_contract bound
          attribute :nickname, :string
          validates :nickname, presence: true
        end
      end

      it "counts the required keys and the presence validators", :aggregate_failures do
        expect(unbuildable.attribute_required?(:email)).to be true
        expect(unbuildable.attribute_required?(:nickname)).to be true
        expect(unbuildable.attribute_required?(:other)).to be false
      end
    end
  end

  describe "#valid?" do
    let(:form_class) { ContractConventionSpec::Forms::Users::BasicInfoForm }

    it "accepts an empty contract-backed form, which gets no validators", :aggregate_failures do
      form_class.required_attributes

      expect(form_class.new.valid?).to be true
      expect(form_class.validators_on(:first_name)).to be_empty
    end
  end

  describe "#required?" do
    let(:form) { ContractConventionSpec::Forms::Users::BasicInfoForm.new }

    it "delegates to the class-level attribute_required? for required keys" do
      expect(form.required?(:first_name)).to be true
    end

    it "delegates to the class-level attribute_required? for optional keys" do
      expect(form.required?(:nickname)).to be false
    end
  end

  describe "ActiveModel fallback" do
    let(:form_class) do
      Class.new(BusinessLogic::Form) do
        def self.name = "TopLevel::PresenceOnlyForm"

        attribute :nickname, :string
        validates :nickname, presence: true
      end
    end

    it "still reports required when an attribute has a presence validator and no contract is bound" do
      expect(form_class.attribute_required?(:nickname)).to be true
    end

    it "stays false for attributes with no validator and no contract" do
      expect(form_class.attribute_required?(:other)).to be false
    end
  end

  describe "memoisation" do
    let(:contract) do
      Class.new(Dry::Validation::Contract) do
        params { required(:email).filled(:string) }
      end
    end
    let(:form) do
      bound = contract
      Class.new(BusinessLogic::Form) do
        validates_with_contract bound
        attribute :email, :string
      end
    end

    it "introspects the contract only once per form class" do
      allow(contract).to receive(:schema).and_call_original
      3.times { form.required_attributes }
      expect(contract).to have_received(:schema).once
    end
  end
end
