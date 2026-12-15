# src/tree_sitter/ide/diagnostics.cr

module TreeSitter
  # A problem found in a syntax tree: the bytes it spans, how severe it is and what it says.
  record Diagnostic, range : Range(Int32, Int32), severity : Diagnostic::Severity, message : String do
    # How severe a `Diagnostic` is; the values are LSP's `DiagnosticSeverity`.
    enum Severity
      Error       = 1
      Warning     = 2
      Information = 3
      Hint        = 4
    end
  end

  # Syntax errors and the problems a diagnostics query (`diagnostics.scm`) captures.
  #
  # Diagnostics query patterns capture the node to report as `@diagnostic.error`, `@diagnostic.warning`,
  # `@diagnostic.information`, `@diagnostic.hint` or `@diagnostic` (a warning), with the message as the pattern's
  # `message` property: `(#set! message "unused variable")`. Without one the message is the node's type.
  #
  # ```
  # TreeSitter::Diagnostics.collect(tree.root, text, query).each do |diagnostic|
  #   puts "#{diagnostic.severity}: #{diagnostic.message} at byte #{diagnostic.range.begin}"
  # end
  # ```
  module Diagnostics
    # The most diagnostics `.collect` returns by default.
    LIMIT = 100

    private CAPTURES = {
      "diagnostic.error"       => Diagnostic::Severity::Error,
      "diagnostic.warning"     => Diagnostic::Severity::Warning,
      "diagnostic.information" => Diagnostic::Severity::Information,
      "diagnostic.hint"        => Diagnostic::Severity::Hint,
      "diagnostic"             => Diagnostic::Severity::Warning,
    }

    # Returns the diagnostics under *root*, at most *limit*: with *syntax_errors* (`nil` for none) one of that
    # severity per missing node and per innermost `ERROR` node, then one per node *query* captures.
    def self.collect(root : Node, source : String, query : Query? = nil, *,
                     syntax_errors : Diagnostic::Severity? = :error, limit : Int32 = LIMIT) : Array(Diagnostic)
      found = [] of Diagnostic
      if syntax_errors && root.has_error?
        stack = [root]
        while (node = stack.pop?) && found.size < limit
          if node.missing?
            found << Diagnostic.new(node.range, syntax_errors, "missing #{node.type}")
          elsif node.error? && !inner_error?(node)
            found << Diagnostic.new(node.range, syntax_errors, error_message(source, node))
          elsif node.has_error?
            (node.child_count - 1).downto(0) { |index| node.child(index).try { |child| stack << child } }
          end
        end
      end
      return found unless query
      query.each_capture(root, source) do |capture|
        break if found.size >= limit
        severity = CAPTURES[capture.name]? || next
        node = capture.node
        message = query.properties(capture.pattern, capture.name)["message"]? || node.type
        found << Diagnostic.new(node.range, severity, message)
      end
      found
    end

    # An `ERROR` node recovered around a whole region (braces split across preprocessor branches) is reported by
    # the errors inside it instead.
    private def self.inner_error?(node : Node) : Bool
      node.child_count.times { |index| return true if node.child(index).try(&.has_error?) }
      false
    end

    private def self.error_message(source : String, node : Node) : String
      text = source.byte_slice(node.start_byte, Math.min(node.end_byte - node.start_byte, 40))
      text = text.lines.first? || ""
      text.empty? ? "syntax error" : "syntax error: unexpected #{text.strip.inspect}"
    end
  end
end
