# Builds release indexes and deterministic grammar archives.
require "json"
require "yaml"
require "compress/gzip"
require "digest/sha256"
require "file_utils"
require "option_parser"

module TreeSitterRelease
  VERSION    = {{ read_file("#{__DIR__}/../shard.yml").lines.find(&.starts_with?("version:")).split(":").last.strip }}
  REPOSITORY = "https://github.com/asekii-org/treesitter"

  struct Artifact
    include JSON::Serializable
    property url : String
    property sha256 : String
    property size : Int64
    property lib : String?
    property queries : Array(String)
    # Digest of everything the pack is built from; equal digests allow reusing an earlier release's pack.
    property source : String?

    def initialize(@url, @sha256, @size, @lib, @queries, @source = nil)
    end
  end

  struct Compatibility
    include JSON::Serializable
    property minimum : String
    property maximum : String

    def initialize(@minimum, @maximum)
    end
  end

  struct Entry
    include JSON::Serializable
    property revision : String
    property abi : Int32
    property dependencies : Array(String)
    property platforms : Hash(String, Artifact)

    def initialize(@revision, @abi, @dependencies, @platforms)
    end
  end

  struct RuntimeLibrary
    include JSON::Serializable
    property name : String
    property url : String
    property sha256 : String
    property size : Int64

    def initialize(@name, @url, @sha256, @size)
    end
  end

  struct ServerArtifact
    include JSON::Serializable
    property url : String
    property sha256 : String
    property size : Int64
    property libraries : Array(RuntimeLibrary)

    def initialize(@url, @sha256, @size, @libraries)
    end
  end

  struct Index
    include JSON::Serializable
    property schema : Int32
    property server : Compatibility
    property release : String
    property grammars : Hash(String, Entry)

    def initialize(@schema, @server : Compatibility, @release, @grammars)
    end
  end

  # Tags of grammar releases: a date, with a counter for further releases of one day.
  GRAMMAR_TAG = /\Agrammars-[0-9]{4}\.[0-9]{2}\.[0-9]{2}(\.[0-9]+)?\z/

  def self.run(command, input, output, version, tag, platform, names, previous = nil)
    case command
    when "grammar-packs"
      pack(output, grammar_tag(tag), platform, names)
    when "merge-packs"
      merge(input, output, grammar_tag(tag), previous)
    when "server-index"
      servers(input, output, version)
    else
      raise ArgumentError.new("expected grammar-packs, merge-packs or server-index")
    end
  end

  PLATFORMS = [
    {os: "ubuntu-latest", target: "linux-x64"},
    {os: "ubuntu-24.04-arm", target: "linux-arm64"},
  ]

  # Returns the grammar build matrix: per platform, the grammars split into at most *shards*
  # jobs. With a *previous* release index, grammars whose pack would be unchanged are left out;
  # the matrix is `{"include": []}` when nothing changed.
  def self.matrix(shards, previous = nil, targets = [] of String)
    raise ArgumentError.new("shard count must be positive") unless shards > 0
    root = File.expand_path("..", __DIR__)
    registry = YAML.parse(File.read(File.join(root, "tools", "grammars.yml"))).as_h
    earlier = previous ? Index.from_json(File.read(previous)).grammars : {} of String => Entry
    names = registry["grammars"].as_h.keys.map(&.as_s).sort
    platforms = targets.empty? ? PLATFORMS : PLATFORMS.select { |platform| targets.includes?(platform[:target]) }
    jobs = platforms.flat_map do |platform|
      changed = names.reject { |name| reusable(earlier, root, registry, name, platform[:target]) }
      groups = Array.new(shards) { [] of String }
      changed.each_with_index { |name, index| groups[index % shards] << name }
      groups.reject(&.empty?).each_with_index.map do |group, index|
        {os: platform[:os], target: platform[:target], shard: index, names: group}
      end
    end
    {include: jobs}.to_json
  end

  # Returns the previous release's artifact of *name* for *platform* when its source digest
  # equals the current one.
  private def self.reusable(earlier, root, registry, name, platform) : Artifact?
    prior = earlier[name]?.try(&.platforms[platform]?)
    return unless prior && (source = prior.source)
    prior if source == source_digest(root, registry, name, platform)
  end

  # Digest of everything a pack is built from, computable without building it: the registry
  # entry (with its pinned revision), the CLI version and ABI, the platform, the shard's query
  # files and licenses, and a local grammar's sources. Bump PACK_FORMAT when packing changes.
  PACK_FORMAT = 1

  private def self.source_digest(root, registry, name, platform)
    raw = registry["grammars"].as_h[name]
    digest = Digest::SHA256.new
    digest << {PACK_FORMAT, name, raw.to_json, registry["cli"]?.to_s, registry["abi"]?.to_s, platform}.to_json
    files = Dir.glob(File.join(root, "languages", name, "queries", "*.scm")) +
            [File.join(root, "LICENSE"), File.join(root, "languages", "LICENSE.md")]
    if raw.as_h["local"]?.try(&.as_bool)
      files << File.join(root, "languages", name, "grammar.js")
      files.concat(Dir.glob(File.join(root, "languages", name, "src", "**", "*")))
    end
    files.select { |path| File.file?(path) }.sort.each do |path|
      digest << Path[path].relative_to(root).to_s << "\0" << File.read(path) << "\0"
    end
    digest.hexfinal
  end

  private def self.grammar_tag(tag) : String
    raise ArgumentError.new("--tag grammars-YYYY.MM.DD[.N] is required") unless tag && tag.matches?(GRAMMAR_TAG)
    tag
  end

  private def self.pack(output, release, platform, names)
    root = File.expand_path("..", __DIR__)
    registry = YAML.parse(File.read(File.join(root, "tools", "grammars.yml"))).as_h
    abi = registry["abi"].as_i
    entries = registry["grammars"].as_h
    selected = names.empty? ? entries.keys.map(&.as_s) : names
    selected.each { |name| raise ArgumentError.new("unknown grammar #{name}") unless entries.has_key?(name) }
    libdir = ENV["TREESITTER_RELEASE_LIBDIR"]? || File.join(Path.home.to_s, ".local", "lib")
    querydir = ENV["TREESITTER_RELEASE_QUERYDIR"]? || File.join(ENV["XDG_DATA_HOME"]? || File.join(Path.home.to_s, ".local", "share"), "tree-sitter", "queries")
    statedir = ENV["TREESITTER_RELEASE_STATEDIR"]? || File.join(ENV["XDG_STATE_HOME"]? || File.join(Path.home.to_s, ".local", "state"), "treesitter")
    cachedir = ENV["XDG_CACHE_HOME"]? || File.join(Path.home.to_s, ".cache")
    extension = platform.starts_with?("darwin-") ? "dylib" : platform.starts_with?("win32-") ? "dll" : "so"
    FileUtils.mkdir_p(output)
    result = {} of String => Entry

    selected.each do |name|
      raw = entries[name].as_h
      revision = raw["revision"]?.try(&.as_s) || "-"
      if url = raw["url"]?.try(&.as_s)
        cache_name = url.sub(/^[a-z]*:\/\//, "").gsub(/[^A-Za-z0-9._-]/, "_")
        gitdir = File.join(cachedir, "treesitter", "git", cache_name)
        revision = capture("git", ["--git-dir=#{gitdir}", "rev-parse", "refs/pins/#{revision}^{commit}"])
      end
      source_queries = File.join(root, "languages", name, "queries")
      queries = Dir.glob(File.join(source_queries, "*.scm")).sort.map { |path| File.basename(path) }
      revision = "queries:#{query_digest(source_queries)}" if revision == "-" && !queries.empty?
      dependencies = raw["requires"]?.try(&.as_a.map(&.as_s)) || [] of String
      queries.each do |query|
        File.each_line(File.join(source_queries, query)) do |line|
          if match = line.match(/^;\s*inherits:\s*\(?([A-Za-z0-9_,() ]+)/)
            match[1].split(/[(),\s]+/).each do |dependency|
              next if dependency.empty? || dependency == name
              raise ArgumentError.new("#{name}: unknown query dependency #{dependency}") unless entries.has_key?(dependency)
              dependencies << dependency unless dependencies.includes?(dependency)
            end
          end
        end
      end

      basename = "libtree-sitter-#{name}.#{extension}"
      basename = "tree-sitter-#{name}.dll" if platform.starts_with?("win32-")
      library = File.join(libdir, basename)
      has_library = raw.has_key?("url") || raw["local"]?.try(&.as_bool) || false
      raise ArgumentError.new("#{name}: missing installed library #{library}") if has_library && !File.file?(library)
      stage = File.join(output, ".stage-#{name}")
      FileUtils.rm_rf(stage)
      FileUtils.mkdir_p(File.join(stage, "queries"))
      queries.each { |query| FileUtils.cp(File.join(source_queries, query), File.join(stage, "queries", query)) }
      libpath = nil
      if has_library
        FileUtils.cp(library, File.join(stage, basename))
        libpath = basename
      end
      FileUtils.mkdir_p(File.join(stage, "licenses"))
      FileUtils.cp(File.join(root, "LICENSE"), File.join(stage, "licenses", "treesitter-LICENSE"))
      FileUtils.cp(File.join(root, "languages", "LICENSE.md"), File.join(stage, "licenses", "queries-LICENSE.md"))
      if raw.has_key?("url")
        paths = capture("git", ["--git-dir=#{gitdir}", "ls-tree", "-r", "--name-only", revision]).lines
        location = raw["location"]?.try(&.as_s)
        candidates = paths.select do |path|
          base = File.basename(path)
          next false unless base.matches?(/(^|[-_])(LICENSE|LICENCE|COPYING|NOTICE)(\.|[-_]|$)/i)
          !path.includes?('/') || (location && path.starts_with?(location.rstrip('/') + "/"))
        end
        if license_path = candidates.min_by? { |path| {path.count('/'), path} }
          license = capture("git", ["--git-dir=#{gitdir}", "show", "#{revision}:#{license_path}"])
          File.write(File.join(stage, "licenses", "grammar-LICENSE"), license + "\n")
        else
          package_path = paths.find { |path| File.basename(path) == "package.json" && (!path.includes?('/') || (location && path.starts_with?(location.rstrip('/') + "/"))) }
          if package_path
            package = capture("git", ["--git-dir=#{gitdir}", "show", "#{revision}:#{package_path}"])
            File.write(File.join(stage, "licenses", "grammar-package.json"), package + "\n")
          end
          File.write(File.join(stage, "licenses", "grammar-NOTICE"), "Source: #{raw["url"]}\nRevision: #{revision}\nNo standalone license file was present at this revision; see the packaged metadata and source repository.\n")
        end
      end
      File.write(File.join(stage, "manifest.json"), {
        name: name, revision: revision, platform: platform, abi: abi, library: has_library,
      }.to_json + "\n")
      filename = "tree-sitter-#{name}-#{platform}.tar.gz"
      destination = File.join(output, filename)
      write_archive(destination, stage)
      FileUtils.rm_rf(stage)
      bytes = File.read(destination).to_slice
      url = "#{REPOSITORY}/releases/download/#{release}/#{filename}"
      artifact = Artifact.new(url, Digest::SHA256.hexdigest(bytes), bytes.size.to_i64, libpath, queries, source_digest(root, registry, name, platform))
      result[name] = Entry.new(revision, abi, dependencies.sort, {platform => artifact})
    end
    index = Index.new(1, compatibility(registry), release, result)
    # Each matrix job writes its own partial index; equal names would overwrite each other when merged.
    shard = Digest::SHA256.hexdigest(selected.sort.join("\n"))[0, 12]
    File.write(File.join(output, "grammar-packs-#{platform}-#{shard}.json"), index.to_pretty_json + "\n")
  end

  # Merges the partial indexes in *input*. A pack whose source digest and revision equal
  # those in the *previous* release index keeps that release's asset, and its archive
  # is deleted so the release does not upload it again.
  private def self.merge(input, output, release, previous)
    earlier = previous ? Index.from_json(File.read(previous)).grammars : {} of String => Entry
    grammars = {} of String => Entry
    Dir.glob(File.join(input, "**", "grammar-packs-*.json")).sort.each do |path|
      text = File.read(path)
      # A platform packed locally with nothing changed uploads an index without grammars.
      next if JSON.parse(text)["grammars"]?.try(&.as_h?.try(&.empty?))
      index = Index.from_json(text)
      raise ArgumentError.new("release mismatch in #{path}") unless index.release == release
      index.grammars.each do |name, entry|
        if current = grammars[name]?
          current.platforms.merge!(entry.platforms)
        else
          grammars[name] = Entry.new(entry.revision, entry.abi, entry.dependencies, entry.platforms)
        end
      end
    end
    # Grammars left out of the build matrix keep the previous release's packs.
    root = File.expand_path("..", __DIR__)
    registry = YAML.parse(File.read(File.join(root, "tools", "grammars.yml"))).as_h
    registry["grammars"].as_h.keys.map(&.as_s).each do |name|
      old = earlier[name]?
      next unless old
      PLATFORMS.each do |platform|
        target = platform[:target]
        next if grammars[name]?.try(&.platforms.has_key?(target))
        next unless prior = reusable(earlier, root, registry, name, target)
        if current = grammars[name]?
          current.platforms[target] = prior
        else
          grammars[name] = Entry.new(old.revision, old.abi, old.dependencies, {target => prior})
        end
      end
    end
    raise ArgumentError.new("no grammar indexes in #{input}") if grammars.empty?
    archives = Dir.glob(File.join(input, "**", "*.tar.gz")).index_by { |path| File.basename(path) }
    reused = 0
    grammars.each do |name, entry|
      old = earlier[name]?
      next unless old && old.revision == entry.revision
      entry.platforms.each do |target, artifact|
        prior = old.platforms[target]?
        next unless prior && artifact.source && prior.source == artifact.source
        entry.platforms[target] = prior
        archives[File.basename(artifact.url)]?.try { |path| File.delete(path) }
        reused += 1
      end
    end
    STDERR.puts "reused #{reused} grammar packs from the previous release" if previous
    File.write(output, Index.new(1, compatibility(registry), release, grammars).to_pretty_json + "\n")
  end

  private def self.servers(input, output, release)
    targets = {} of String => ServerArtifact
    Dir.glob(File.join(input, "**", "treesitter-lsp-#{release}-*")).sort.each do |path|
      basename = File.basename(path)
      next if basename.ends_with?(".json") || basename.ends_with?(".sha256") || basename.includes?(".tar.")
      target = basename["treesitter-lsp-#{release}-".size..]
      target = target[0...-4] if target.ends_with?(".exe")
      next unless target.matches?(/^(linux|darwin|win32)-(x64|arm64)$/)
      bytes = File.read(path).to_slice
      filename = File.basename(path)
      library_prefix = path.ends_with?(".exe") ? path[0...-4] : path
      libraries = (Dir.glob("#{library_prefix}-*.dylib") + Dir.glob("#{library_prefix}-*.dll") + Dir.glob("#{library_prefix}-*.so*")).sort.map do |library|
        contents = File.read(library).to_slice
        name = File.basename(library)[(File.basename(library_prefix).size + 1)..]
        RuntimeLibrary.new(name, "#{REPOSITORY}/releases/download/v#{release}/#{File.basename(library)}", Digest::SHA256.hexdigest(contents), contents.size.to_i64)
      end
      targets[target] = ServerArtifact.new("#{REPOSITORY}/releases/download/v#{release}/#{filename}", Digest::SHA256.hexdigest(bytes), bytes.size.to_i64, libraries)
    end
    raise ArgumentError.new("no server binaries in #{input}") if targets.empty?
    File.write(output, {schema: 1, version: release, targets: targets}.to_pretty_json + "\n")
  end

  # The server versions the packs work with, from the registry: *minimum* inclusive, *maximum* exclusive.
  private def self.compatibility(registry)
    servers = registry["servers"]
    Compatibility.new(servers["minimum"].as_s, servers["maximum"].as_s)
  end

  private def self.query_digest(directory)
    digest = Digest::SHA256.new
    Dir.glob(File.join(directory, "*.scm")).sort.each do |path|
      digest << File.basename(path) << "\0" << File.read(path) << "\0"
    end
    digest.hexfinal
  end

  # Writes ustar directly so GNU tar is not needed on release runners.
  private def self.write_archive(destination, stage)
    temporary = "#{destination}.tmp-#{Process.pid}"
    paths = Dir.glob(File.join(stage, "**", "*"), match: File::MatchOptions.glob_default | File::MatchOptions::DotFiles).select { |path| File.file?(path) }.sort_by do |path|
      Path[path].relative_to(stage).to_s
    end
    begin
      File.open(temporary, "w") do |file|
        Compress::Gzip::Writer.open(file) do |gzip|
          gzip.header.modification_time = Time.unix(0)
          paths.each { |path| write_tar_entry(gzip, path, Path[path].relative_to(stage).to_s.gsub('\\', '/')) }
          gzip.write(Bytes.new(1024))
        end
      end
      FileUtils.rm_f(destination)
      File.rename(temporary, destination)
    ensure
      FileUtils.rm_f(temporary)
    end
  end

  private def self.write_tar_entry(output, path, name)
    raise ArgumentError.new("archive path is too long: #{name}") if name.bytesize > 100
    size = File.size(path)
    header = Bytes.new(512)
    tar_string(header, 0, name)
    tar_octal(header, 100, 8, 0o644)
    tar_octal(header, 108, 8, 0)
    tar_octal(header, 116, 8, 0)
    tar_octal(header, 124, 12, size)
    tar_octal(header, 136, 12, 0)
    header[148, 8].fill(' '.ord.to_u8)
    header[156] = '0'.ord.to_u8
    tar_string(header, 257, "ustar")
    tar_string(header, 263, "00")
    checksum = header.sum(0_u32)
    tar_string(header, 148, checksum.to_s(8).rjust(6, '0'))
    header[154] = 0_u8
    header[155] = ' '.ord.to_u8
    output.write(header)
    File.open(path) { |input| IO.copy(input, output) }
    padding = (512 - size % 512) % 512
    output.write(Bytes.new(padding)) if padding > 0
  end

  private def self.tar_string(header, offset, value)
    value.to_slice.copy_to(header + offset)
  end

  private def self.tar_octal(header, offset, length, value)
    text = value.to_s(8).rjust(length - 1, '0')
    raise ArgumentError.new("tar value does not fit") if text.bytesize >= length
    tar_string(header, offset, text)
    header[offset + length - 1] = 0_u8
  end

  private def self.capture(command, args)
    output = IO::Memory.new
    error = IO::Memory.new
    status = Process.run(command, args, output: output, error: error)
    raise ArgumentError.new("#{command} #{args.join(' ')}: #{error}") unless status.success?
    output.to_s.strip
  end

  private def self.run(command, args)
    status = Process.run(command, args)
    raise ArgumentError.new("#{command} exited with #{status.exit_code}") unless status.success?
  end
end

if ARGV.first? == "grammar-matrix"
  shards = ARGV[1]?.try(&.to_i?) || 16
  previous = ARGV.index("--previous").try { |index| ARGV[index + 1]? }
  targets = ARGV.each_index.select { |index| ARGV[index] == "--platform" }.compact_map { |index| ARGV[index + 1]? }.to_a
  puts TreeSitterRelease.matrix(shards, previous, targets)
  exit
end

command = "grammar-packs"
input = "."
output = "."
version = TreeSitterRelease::VERSION
tag = nil.as(String?)
platform = {% if flag?(:darwin) %} "darwin" {% elsif flag?(:win32) %} "win32" {% else %} "linux" {% end %} + "-" + {% if flag?(:aarch64) %} "arm64" {% else %} "x64" {% end %}
names = [] of String
previous = nil.as(String?)
parser = OptionParser.new do |opts|
  opts.banner = "crystal run tools/release.cr -- [grammar-packs|merge-packs|server-index] [options]"
  opts.on("--input DIR", "Input directory") { |value| input = value }
  opts.on("--output PATH", "Output directory or JSON file") { |value| output = value }
  opts.on("--version VERSION", "Server version (server-index)") { |value| version = value }
  opts.on("--tag TAG", "Grammar release tag (grammar-packs, merge-packs)") { |value| tag = value }
  opts.on("--platform TARGET", "Grammar target") { |value| platform = value }
  opts.on("--grammar NAME", "Grammar to pack (repeatable)") { |value| names << value }
  opts.on("--previous PATH", "Previous release's grammar-packs.json, whose unchanged packs are reused") { |value| previous = value }
end
parser.parse(ARGV)
command = ARGV.shift if ARGV.first?.try(&.in?("grammar-packs", "merge-packs", "server-index"))
parser.parse(ARGV)
TreeSitterRelease.run(command, input, output, version, tag, platform, names, previous)
