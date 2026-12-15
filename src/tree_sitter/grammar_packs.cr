# src/tree_sitter/grammar_packs.cr

require "compress/gzip"
require "digest/sha256"
require "file_utils"
require "http/client"
require "json"
require "semantic_version"
require "uri"

module TreeSitter
  # Installs prebuilt grammars and their queries from the grammar packs of a treesitter release: each pack is
  # verified by size and SHA-256, brings its dependencies and replaces the installed files atomically.
  #
  # ```
  # require "treesitter/grammar_packs"
  #
  # installer = TreeSitter::GrammarPacks::Installer.new
  # installer.install(["json"]).each { |status| puts "#{status.name}: #{status.status}" }
  # TreeSitter::Language.load("json")
  # ```
  module GrammarPacks
    # Raised when a release index or a pack cannot be read, does not match this version or platform, or fails
    # verification.
    class Error < TreeSitter::Error
    end

    # The state of a grammar in `Status#status`.
    enum State
      # Installed by an installer; with `Installer#list(available: true)`, current or update are reported instead.
      Installed
      # Recorded by an installer but its library or queries are missing.
      Broken
      # A grammar library not installed by an installer.
      Unmanaged
      # In the release index for this platform, not installed.
      Available
      # Installed at the revision of the release index.
      Current
      # Installed at another revision than the release index.
      Update
      # In the release index, without a pack for this platform.
      Unavailable
    end

    # :nodoc:
    SCHEMA = 1
    # :nodoc:
    COMPATIBILITY = begin
      parts = TreeSitter::VERSION.split('.')
      ">=#{parts[0]}.#{parts[1]}.0 <#{parts[0]}.#{parts[1].to_i + 1}.0"
    end
    # :nodoc:
    DEFAULT_INDEX = "https://github.com/asekii-org/treesitter/releases/download/v#{TreeSitter::VERSION}/grammar-packs.json"

    # :nodoc:
    class Compatibility
      include JSON::Serializable
      property minimum : String
      property maximum : String
    end

    # :nodoc:
    class Artifact
      include JSON::Serializable
      property url : String
      property sha256 : String
      property size : Int64
      property lib : String?
      property queries : Array(String) = [] of String
    end

    # :nodoc:
    class Entry
      include JSON::Serializable
      property revision : String
      property abi : Int32
      property dependencies : Array(String) = [] of String
      property platforms : Hash(String, Artifact) = Hash(String, Artifact).new
    end

    # :nodoc:
    class Index
      include JSON::Serializable
      property schema : Int32
      property server : Compatibility
      property grammars : Hash(String, Entry)

      def validate! : Nil
        raise Error.new("unsupported grammar index schema #{schema}; expected #{SCHEMA}") unless schema == SCHEMA
        version = SemanticVersion.parse(TreeSitter::VERSION)
        minimum = SemanticVersion.parse(server.minimum)
        maximum = SemanticVersion.parse(server.maximum)
        unless minimum <= version < maximum
          raise Error.new("grammar index supports servers #{COMPATIBILITY}; this is #{TreeSitter::VERSION}")
        end
      end
    end

    # What an installer recorded about an installed grammar.
    private class Receipt
      include JSON::Serializable
      property name : String
      property revision : String
      property platform : String
      property sha256 : String
      property library : Bool = true

      def initialize(@name, @revision, @platform, @sha256, @library = true)
      end
    end

    # A grammar with its state, installed revision, release index revision, platform and dependencies.
    class Status
      include JSON::Serializable
      getter name : String
      getter status : State
      # The installed revision.
      getter installed : String?
      # The revision in the release index.
      getter revision : String?
      getter platform : String?
      getter dependencies : Array(String)

      # :nodoc:
      def initialize(@name, @status, @installed = nil, @revision = nil, @platform = nil, @dependencies = [] of String)
      end
    end

    # Returns the platform name of the packs this build installs: `linux-x64`, `linux-arm64`, `darwin-arm64`, ...
    def self.platform : String
      os = {% if flag?(:darwin) %}
             "darwin"
           {% elsif flag?(:win32) %}
             "win32"
           {% else %}
             "linux"
           {% end %}
      arch = {% if flag?(:aarch64) %}
               "arm64"
             {% elsif flag?(:x86_64) %}
               "x64"
             {% else %}
               raise Error.new("unsupported processor architecture")
             {% end %}
      "#{os}-#{arch}"
    end

    # Returns the URL of the release index: `TREESITTER_LSP_GRAMMAR_INDEX`, else the index of this version's release.
    def self.default_index : String
      ENV["TREESITTER_LSP_GRAMMAR_INDEX"]? || DEFAULT_INDEX
    end

    # Lists, installs and updates the grammar packs of one release index.
    class Installer
      getter platform : String

      # Creates an installer reading *index_url* (a URL, `file://` URL or path) that installs libraries into
      # *library_directory*, queries into *query_directory* and its records into *state_directory*. The
      # directories default to `TREESITTER_LSP_LIBDIR`, `TREESITTER_LSP_QUERYDIR` and `TREESITTER_LSP_STATEDIR`,
      # else the first `Language.directories`, the first `Queries.directories` and
      # `$XDG_STATE_HOME/treesitter-lsp/grammars`.
      def initialize(@index_url : String = GrammarPacks.default_index,
                     @library_directory : String = ENV["TREESITTER_LSP_LIBDIR"]? || Language.directories.first,
                     @query_directory : String = ENV["TREESITTER_LSP_QUERYDIR"]? || Queries.directories.first,
                     @state_directory : String = ENV["TREESITTER_LSP_STATEDIR"]? || File.join(state_home, "treesitter-lsp", "grammars"),
                     @platform : String = GrammarPacks.platform)
      end

      # :nodoc:
      def index : Index
        parsed = Index.from_json(String.new(fetch(@index_url)))
        parsed.validate!
        parsed
      end

      # Returns the installed grammars: those an installer recorded, then unmanaged grammar libraries.
      def installed : Array(Status)
        states = Dir.glob(File.join(@state_directory, "*.json")).sort.compact_map do |path|
          Receipt.from_json(File.read(path)) rescue nil
        end
        names = states.map(&.name)
        Dir.glob(File.join(@library_directory, "*tree-sitter-*")).each do |path|
          basename = File.basename(path)
          name = basename.sub(/^libtree-sitter-/, "").sub(/^tree-sitter-/, "").sub(/\.(so|dylib|dll)$/, "")
          next if name == basename
          names << name unless states.any? { |state| state.name == name }
        end
        states.map do |state|
          present = (!state.library || File.file?(library_path(state.name))) && Dir.exists?(query_path(state.name))
          status = present ? State::Installed : State::Broken
          Status.new(state.name, status, state.revision, platform: state.platform)
        end + (names - states.map(&.name)).sort.map { |name| Status.new(name, :unmanaged) }
      end

      # Returns the installed grammars, or with *available* every grammar of the release index compared with the
      # installed ones.
      def list(available : Bool = false) : Array(Status)
        return installed unless available
        remote = index
        local = installed.to_h { |status| {status.name, status} }
        remote.grammars.keys.sort.map do |name|
          entry = remote.grammars[name]
          current = local[name]?
          status = if artifact = entry.platforms[@platform]?
                     if current.nil?
                       State::Available
                     elsif current.status.broken?
                       State::Broken
                     elsif current.installed == entry.revision
                       State::Current
                     else
                       State::Update
                     end
                   else
                     current ? State::Installed : State::Unavailable
                   end
          Status.new(name, status, current.try(&.installed), entry.revision,
            artifact.try { @platform }, entry.dependencies)
        end
      end

      # Installs the grammars *names* and their dependencies, also those already current with *force*; returns
      # their statuses.
      def install(names : Array(String), force : Bool = false) : Array(Status)
        remote = index
        done = Set(String).new
        names.each { |name| install_one(name, remote, force, done) }
        list(true).select { |status| names.includes?(status.name) }
      end

      # Installs every grammar the release provides for this platform, continuing past failures; yields each
      # failing grammar's name and error.
      def install_all(force : Bool = false, & : String, Error | IO::Error ->) : Array(Status)
        remote = index
        names = remote.grammars.compact_map { |name, entry| name if entry.platforms.has_key?(@platform) }.sort
        done = Set(String).new
        names.each do |name|
          install_one(name, remote, force, done)
        rescue ex : Error | IO::Error
          yield name, ex
        end
        list(true).select { |status| names.includes?(status.name) }
      end

      # :ditto:
      #
      # Raises `Error` naming the failed grammars after installing the others.
      def install_all(force : Bool = false) : Array(Status)
        failed = [] of String
        statuses = install_all(force) { |name, _| failed << name }
        raise Error.new("cannot install grammars #{failed.join(", ")}") unless failed.empty?
        statuses
      end

      # Updates the grammars *names*, or every installed one, to the release index revisions.
      def update(names : Array(String) = [] of String) : Array(Status)
        remote = index
        selected = names.empty? ? installed.select(&.status.in?(State::Installed, State::Broken)).map(&.name) : names
        selected.each do |name|
          raise Error.new("unknown installed grammar #{name}") unless installed.any? { |status| status.name == name }
        end
        done = Set(String).new
        selected.each { |name| install_one(name, remote, false, done) }
        list(true).select { |status| selected.includes?(status.name) }
      end

      private def install_one(name : String, remote : Index, force : Bool, done : Set(String)) : Nil
        return if done.includes?(name)
        validate_name(name)
        entry = remote.grammars[name]? || raise Error.new("grammar #{name} is not in the release index")
        entry.dependencies.each { |dependency| install_one(dependency, remote, false, done) }
        current = installed.find { |status| status.name == name }
        if !force && current && current.installed == entry.revision && current.status != State::Broken
          done << name
          return
        end
        artifact = entry.platforms[@platform]? ||
                   raise Error.new("grammar #{name} has no #{@platform} pack; install from source with tools/grammars.sh")
        unless Language::MIN_ABI <= entry.abi <= Language::MAX_ABI
          raise Error.new("grammar #{name} uses ABI #{entry.abi}; supported: #{Language::MIN_ABI}..#{Language::MAX_ABI}")
        end
        bytes = fetch(resolve(artifact.url))
        if bytes.size != artifact.size
          raise Error.new("grammar #{name} pack has #{bytes.size} bytes; expected #{artifact.size}")
        end
        digest = Digest::SHA256.hexdigest(bytes)
        unless digest == artifact.sha256.downcase
          raise Error.new("grammar #{name} pack checksum mismatch; expected #{artifact.sha256}")
        end
        unpack(name, entry, artifact, bytes)
        done << name
      end

      private def unpack(name : String, entry : Entry, artifact : Artifact, bytes : Bytes) : Nil
        staging = File.join(@state_directory, ".#{name}-#{Process.pid}-#{Random.rand(1_000_000)}")
        backup = "#{staging}-backup"
        FileUtils.rm_rf(staging)
        FileUtils.rm_rf(backup)
        Dir.mkdir_p(staging)
        begin
          extract(bytes, staging)
          manifest = JSON.parse(File.read(File.join(staging, "manifest.json")))
          unless manifest["name"]? == name && manifest["revision"]? == entry.revision &&
                 manifest["platform"]? == @platform && manifest["abi"]? == entry.abi
            raise Error.new("grammar #{name} pack manifest does not match the release index")
          end
          has_library = !artifact.lib.nil?
          library = File.join(staging, library_filename(name))
          raise Error.new("grammar #{name} pack has no library") if has_library && !File.file?(library)
          queries = File.join(staging, "queries")
          unless Dir.exists?(queries)
            # tar keeps no empty directory: a grammar without queries ships none
            raise Error.new("grammar #{name} pack has no queries directory") unless artifact.queries.empty?
            Dir.mkdir(queries)
          end
          Dir.mkdir_p(@library_directory) if has_library
          Dir.mkdir_p(File.dirname(query_path(name)))
          Dir.mkdir_p(backup)
          installed_library = library_path(name)
          installed_queries = query_path(name)
          FileUtils.mv(installed_library, File.join(backup, library_filename(name))) if has_library && File.exists?(installed_library)
          FileUtils.mv(installed_queries, File.join(backup, "queries")) if Dir.exists?(installed_queries)
          begin
            FileUtils.mv(library, installed_library) if has_library
            FileUtils.mv(queries, installed_queries)
            state = Receipt.new(name, entry.revision, @platform, artifact.sha256, has_library)
            temporary_state = File.join(@state_directory, ".#{name}.json-#{Process.pid}")
            File.write(temporary_state, state.to_json)
            File.rename(temporary_state, state_path(name))
          rescue ex
            FileUtils.rm_rf(installed_library)
            FileUtils.rm_rf(installed_queries)
            FileUtils.mv(File.join(backup, library_filename(name)), installed_library) if has_library && File.exists?(File.join(backup, library_filename(name)))
            FileUtils.mv(File.join(backup, "queries"), installed_queries) if Dir.exists?(File.join(backup, "queries"))
            raise ex
          end
        ensure
          FileUtils.rm_rf(staging)
          FileUtils.rm_rf(backup)
        end
      end

      private def extract(bytes : Bytes, destination : String) : Nil
        input = IO::Memory.new(bytes)
        Compress::Gzip::Reader.open(input) do |gzip|
          loop do
            header = Bytes.new(512)
            read_exact(gzip, header)
            break if header.all?(&.zero?)
            name = tar_string(header[0, 100])
            prefix = tar_string(header[345, 155])
            name = "#{prefix}/#{name}" unless prefix.empty?
            size = tar_number(header[124, 12])
            type = header[156]
            validate_archive_path(name)
            path = File.join(destination, name)
            case type
            when 0, '0'.ord.to_u8
              Dir.mkdir_p(File.dirname(path))
              File.open(path, "wb") { |file| IO.copy(gzip, file, size) }
            when '5'.ord.to_u8
              Dir.mkdir_p(path)
            else
              raise Error.new("unsupported entry #{name} in grammar pack")
            end
            padding = (512 - size % 512) % 512
            read_exact(gzip, Bytes.new(padding)) if padding > 0
          end
        end
      rescue ex : Compress::Gzip::Error
        raise Error.new("invalid grammar pack: #{ex.message}")
      end

      private def validate_archive_path(name : String) : Nil
        parts = name.split('/')
        valid = !name.empty? && !name.starts_with?('/') && !name.includes?('\\') && !name.includes?('\0') &&
                parts.none?(&.empty?) && parts.none?(&.in?(".", ".."))
        valid = valid && (name == "manifest.json" || name == library_filename_for_archive(name) ||
                          name.starts_with?("queries/") && name.ends_with?(".scm") && parts.size == 2 ||
                          name.starts_with?("licenses/") && parts.size == 2)
        raise Error.new("unsafe or unexpected path #{name.inspect} in grammar pack") unless valid
      end

      private def read_exact(io : IO, bytes : Bytes) : Nil
        offset = 0
        while offset < bytes.size
          count = io.read(bytes[offset, bytes.size - offset])
          raise Error.new("truncated grammar pack") if count == 0
          offset += count
        end
      end

      private def tar_string(bytes : Bytes) : String
        length = bytes.index(0) || bytes.size
        String.new(bytes[0, length]).strip
      end

      private def tar_number(bytes : Bytes) : Int64
        text = tar_string(bytes)
        text.empty? ? 0_i64 : text.to_i64(8)
      rescue ArgumentError
        raise Error.new("invalid tar size in grammar pack")
      end

      private def resolve(url : String) : String
        return url if url.includes?("://") || url.starts_with?('/')
        base = @index_url.ends_with?('/') ? @index_url : File.dirname(@index_url) + "/"
        base + url
      end

      private def fetch(url : String, redirects : Int32 = 0) : Bytes
        if url.starts_with?("file://")
          return File.read(URI.parse(url).path).to_slice
        elsif !url.includes?("://")
          return File.read(url).to_slice
        end
        uri = URI.parse(url)
        unless uri.scheme == "https" || uri.scheme == "http" && uri.host.in?("localhost", "127.0.0.1", "::1")
          raise Error.new("grammar downloads require HTTPS: #{url}")
        end
        response = uri.scheme == "https" ? HTTP::Client.get(uri, tls: tls_context) : HTTP::Client.get(uri)
        if response.status.redirection?
          raise Error.new("too many redirects downloading #{url}") if redirects >= 5
          location = response.headers["Location"]? || raise Error.new("download redirect has no location")
          return fetch(URI.parse(url).resolve(location).to_s, redirects + 1)
        end
        raise Error.new("download failed (#{response.status_code}) for #{url}") unless response.success?
        response.body.to_slice
      rescue ex : IO::Error | Socket::Error | OpenSSL::Error
        raise Error.new("cannot download #{url}: #{ex.message}")
      end

      # Release binaries bundle an OpenSSL whose built-in certificate paths
      # are those of the build system, so look for the host's bundle unless
      # SSL_CERT_FILE or SSL_CERT_DIR is set.
      private CA_FILES = {
        "/etc/ssl/certs/ca-certificates.crt",                # Debian, Ubuntu, Arch, Gentoo
        "/etc/pki/tls/certs/ca-bundle.crt",                  # Fedora, RHEL
        "/etc/ssl/ca-bundle.pem",                            # openSUSE
        "/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem", # CentOS
        "/etc/ssl/cert.pem",                                 # Alpine, macOS
      }

      private def tls_context : OpenSSL::SSL::Context::Client
        context = OpenSSL::SSL::Context::Client.new
        unless ENV["SSL_CERT_FILE"]? || ENV["SSL_CERT_DIR"]?
          if file = CA_FILES.find { |path| File.file?(path) }
            context.ca_certificates = file
          end
        end
        context
      end

      private def validate_name(name : String) : Nil
        raise Error.new("invalid grammar name #{name.inspect}") unless name.matches?(/\A[A-Za-z0-9_-]+\z/)
      end

      private def library_filename(name : String) : String
        {% if flag?(:win32) %}
          "tree-sitter-#{name}.dll"
        {% elsif flag?(:darwin) %}
          "libtree-sitter-#{name}.dylib"
        {% else %}
          "libtree-sitter-#{name}.so"
        {% end %}
      end

      private def library_filename_for_archive(path : String) : String
        path == File.basename(path) && path.matches?(/^(lib)?tree-sitter-[A-Za-z0-9_-]+\.(so|dylib|dll)$/) ? path : ""
      end

      private def library_path(name : String) : String
        File.join(@library_directory, library_filename(name))
      end

      private def query_path(name : String) : String
        File.join(@query_directory, name)
      end

      private def state_path(name : String) : String
        File.join(@state_directory, "#{name}.json")
      end

      private def state_home : String
        ENV["XDG_STATE_HOME"]? || File.join(Path.home.to_s, ".local", "state")
      end
    end
  end
end
