# frozen_string_literal: true

require "spec_helper"
require "yaml"
require_relative "../../bin/support/md_guard"

RSpec.describe MdGuard, :aggregate_failures do
  let(:workflow) { YAML.safe_load_file(File.expand_path("../../.github/workflows/main.yml", __dir__)) }
  let(:job) { workflow.fetch("jobs").fetch("build") }
  let(:step) { job.fetch("steps").find { |candidate| candidate["run"].to_s.include?("bin/md-guard") } }

  it "runs in the build job, whose checks main requires, comparing with origin/main" do
    expect(step&.fetch("run")).to eq("ruby bin/md-guard"),
      "main requires the Ruby checks of the build job, so the guard stops a merge only from that job; " \
      "with no --base it compares with origin/main, whatever branch the pull request is opened against"
  end

  it "runs on every Ruby version, after a failed step too" do
    expect(step&.fetch("if")).to eq("${{ !cancelled() }}"),
      "a condition naming a Ruby version skips the guard, with a green job, once that version leaves the matrix"
  end

  it "cannot pass after a failure, or be skipped with its job" do
    expect(step.keys & %w[continue-on-error]).to be_empty
    expect(job.keys & %w[if continue-on-error]).to be_empty
  end

  it "checks out the full history" do
    checkout = job.fetch("steps").find { |candidate| candidate["uses"].to_s.start_with?("actions/checkout@") }

    expect(checkout.dig("with", "fetch-depth")).to eq(0),
      "bin/md-guard needs origin/main and the history to find the merge base with it"
  end
end
