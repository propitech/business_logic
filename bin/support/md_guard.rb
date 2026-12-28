# frozen_string_literal: true

require "open3"

# Fails a change that adds a Markdown file outside the allowed paths, or grows one there.
# @example
#   exit MdGuard.new(root: Pathname.pwd, out: $stdout, err: $stderr).verify(base: "origin/main")
class MdGuard
  # Where a Markdown file may be added or grow, matched from the repository root, ignoring case.
  ALLOWED = %w[
    AGENTS.md README.md CLAUDE.md CHANGELOG.md CODE_OF_CONDUCT.md TODO.md
    docs/adr/**/*.md
    lib/generators/**/README.md
    .config/propitech/agents/**/*.md
  ].freeze

  MARKDOWN = /\.md\z/i
  MATCH = File::FNM_PATHNAME | File::FNM_CASEFOLD | File::FNM_DOTMATCH

  # One `git diff -z --numstat` row: "added\tdeleted\tpath\0", or for a rename
  # "added\tdeleted\t\0from\0to\0". A binary file states "-" for both counts.
  NUMSTAT = /([\d-]+)\t([\d-]+)\t(?:\0([^\0]*)\0)?([^\0]+)\0/

  # One Markdown file the change added or grew; `verb` is "added" or "grew".
  Change = Data.define(:path, :verb) do
    def to_s = "#{path} (#{verb})"
  end

  class << self
    # Whether a Markdown file may be added or grow at the path.
    def allowed?(path) = ALLOWED.any? { |pattern| File.fnmatch?(pattern, path, MATCH) }

    # @param added [Array<String>] the paths the change added
    # @param numstat [String] the change's `git diff -z -M --numstat`
    # @return [Array<Change>] each Markdown file added, renamed from a file that was not Markdown or
    #   from an allowed path, or grown: more lines added than deleted
    def changes(added, numstat)
      numstat.scan(NUMSTAT).filter_map do |plus, minus, from, path|
        next unless path.match?(MARKDOWN)

        verb = created?(added, from, path) ? "added" : ("grew" if plus.to_i > minus.to_i)
        verb && Change.new(path, verb)
      end
    end

    private

    # A path renamed from a file that was not Markdown, or from an allowed path, counts as created,
    # as an added one does.
    def created?(added, from, path)
      added.include?(path) || (from && (!from.match?(MARKDOWN) || allowed?(from)))
    end
  end

  # @param root [Pathname, String] the repository root
  # @param out [IO] where a pass or a skip goes
  # @param err [IO] where a failure goes
  def initialize(root:, out:, err:)
    @root = root.to_s
    @out = out
    @err = err
  end

  # @param base [String, nil] the revision HEAD is compared with, from their merge base; nil or
  #   empty means there is no pull request base, which skips
  # @return [Integer] 0 when no blocked Markdown file is added or grown, 1 otherwise
  def verify(base:)
    return skip if base.to_s.empty?

    blocked = blocked_changes(base)
    return unreadable(base) unless blocked

    blocked.empty? ? pass(base) : refuse(blocked)
  end

  private

  # @return [Array<Change>, nil] the changes outside the allowed paths; nil where git cannot read
  #   the base or the diff
  def blocked_changes(base)
    revision = git("merge-base", base, "HEAD")&.strip
    added = revision && diff(revision, "--name-only", "--diff-filter=A")
    numstat = added && diff(revision, "--numstat")
    numstat && MdGuard.changes(added.split("\0"), numstat).reject { |change| MdGuard.allowed?(change.path) }
  end

  def diff(revision, *) = git("diff", "-z", "-M", *, revision, "HEAD")

  # GIT_TERMINAL_PROMPT=0: a command that needs credentials fails instead of waiting for input.
  def git(*)
    out, _err, status = Open3.capture3({"GIT_TERMINAL_PROMPT" => "0"}, "git", "-C", @root, *)
    out if status.success?
  end

  def skip
    @out.puts "md-guard: no pull request base, skipped"
    0
  end

  def pass(base)
    @out.puts "md-guard: OK (no committed Markdown file added or grown outside the allowed paths since #{base})"
    0
  end

  def unreadable(base)
    @err.puts "md-guard: fails; the base `#{base}` could not be read, so no change can be compared: " \
              "fetch it (git fetch origin) and run the guard again"
    1
  end

  def refuse(blocked)
    @err.puts("md-guard: fails; Markdown may be added or grow only on the allowed paths:",
      blocked.map { |change| "  #{change}" },
      "Allowed: #{ALLOWED.join(', ')}",
      "Documentation for the gem's users goes to README.md, a decision about this repository's " \
      "architecture to docs/adr/, a rule into a test, and any other narrative to Notion; " \
      "a Markdown file elsewhere may shrink or be deleted")
    1
  end
end
