# frozen_string_literal: true

require "spec_helper"
require "yaml"

RSpec.describe "WorkflowPermissions", :aggregate_failures do
  describe "Ruby workflow" do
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

  describe "CodeQL workflow" do
    let(:workflow) { YAML.safe_load_file(File.expand_path("../../.github/workflows/codeql.yml", __dir__)) }

    it "gives the token read access to the contents and nothing else" do
      expect(workflow["permissions"]).to eq("contents" => "read"),
        "the repository's default token can write, so the top-level block must stay and grant " \
        "contents: read only; the upload gets security-events: write on the analyze job alone"
    end

    it "widens the token on the analyze job alone" do
      own_blocks = workflow.fetch("jobs").filter_map do |name, job|
        [name, job["permissions"]] if job.key?("permissions")
      end.to_h

      expect(own_blocks).to eq(
        "analyze" => {
          "security-events" => "write",
          "packages" => "read",
          "actions" => "read",
          "contents" => "read"
        }
      ), "a job's own block replaces the top-level one: name each job that has one and its exact block here"
    end
  end
end
