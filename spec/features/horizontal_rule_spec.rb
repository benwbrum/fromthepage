# frozen_string_literal: true

require 'spec_helper'

describe 'Horizontal rule toolbar button', js: true do
  let(:owner) { create(:unique_user, :owner) }
  let(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let(:work) { create(:work, collection: collection, owner: owner) }
  let(:sheet) { create(:page, work: work) }

  after do
    collection.destroy!
    owner.destroy!
  end

  it 'inserts a rule at the cursor or before a selection without losing text or raising lint errors' do
    collection.editor_buttons.create!(key: EditorButton::Keys::FIG)
    login_as(owner, scope: :user)
    visit collection_transcribe_page_path(owner, collection, work, sheet)

    button = find('.editor-buttons-fig')
    page.execute_script("myCodeMirror.setValue('One two'); myCodeMirror.setCursor(0, 3);")
    button.click
    expect(page.evaluate_script('myCodeMirror.getValue()')).to eq('One<figure type="hr"/> two')

    page.execute_script('myCodeMirror.setSelection({line: 0, ch: 0}, {line: 0, ch: 3});')
    button.click
    expect(page.evaluate_script('myCodeMirror.getValue()')).to eq('<figure type="hr"/>One<figure type="hr"/> two')
    expect(page.evaluate_script('lintHTML(myCodeMirror.getValue())')).to be_empty
  end
end
