# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Markup errors in the editor' do
  let(:owner) { create(:unique_user, :owner) }
  let(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let(:work) { create(:work, collection: collection, owner: owner) }
  let(:sheet) { create(:page, work: work) }

  before { login_as owner }

  it 'points to the unclosed source tag and keeps the submitted transcription' do
    text = "Notice\nOn the 21<sup>st day"
    patch transcribe_save_transcription_path, params: {
      page_id: sheet.id, page: { source_text: text }, save_to_incomplete: 'Save'
    }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.at_css('.flash-error').text).to include('Line 2', '</sup>')
    expect(response.parsed_body.at_css('#page_source_text').text.delete_prefix("\n")).to eq(text)
    expect(sheet.reload.source_text).not_to eq(text)
  end

  it 'identifies a mismatched closing tag when previewing a translation' do
    text = '<add>new</del>'
    patch transcribe_save_translation_path, params: {
      page_id: sheet.id, page: { source_translation: text }, preview: 'Preview'
    }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.at_css('.flash-error').text).to include('Line 1', '</del>', '</add>')
    expect(response.parsed_body.at_css('#page_source_translation').text.delete_prefix("\n")).to eq(text)
  end
end
