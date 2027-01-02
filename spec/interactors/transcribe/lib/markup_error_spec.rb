# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Transcribe::Lib::MarkupError do
  def hint(source, expected: 'sup', actual: 'p')
    error = REXML::ParseException.new("Missing end tag for '#{expected}' (got '#{actual}')")
    described_class.new(source, error)
  end

  def hint_from_source(source)
    processor = Object.new.extend(XmlSourceProcessor)
    xml = processor.process_line_breaks(processor.process_linewise_markup(source))
    REXML::Document.new(xml)
    raise 'Expected invalid XML'
  rescue REXML::ParseException => e
    described_class.new(source, e)
  end

  it 'finds the unmatched opening tag in the source using CodeMirror offsets' do
    result = hint("<sup>1</sup>\r\n😀<lb/>x<sup>2")
    expect(result.tag.to_h).to eq(name: 'sup', line: 1, column: 8, width: 5)
    expect(result.message).to include('Line 2', '</sup>')
  end

  it 'flags an opening tag that crosses a paragraph boundary' do
    result = hint("<unclear>first\n\nlast</unclear>", expected: 'unclear')
    expect(result.tag.line).to eq(0)
    expect(result.message).to include('</unclear>')
  end

  it 'treats lone carriage returns as editor lines without creating a paragraph' do
    result = hint_from_source("<sup>first\r\rclosed</sup>\r<sup>last")
    expect(result.tag.to_h).to eq(name: 'sup', line: 3, column: 0, width: 5)
    expect(result.message).to include('Line 4', '</sup>')
  end

  it 'does not highlight a later opening tag when the first one crosses header cells' do
    result = hint_from_source('<sup>one | two</sup><sup>three')
    expect(result.tag).to be_nil
    expect(result.message).to eq(I18n.t('transcribe.markup_errors.generic'))
  end

  it 'does not highlight a later row when the same tag is unclosed in two rows' do
    result = hint_from_source("Name | Cost\nFirst | <sup>one\nSecond | <sup>two")
    expect(result.tag).to be_nil
    expect(result.message).to eq(I18n.t('transcribe.markup_errors.generic'))
  end

  it 'does not suggest adding table cells to close a generated header' do
    result = hint('Title | Cost</fig>', expected: 'th', actual: 'fig')
    expect(result.message).to include('Line 1', '</fig>')
    expect(result.message).not_to include('</th>')
  end

  it 'does not guess when source and generated markup disagree' do
    result = hint('<add>text</add>')
    expect(result.tag).to be_nil
    expect(result.message).to eq(I18n.t('transcribe.markup_errors.generic'))
  end

  it 'does not display raw parser output for other XML errors' do
    result = described_class.new('<sup', REXML::ParseException.new('private parser context'))
    expect(result.tag).to be_nil
    expect(result.message).not_to include('private parser context')
  end
end
