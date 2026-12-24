# spec/keep_alive_spec.cr

require "./spec_helper"

describe "TreeSitter.keep_alive" do
  it "keeps a tree alive while its nodes are walked or queried in optimized code" do
    program = File.tempname("treesitter-keep-alive")
    output = IO::Memory.new
    begin
      source = File.join(__DIR__, "programs", "keep_alive.cr")
      arguments = ["build", "--release", "--no-debug", source, "-o", program]
      status = Process.run(ENV["CRYSTAL"]? || "crystal", arguments, output: output, error: output)
      fail "build failed: #{output}" unless status.success?
      status = Process.run(program, output: output, error: output)
      fail "program failed: #{output}" unless status.success?
      output.to_s.lines.should eq(%w(descendants children query).map { |name|
        "#{name}: own tree freed during the walk in 0 of 50"
      })
    ensure
      File.delete?(program)
    end
  end
end
