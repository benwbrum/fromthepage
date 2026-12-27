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
    # Skip constructs where a '<' can be literal text inside another token.
    return if source.include?('<!') || source.include?('<?')

    stack = []
    source.gsub(/\r\n?/, "\n").each_line.with_index do |line, index|
      break if line.blank? && stack.any?

      line.scan(TAG) do |closing, name|
        match = Regexp.last_match
        next if match[0].end_with?('/>')

        if closing.empty?
          stack << [name, index, line, match]
        elsif stack.last&.first == name
          stack.pop
        else
          return unless name == @actual

          if stack.empty? && %w[p th td].include?(@expected)
            mark(:unexpected, name, index, line, match)
          elsif stack.last&.first == @expected
            mark(:mismatched, name, index, line, match)
          end
          return
        end
      end
    end

    mark(:unclosed, *stack.last) if stack.last&.first == @expected && %w[p th td].include?(@actual)
  end

  def mark(kind, name, index, line, match)
    # CodeMirror counts UTF-16 code units, including surrogate pairs.
    column = line[0...match.begin(0)].encode('UTF-16LE').bytesize / 2
    width = match[0].encode('UTF-16LE').bytesize / 2
    @tag = Tag.new(name, index, column, width)
    @kind = kind
  end
end
