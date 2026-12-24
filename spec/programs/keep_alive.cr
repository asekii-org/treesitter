# spec/programs/keep_alive.cr

# Counts walks and queries whose own tree is finalized while they run. Built with --release by keep_alive_spec.cr: only
# optimized code drops the last reference to the tree early.
require "../../src/fixture"

class TreeSitter::Tree
  MASK = 0x5a5a5a5a5a5a5a5a_u64
  # Masked, so the collector does not see it as a pointer.
  class_property watched = 0_u64
  class_property? lost = false

  def watch : Nil
    @@lost = false
    @@watched = @pointer.address ^ MASK
  end

  def finalize
    # Not deleted when lost, so the probe can go on.
    return @@lost = true if @@watched == @pointer.address ^ MASK
    LibTreeSitter.ts_tree_delete(@pointer)
  end
end

GRAMMAR = TreeSitter::Fixture.language("json")
TEXT    = "[1, [2, 3], {\"a\": 4}]"

@[NoInline]
def clear_stack
  room = uninitialized UInt8[65536]
  room.to_slice.fill(0)
  room[1]
end

@[NoInline]
def start : TreeSitter::Tree
  tree = TreeSitter::Parser.new(GRAMMAR).parse(TEXT)
  tree.watch
  tree
end

macro measure(name, &block)
  @[NoInline]
  def probe_{{name.id}} : Bool
    root = start.root
    clear_stack
    lost = false
    check = -> { 3.times { GC.collect }; lost ||= TreeSitter::Tree.lost? }
    {{block.body}}
    TreeSitter::Tree.watched = 0_u64
    lost
  end
end

measure(:descendants) { root.each_descendant { check.call } }
measure(:children) { root.each_child { check.call } }
measure(:query) { TreeSitter::Query.new(GRAMMAR, "(number) @n").each_match(root, TEXT) { check.call } }

{% for name in %w(descendants children query) %}
  lost = 0
  50.times { lost += 1 if probe_{{name.id}} }
  puts "{{name.id}}: own tree freed during the walk in #{lost} of 50"
{% end %}
TreeSitter::Fixture.clean
