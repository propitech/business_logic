# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../../bin/support/md_guard"

# Each example builds a repository whose base commit origin/main points at, then changes Markdown on
# top of it, as a branch would, and runs the guard against the real diff.
RSpec.describe MdGuard, :aggregate_failures do
  subject(:guard) { described_class.new(root:, out:, err:) }

  let(:root) { Pathname.new(Dir.mktmpdir("md-guard")) }
  let(:out) { StringIO.new }
  let(:err) { StringIO.new }

  after { FileUtils.remove_entry(root) }

  before do
    git("init", "--quiet", "-b", "main")
    write_lines("docs/testing.md", 4)
    write_lines("docs/adr/0099-seed.md", 2)
    write_lines("README.md", 2)
    write_lines("CHANGELOG.md", 2)
    commit("base")
    git("update-ref", "refs/remotes/origin/main", "HEAD")
  end

  def write(path, text)
    file = root / path
    FileUtils.mkpath(file.dirname)
    File.write(file, text)
  end

  def write_lines(path, count, word = "line")
    write(path, Array.new(count) { |index| "#{word} #{index}\n" }.join)
  end

  def git(*)
    output, status = Open3.capture2e("git", "-C", root.to_s, "-c", "user.email=a@b.c", "-c", "user.name=a",
      "-c", "commit.gpgsign=false", *)
    raise "git failed: #{output}" unless status.success?

    output
  end

  def commit(message) = git("add", "-A") && git("commit", "--quiet", "-m", message)

  def change(path, text)
    write(path, text)
    commit("change")
  end

  def change_lines(path, count, word = "line")
    write_lines(path, count, word)
    commit("change")
  end

  def verify = guard.verify(base: "origin/main")

  describe "a blocked path" do
    it "fails a Markdown file the change adds, naming the path" do
      change_lines("docs/x.md", 3)

      expect(verify).to eq(1)
      expect(err.string).to include("docs/x.md (added)")
    end

    it "fails a Markdown file that gains two lines and loses one" do
      change("docs/testing.md", "line 0\nline 2\nline 3\nnew 0\nnew 1\n")

      expect(verify).to eq(1)
      expect(err.string).to include("docs/testing.md (grew)")
    end

    it "names the allowed paths and where text goes instead" do
      change_lines("docs/x.md", 1)
      verify

      expect(err.string).to include("docs/adr/**/*.md", "lib/generators/**/README.md",
        "Documentation for the gem's users goes to README.md",
        "a decision about this repository's architecture to docs/adr/", "a rule into a test",
        "any other narrative to Notion")
    end

    it "counts a Markdown extension in any case" do
      change_lines("docs/LOUD.MD", 1)

      expect(verify).to eq(1)
      expect(err.string).to include("docs/LOUD.MD (added)")
    end

    it "fails a rename that also grows the file" do
      git("mv", "docs/testing.md", "docs/moved.md")
      change_lines("docs/moved.md", 6)

      expect(verify).to eq(1)
      expect(err.string).to include("docs/moved.md")
    end

    it "fails a file that was not Markdown renamed to a Markdown name" do
      write_lines("docs/notes.txt", 3)
      commit("text file")
      git("update-ref", "refs/remotes/origin/main", "HEAD")
      git("mv", "docs/notes.txt", "docs/notes.md")
      commit("rename")

      expect(verify).to eq(1)
      expect(err.string).to include("docs/notes.md (added)")
    end

    it "fails a file moved from an allowed path" do
      write_lines("docs/adr/0001-x.md", 3)
      commit("decision record")
      git("update-ref", "refs/remotes/origin/main", "HEAD")
      git("mv", "docs/adr/0001-x.md", "docs/x.md")
      commit("move")

      expect(verify).to eq(1)
      expect(err.string).to include("docs/x.md (added)")
    end

    it "passes a file that shrinks, gaining one line and losing two" do
      change("docs/testing.md", "line 0\nline 3\nnew 0\n")

      expect(verify).to eq(0)
    end

    it "passes a file rewritten with as many lines as it lost" do
      change_lines("docs/testing.md", 4, "other")

      expect(verify).to eq(0)
    end

    it "passes a deleted file" do
      (root / "docs/testing.md").delete
      commit("delete")

      expect(verify).to eq(0)
    end

    it "passes a pure rename" do
      git("mv", "docs/testing.md", "docs/renamed.md")
      commit("rename")

      expect(verify).to eq(0)
    end
  end

  describe "an allowed path" do
    it "passes a decision record the change adds" do
      change_lines("docs/adr/0001-x.md", 3)

      expect(verify).to eq(0)
      expect(out.string).to include("md-guard: OK")
    end

    it "passes lines added to CHANGELOG.md and nothing else" do
      change_lines("CHANGELOG.md", 5)

      expect(verify).to eq(0)
    end

    it "passes a move between two allowed paths" do
      git("mv", "docs/adr/0099-seed.md", "docs/adr/0100-moved.md")
      commit("move")

      expect(verify).to eq(0)
    end

    it "passes the root README but not a README one folder down" do
      write_lines("README.md", 5)
      change_lines("docs/README.md", 1)

      expect(verify).to eq(1)
      expect(err.string).to include("docs/README.md (added)")
      expect(err.string).not_to include("  README.md")
    end
  end

  describe "the base" do
    it "fails naming a base that cannot be read" do
      expect(guard.verify(base: "origin/gone")).to eq(1)
      expect(err.string).to include("`origin/gone` could not be read")
    end

    it "compares from the merge base, so a later commit on the base is not the change's" do
      git("branch", "work")
      (root / "docs/testing.md").delete
      commit("delete on the base")
      git("update-ref", "refs/remotes/origin/main", "HEAD")
      git("checkout", "--quiet", "work")
      change_lines("docs/adr/0101-y.md", 1)

      expect(verify).to eq(0)
    end

    it "skips with a note where there is no pull request base" do
      change_lines("docs/x.md", 3)

      expect(guard.verify(base: "")).to eq(0)
      expect(out.string).to eq("md-guard: no pull request base, skipped\n")
    end
  end

  describe "bin/md-guard" do
    before do
      %w[bin/md-guard bin/support/md_guard.rb].each do |path|
        (root / path).dirname.mkpath
        FileUtils.cp(File.expand_path("../../#{path}", __dir__), root / path)
      end
    end

    def run_binstub(*) = Open3.capture3(RbConfig.ruby, (root / "bin/md-guard").to_s, *)

    it "fails with the path on stderr where it compares with origin/main by default" do
      change_lines("docs/x.md", 3)
      _out, stderr, status = run_binstub

      expect(status.exitstatus).to eq(1)
      expect(stderr).to include("docs/x.md (added)")
    end

    it "passes an allowed path compared with the base it is given" do
      base = git("rev-parse", "HEAD").strip
      change_lines("docs/adr/0001-x.md", 3)
      stdout, _err, status = run_binstub("--base", base)

      expect(status.exitstatus).to eq(0)
      expect(stdout).to include("md-guard: OK", base)
    end

    it "skips where the base it is given is empty" do
      change_lines("docs/x.md", 3)
      stdout, _err, status = run_binstub("--base", "")

      expect(status.exitstatus).to eq(0)
      expect(stdout).to eq("md-guard: no pull request base, skipped\n")
    end
  end

  describe ".allowed?" do
    it "allows each path on the list, ignoring case" do
      paths = [
        "AGENTS.md", "agents.md", "README.md", "CLAUDE.md", "CHANGELOG.md", "CODE_OF_CONDUCT.md", "TODO.md",
        "docs/adr/0001-x.md", "docs/adr/area/0002-y.md", "lib/generators/business_logic/operation/README.md",
        ".config/propitech/agents/deltas.md"
      ]

      expect(paths.reject { |path| described_class.allowed?(path) }).to be_empty
    end

    it "blocks the documents that may only shrink" do
      paths = [
        "NOTICE.md", "installation.md", "docs/README.md", "docs/TODO.md", "docs/agents-plans/0003-x.md",
        "lib/README.md", "lib/generators/business_logic/operation/NOTES.md"
      ]

      expect(paths.select { |path| described_class.allowed?(path) }).to be_empty
    end
  end
end
