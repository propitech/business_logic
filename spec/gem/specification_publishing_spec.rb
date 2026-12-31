# frozen_string_literal: true

require "spec_helper"

RSpec.describe Gem::Specification do
  it "lets the gem be pushed to no gem server" do
    spec = described_class.load(File.expand_path("../../business_logic.gemspec", __dir__))

    expect(spec.metadata["allowed_push_host"]).to eq("https://never-published.invalid"),
      "the gem is never published, and without this key or with a real server there `gem push` sends it: " \
      "keep the key and a .invalid host, which never resolves"
  end
end
