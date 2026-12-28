# frozen_string_literal: true

require "spec_helper"
require_relative "../../bin/support/md_guard"

RSpec.describe MdGuard, :aggregate_failures do
  it "is left out of the files the gem ships" do
    files = Gem::Specification.load(File.expand_path("../../business_logic.gemspec", __dir__)).files

    expect(files).to include("lib/business_logic.rb"),
      "the gemspec turns a `git ls-files` error into an empty list, which would pass the next check"
    shipped = files.grep(/md[_-]guard/)
    expect(shipped).to be_empty,
      "the gem would ship #{shipped.join(', ')}: keep the guard under bin/, which the gemspec leaves out, " \
      "since apps install this gem from GitHub and lib/ would sit beside their own lib/md_guard.rb"
  end
end
