# src/tree_sitter/lsp/grammar_command.cr

module TreeSitter::LSP
  # :nodoc:
  module GrammarCommand
    def self.run(arguments : Array(String), output : IO = STDOUT, error : IO = STDERR) : Int32
      args = arguments.dup
      action = args.shift? || "list"
      available = false
      json = false
      force = false
      all = false
      help = action.in?("-h", "--help")
      index_url = TreeSitter::GrammarPacks.default_index
      parser = OptionParser.new do |options|
        options.banner = <<-USAGE
          Usage: treesitter-lsp grammar COMMAND [OPTIONS] [NAME...]

          Commands:
            list      List installed grammars; --available includes the release index
            install   Install NAME grammars and their dependencies, or --all
            update    Update all installed grammars, or only NAME grammars

          Options:
          USAGE
        options.on("--available", "Include grammars available in the release index") { available = true }
        options.on("--json", "Write machine-readable JSON") { json = true }
        options.on("--all", "Install every grammar the release provides for this platform") { all = true }
        options.on("-f", "--force", "Reinstall even when the revision is current") { force = true }
        options.on("--index URL", "Read a different grammar release index") { |url| index_url = url }
        options.on("-h", "--help", "Show this help") { help = true }
      end
      parser.parse(args)
      if help
        output.puts parser
        return 0
      end
      installer = TreeSitter::GrammarPacks::Installer.new(index_url)
      case action
      when "list"
        raise ArgumentError.new("grammar list takes no names") unless args.empty?
        raise ArgumentError.new("--force applies only to install") if force
        raise ArgumentError.new("--all applies only to install") if all
        statuses = installer.list(available)
      when "install"
        raise ArgumentError.new("--available applies only to list") if available
        raise ArgumentError.new("grammar install takes NAME grammars or --all, not both") if all && !args.empty?
        raise ArgumentError.new("grammar install needs at least one NAME, or --all") if args.empty? && !all
        if all
          failed = [] of String
          statuses = installer.install_all(force) do |name, ex|
            failed << name
            error.puts "treesitter-lsp: #{name}: #{ex.message}"
          end
        else
          statuses = installer.install(args, force)
        end
      when "update"
        raise ArgumentError.new("--available applies only to list") if available
        raise ArgumentError.new("--force applies only to install") if force
        raise ArgumentError.new("--all applies only to install") if all
        statuses = installer.update(args)
      else
        raise ArgumentError.new("unknown grammar command #{action.inspect}; expected list, install or update")
      end
      if json
        JSON.build(output) { |builder| statuses.to_json(builder) }
        output.puts
      else
        output.printf("%-24s %-12s %-12s %s\n", "NAME", "STATUS", "INSTALLED", "REGISTRY")
        statuses.each do |status|
          output.printf("%-24s %-12s %-12.12s %s\n", status.name, status.status.to_s.underscore,
            status.installed || "-", status.revision || "-")
        end
      end
      if failed && !failed.empty?
        error.puts "treesitter-lsp: #{failed.size} grammar(s) failed: #{failed.join(", ")}"
        return 1
      end
      0
    rescue ex : ArgumentError | Error | IO::Error
      error.puts "treesitter-lsp: #{ex.message}"
      1
    end
  end
end
