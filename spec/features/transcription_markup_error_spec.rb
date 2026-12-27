# frozen_string_literal: true

require 'spec_helper'

describe 'Transcription markup errors', js: true do
  let(:owner) { create(:unique_user, :owner) }
  let(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let(:work) { create(:work, collection: collection, owner: owner) }
  let(:sheet) { create(:page, work: work) }

  after do
    collection.destroy!
    owner.destroy!
  end

  it 'highlights the unclosed tag after preview and clears the marker on edit' do
    login_as(owner, scope: :user)
    visit collection_transcribe_page_path(owner, collection, work, sheet)
    expect(page).to have_css('.CodeMirror')
    page.execute_script("myCodeMirror.setValue('Notice\\nOn the 21<sup>st day')")
    find('button[name="preview"]').click

    expect(page).to have_css('.flash-error', text: 'Line 2')
    expect(page).to have_css('.markup-error')
    expect(page.all('.markup-error').map(&:text).join).to eq('<sup>')
    page.execute_script("myCodeMirror.replaceRange('</sup>', {line: 1, ch: 16})")
    expect(page).to have_no_css('.markup-error')
  end
end
