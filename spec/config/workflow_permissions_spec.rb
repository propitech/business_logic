# frozen_string_literal: true

require "spec_helper"
require "yaml"

RSpec.describe "RubyWorkflow", :aggregate_failures do
  let(:workflow) { YAML.safe_load_file(File.expand_path("../../.github/workflows/main.yml", __dir__)) }

  it "gives the token read access to the contents and nothing else" do
    expect(workflow["permissions"]).to eq("contents" => "read"),
      "the repository's default token can write, so the top-level block must stay and grant " \
      "contents: read only; a step shown to need more gets it on its job alone"
  end

  it "leaves every job on the top-level block" do
    widened = workflow.fetch("jobs").select { |_name, job| job.key?("permissions") }

    expect(widened.keys).to be_empty,
      "a job's own block replaces the top-level one, and the repository's default token can write: " \
      "name the job and its exact block here, with contents: read repeated in it"
  end
end
