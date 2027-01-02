# frozen_string_literal: true

# REXML's positions are in generated XML. Only point into the submitted text
# when its markup agrees with the reported mismatch.
class Transcribe::Lib::MarkupError
  Tag = Data.define(:name, :line, :column, :width)
  MISMATCH = /\AMissing end tag for '([\w.:-]+)' \(got '([\w.:-]+)'\)/
  TAG = %r{<(/?)([a-zA-Z][\w.:-]*)(?:\s[^<>]*)?/?>}

  attr_reader :tag

  def initialize(source, error)
    mismatch = MISMATCH.match(error.message)
    return unless mismatch && source.present?

    @expected, @actual = mismatch.captures
    locate(source)
  end

  def message
    return I18n.t('transcribe.markup_errors.generic') unless tag

    I18n.t("transcribe.markup_errors.#{@kind}", line: tag.line + 1, tag: tag.name, expected: @expected)
  end

  private

  def locate(source)
    # Generated cell boundaries can close before a later tag with the same name.
    return if %w[th td].include?(@actual)

    # Skip constructs where a '<' can be literal text inside another token.
    return if source.include?('<!') || source.include?('<?')

    stack = []
    line_start = 0
    # Like XmlSourceProcessor, only treat LF-separated blank lines as paragraphs.
    source.each_line do |line|
      break if stack.any? && line.match?(/\A\s*\n\z/)

      line.scan(TAG) do |closing, name|
        match = Regexp.last_match
        next if match[0].end_with?('/>')

        offset = line_start + match.begin(0)
        if closing.empty?
          stack << [name, offset, match[0]]
        elsif stack.last&.first == name
          stack.pop
        else
          return unless name == @actual

          if stack.empty? && %w[p th td].include?(@expected)
            mark(:unexpected, source, name, offset, match[0])
          elsif stack.last&.first == @expected
            mark(:mismatched, source, name, offset, match[0])
          end
          return
        end
      end
      line_start += line.length
    end

    mark(:unclosed, source, *stack.last) if stack.last&.first == @expected && @actual == 'p'
  end

  def mark(kind, source, name, offset, token)
    return if token.include?("\r")

    # CodeMirror treats lone CRs as line breaks and counts UTF-16 code units.
    prefix = source[0...offset].gsub(/\r\n?/, "\n")
    column = prefix.rpartition("\n").last.encode('UTF-16LE').bytesize / 2
    width = token.encode('UTF-16LE').bytesize / 2
    @tag = Tag.new(name, prefix.count("\n"), column, width)
    @kind = kind
  end
end
