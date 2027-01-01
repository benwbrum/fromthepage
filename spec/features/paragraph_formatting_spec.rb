# frozen_string_literal: true

require 'spec_helper'

describe 'Formatting a selection across paragraphs', js: true do
  let(:owner) { create(:unique_user, :owner) }
  let(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let(:work) { create(:work, collection: collection, owner: owner) }
  let(:sheet) { create(:page, work: work) }

  before do
    collection.editor_buttons.create!(key: EditorButton::Keys::STRIKE, prefer_html: true)
    collection.editor_buttons.create!(key: EditorButton::Keys::UNDERLINE, prefer_html: false)
    login_as(owner, scope: :user)
    visit collection_transcribe_page_path(owner, collection, work, sheet)
  end

  after do
    collection.destroy!
    owner.destroy!
  end

  def format_selection(key, source)
    button = find(".editor-buttons-#{key}")
    page.execute_script('myCodeMirror.setValue(arguments[0]); myCodeMirror.execCommand("selectAll");', source)
    button.click
    page.evaluate_script('myCodeMirror.getValue()')
  end

  it 'closes strikethrough at blank lines while retaining ordinary line breaks' do
    formatted = format_selection('strike', "First\nline\n\nSecond\n\n\nThird")

    expect(formatted).to eq("<strike>First\nline</strike>\n\n<strike>Second</strike>\n\n\n<strike>Third</strike>")
    sheet.update!(source_text: formatted)
    expect(REXML::Document.new(sheet.xml_text).get_elements('//p/strike').size).to eq(3)
  end

  it 'preserves blank lines around and between TEI-formatted paragraphs' do
    formatted = format_selection('u', "\n\nOne\n \nTwo\n\n")

    expect(formatted).to eq(%(\n\n<hi rend="underline">One</hi>\n \n<hi rend="underline">Two</hi>\n\n))
  end
end
