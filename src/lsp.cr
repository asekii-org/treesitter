# src/lsp.cr

require "json"
require "uri"
require "./treesitter"
require "./ide"
require "./tree_sitter/lsp/transport"
require "./tree_sitter/lsp/text"
require "./tree_sitter/lsp/grammar"
require "./tree_sitter/lsp/grammar_packs"
require "./tree_sitter/lsp/grammar_command"
require "./tree_sitter/lsp/document"
require "./tree_sitter/lsp/semantic_tokens"
require "./tree_sitter/lsp/features"
require "./tree_sitter/lsp/workspace"
require "./tree_sitter/lsp/server"

module TreeSitter
  # A language server for every Tree-sitter grammar: `Server` answers the Language Server Protocol over a pair of
  # IOs with what a grammar and its installed queries give.
  module LSP
    VERSION = {{ read_file("#{__DIR__}/../shard.yml").lines.find(&.starts_with?("version:")).split(":").last.strip }}
  end
end
