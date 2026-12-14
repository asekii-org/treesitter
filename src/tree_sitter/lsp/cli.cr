# src/tree_sitter/lsp/cli.cr

require "option_parser"
require "../../lsp"

if directory = ENV["TREESITTER_LSP_LIBDIR"]?
  TreeSitter::Language.directories.unshift(directory) unless TreeSitter::Language.directories.includes?(directory)
end
if directory = ENV["TREESITTER_LSP_QUERYDIR"]?
  TreeSitter::Queries.directories.unshift(directory) unless TreeSitter::Queries.directories.includes?(directory)
end

if ARGV.first? == "grammar"
  exit TreeSitter::LSP::GrammarCommand.run(ARGV[1..])
end

directories = [] of String
OptionParser.parse do |parser|
  parser.banner = "Usage: treesitter-lsp [--stdio] [--queries DIR]...\n       treesitter-lsp grammar list|install|update [OPTIONS] [NAME...]"
  parser.on("--stdio", "Use standard input and output (the default)") { }
  parser.on("-q DIR", "--queries DIR", "Search DIR for query files first (repeatable)") do |directory|
    directories << Path[directory].expand(home: true).to_s
  end
  parser.on("-v", "--version", "Print version and compatibility diagnostics") do
    puts "treesitter-lsp #{TreeSitter::LSP::VERSION}"
    puts "grammar ABI: #{TreeSitter::Language::MIN_ABI}..#{TreeSitter::Language::MAX_ABI}"
    puts "grammar pack schema: #{TreeSitter::LSP::GrammarPacks::SCHEMA} (#{TreeSitter::LSP::GrammarPacks::COMPATIBILITY})"
    exit
  end
  parser.on("-h", "--help", "Print this help") do
    puts parser
    exit
  end
  parser.invalid_option do |option|
    STDERR.puts "treesitter-lsp: unknown option #{option}"
    STDERR.puts parser
    exit 2
  end
end

STDOUT.sync = false
exit TreeSitter::LSP::Server.new(STDIN, STDOUT, directories).run
