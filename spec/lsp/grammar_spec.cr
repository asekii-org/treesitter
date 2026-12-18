# spec/lsp/grammar_spec.cr

require "./spec_helper"

describe TreeSitter::LSP::Languages do
  it "prefers path detection for the generic shellscript language id" do
    languages = TreeSitter::LSP::Languages.new { |_message| nil }
    languages.names_for_document("shellscript", "/home/user/.config/fish/config.fish", "").should eq(["fish", "bash"])
  end

  it "keeps an explicit fish language id first" do
    languages = TreeSitter::LSP::Languages.new { |_message| nil }
    languages.names_for_document("fish", "/home/user/.config/fish/config.fish", "").should eq(["fish"])
  end

  it "falls back to bash for shellscript without a detected path" do
    languages = TreeSitter::LSP::Languages.new { |_message| nil }
    languages.names_for_document("shellscript", "untitled:Untitled-1", "").should eq(["bash"])
  end

  it "keeps language id priority for non-shell documents" do
    languages = TreeSitter::LSP::Languages.new { |_message| nil }
    languages.names_for_document("cpp", "/home/user/include/header.h", "").should eq(["cpp", "c"])
  end
end
