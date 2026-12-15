require "../spec_helper"
require "../../src/lsp"

private def grammar_pack(directory, name, revision, dependencies = [] of String, tamper = false)
  stage = File.join(directory, "stage-#{name}")
  Dir.mkdir_p(File.join(stage, "queries"))
  library = TreeSitter::LSP::GrammarPacks.platform.starts_with?("win32-") ? "tree-sitter-#{name}.dll" : TreeSitter::LSP::GrammarPacks.platform.starts_with?("darwin-") ? "libtree-sitter-#{name}.dylib" : "libtree-sitter-#{name}.so"
  File.write(File.join(stage, library), "grammar #{name}")
  File.write(File.join(stage, "queries", "highlights.scm"), "; #{name}\n")
  File.write(File.join(stage, "manifest.json"), {
    name: name, revision: revision, platform: TreeSitter::LSP::GrammarPacks.platform,
    abi: 15, library: true,
  }.to_json)
  archive = File.join(directory, "#{name}.tar.gz")
  files = ["manifest.json", library, "queries/highlights.scm"]
  status = Process.run("tar", ["-czf", archive, "-C", stage] + files)
  raise "tar failed" unless status.success?
  bytes = File.read(archive).to_slice
  bytes = File.read(File.join(stage, "queries", "highlights.scm")).to_slice if tamper
  {
    name => {
      revision: revision, abi: 15, dependencies: dependencies,
      platforms: {
        TreeSitter::LSP::GrammarPacks.platform => {
          url: File.basename(archive), sha256: Digest::SHA256.hexdigest(bytes),
          size: bytes.size, lib: library, queries: ["highlights.scm"],
        },
      },
    },
  }
end

private def pack_server_compatibility
  parts = TreeSitter::LSP::VERSION.split('.')
  {minimum: "#{parts[0]}.#{parts[1]}.0", maximum: "#{parts[0]}.#{parts[1].to_i + 1}.0"}
end

describe TreeSitter::LSP::GrammarPacks::Installer do
  it "installs dependencies and atomically records verified packs" do
    directory = File.join(Dir.tempdir, "treesitter-packs-#{Random.rand(UInt64)}")
    Dir.mkdir_p(directory)
    begin
      grammars = grammar_pack(directory, "base", "abc123")
      grammars.merge!(grammar_pack(directory, "child", "def456", ["base"]))
      index = File.join(directory, "index.json")
      File.write(index, {
        schema: 1, server: pack_server_compatibility, grammars: grammars,
      }.to_json)
      installer = TreeSitter::LSP::GrammarPacks::Installer.new(index,
        File.join(directory, "lib"), File.join(directory, "queries"), File.join(directory, "state"))
      statuses = installer.install(["child"])
      statuses.map(&.status).should eq(["current"])
      installer.list.map(&.name).sort.should eq(["base", "child"])
      File.read(File.join(directory, "queries", "base", "highlights.scm")).should contain("base")
      FileUtils.rm_rf(File.join(directory, "queries", "base"))
      installer.list.find!(&.name.==("base")).status.should eq("broken")
      installer.install(["base"]).first.status.should eq("current")
      installer.install(["child"]).first.status.should eq("current")
    ensure
      FileUtils.rm_rf(directory)
    end
  end

  it "installs every grammar of the index" do
    directory = File.join(Dir.tempdir, "treesitter-packs-#{Random.rand(UInt64)}")
    Dir.mkdir_p(directory)
    begin
      grammars = grammar_pack(directory, "base", "abc123")
      grammars.merge!(grammar_pack(directory, "child", "def456", ["base"]))
      index = File.join(directory, "index.json")
      File.write(index, {
        schema: 1, server: pack_server_compatibility, grammars: grammars,
      }.to_json)
      installer = TreeSitter::LSP::GrammarPacks::Installer.new(index,
        File.join(directory, "lib"), File.join(directory, "queries"), File.join(directory, "state"))
      installer.install_all.map { |status| {status.name, status.status} }.should eq([{"base", "current"}, {"child", "current"}])
      output = IO::Memory.new
      error = IO::Memory.new
      TreeSitter::LSP::GrammarCommand.run(["install", "--all", "base", "--index", index], output, error).should eq(1)
      error.to_s.should contain("not both")
    ensure
      FileUtils.rm_rf(directory)
    end
  end

  it "rejects a pack whose digest differs from the index" do
    directory = File.join(Dir.tempdir, "treesitter-packs-#{Random.rand(UInt64)}")
    Dir.mkdir_p(directory)
    begin
      grammars = grammar_pack(directory, "bad", "abc123", tamper: true)
      index = File.join(directory, "index.json")
      File.write(index, {
        schema: 1, server: pack_server_compatibility, grammars: grammars,
      }.to_json)
      installer = TreeSitter::LSP::GrammarPacks::Installer.new(index,
        File.join(directory, "lib"), File.join(directory, "queries"), File.join(directory, "state"))
      expect_raises(TreeSitter::Error, /bytes|checksum/i) { installer.install(["bad"]) }
      Dir.exists?(File.join(directory, "queries", "bad")).should be_false
    ensure
      FileUtils.rm_rf(directory)
    end
  end
end
