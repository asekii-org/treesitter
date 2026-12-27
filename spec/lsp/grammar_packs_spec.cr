require "../spec_helper"
require "../../src/lsp"

private def grammar_pack(directory, name, revision, dependencies = [] of String, tamper = false)
  stage = File.join(directory, "stage-#{name}")
  Dir.mkdir_p(File.join(stage, "queries"))
  library = TreeSitter::GrammarPacks.platform.starts_with?("win32-") ? "tree-sitter-#{name}.dll" : TreeSitter::GrammarPacks.platform.starts_with?("darwin-") ? "libtree-sitter-#{name}.dylib" : "libtree-sitter-#{name}.so"
  File.write(File.join(stage, library), "grammar #{name}")
  File.write(File.join(stage, "queries", "highlights.scm"), "; #{name}\n")
  File.write(File.join(stage, "manifest.json"), {
    name: name, revision: revision, platform: TreeSitter::GrammarPacks.platform,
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
        TreeSitter::GrammarPacks.platform => {
          url: File.basename(archive), sha256: Digest::SHA256.hexdigest(bytes),
          size: bytes.size, lib: library, queries: ["highlights.scm"],
        },
      },
    },
  }
end

private def pack_server_compatibility
  parts = TreeSitter::VERSION.split('.')
  {minimum: "#{parts[0]}.#{parts[1]}.0", maximum: "#{parts[0]}.#{parts[1].to_i + 1}.0"}
end

describe TreeSitter::GrammarPacks::Installer do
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
      installer = TreeSitter::GrammarPacks::Installer.new(index,
        File.join(directory, "lib"), File.join(directory, "queries"), File.join(directory, "state"))
      statuses = installer.install(["child"])
      statuses.map(&.status.to_s.underscore).should eq(["current"])
      installer.list.map(&.name).sort.should eq(["base", "child"])
      File.read(File.join(directory, "queries", "base", "highlights.scm")).should contain("base")
      FileUtils.rm_rf(File.join(directory, "queries", "base"))
      installer.list.find!(&.name.==("base")).status.should eq(TreeSitter::GrammarPacks::State::Broken)
      installer.install(["base"]).first.status.should eq(TreeSitter::GrammarPacks::State::Current)
      installer.install(["child"]).first.status.should eq(TreeSitter::GrammarPacks::State::Current)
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
      installer = TreeSitter::GrammarPacks::Installer.new(index,
        File.join(directory, "lib"), File.join(directory, "queries"), File.join(directory, "state"))
      installer.install_all.map { |status| {status.name, status.status} }.should eq([{"base", TreeSitter::GrammarPacks::State::Current}, {"child", TreeSitter::GrammarPacks::State::Current}])
      output = IO::Memory.new
      error = IO::Memory.new
      TreeSitter::LSP::GrammarCommand.run(["install", "--all", "base", "--index", index], output, error).should eq(1)
      error.to_s.should contain("not both")
    ensure
      FileUtils.rm_rf(directory)
    end
  end

  it "installs the other grammars when one of --all fails" do
    directory = File.join(Dir.tempdir, "treesitter-packs-#{Random.rand(UInt64)}")
    Dir.mkdir_p(directory)
    begin
      grammars = grammar_pack(directory, "bad", "abc123", tamper: true).merge(grammar_pack(directory, "good", "def456"))
      index = File.join(directory, "index.json")
      File.write(index, {schema: 1, server: pack_server_compatibility, grammars: grammars}.to_json)
      installer = TreeSitter::GrammarPacks::Installer.new(index,
        File.join(directory, "lib"), File.join(directory, "queries"), File.join(directory, "state"))
      failed = [] of String
      statuses = installer.install_all { |name, _| failed << name }
      failed.should eq(["bad"])
      statuses.find! { |status| status.name == "good" }.status.should eq(TreeSitter::GrammarPacks::State::Current)
      expect_raises(TreeSitter::Error, /cannot install grammars bad/) { installer.install_all }
      error = IO::Memory.new
      variables = {"TREESITTER_LSP_LIBDIR" => "lib2", "TREESITTER_LSP_QUERYDIR" => "queries2", "TREESITTER_LSP_STATEDIR" => "state2"}
      saved = variables.keys.map { |key| {key, ENV[key]?} }
      begin
        variables.each { |key, value| ENV[key] = File.join(directory, value) }
        TreeSitter::LSP::GrammarCommand.run(["install", "--all", "--index", index], IO::Memory.new, error).should eq(1)
      ensure
        saved.each { |key, value| ENV[key] = value }
      end
      error.to_s.should contain("bad: ")
      error.to_s.should contain("1 grammar(s) failed: bad")
      File.exists?(File.join(directory, "state2", "good.json")).should be_true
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
      installer = TreeSitter::GrammarPacks::Installer.new(index,
        File.join(directory, "lib"), File.join(directory, "queries"), File.join(directory, "state"))
      expect_raises(TreeSitter::Error, /bytes|checksum/i) { installer.install(["bad"]) }
      Dir.exists?(File.join(directory, "queries", "bad")).should be_false
    ensure
      FileUtils.rm_rf(directory)
    end
  end

  it "accepts an index whose server range spans several versions" do
    directory = File.join(Dir.tempdir, "treesitter-packs-#{Random.rand(UInt64)}")
    Dir.mkdir_p(directory)
    begin
      index = File.join(directory, "index.json")
      File.write(index, {
        schema: 1, server: {minimum: "0.1.0", maximum: "1000.0.0"}, release: "grammars-2026.12.27",
        grammars: grammar_pack(directory, "base", "abc123"),
      }.to_json)
      installer = TreeSitter::GrammarPacks::Installer.new(index,
        File.join(directory, "lib"), File.join(directory, "queries"), File.join(directory, "state"))
      installer.install(["base"]).first.status.should eq(TreeSitter::GrammarPacks::State::Current)
    ensure
      FileUtils.rm_rf(directory)
    end
  end

  it "names the server range of an index that excludes this version" do
    directory = File.join(Dir.tempdir, "treesitter-packs-#{Random.rand(UInt64)}")
    Dir.mkdir_p(directory)
    begin
      index = File.join(directory, "index.json")
      File.write(index, {
        schema: 1, server: {minimum: "1000.0.0", maximum: "1001.0.0"},
        grammars: grammar_pack(directory, "base", "abc123"),
      }.to_json)
      installer = TreeSitter::GrammarPacks::Installer.new(index,
        File.join(directory, "lib"), File.join(directory, "queries"), File.join(directory, "state"))
      expect_raises(TreeSitter::Error, "supports servers >=1000.0.0 <1001.0.0") { installer.install(["base"]) }
    ensure
      FileUtils.rm_rf(directory)
    end
  end

  it "reads an index that does not depend on the server version" do
    TreeSitter::GrammarPacks::DEFAULT_INDEX.should end_with("/download/grammar-index-#{TreeSitter::GrammarPacks::SCHEMA}/grammar-packs.json")
  end
end
