# frozen_string_literal: true

require 'spec_helper'

# Describing the works a split created, one after another, from the split's queue (#6161)
describe 'describing split works', js: true do
  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: [], data_entry_type: 'text_and_metadata') }
  let!(:field) { create(:transcription_field, :as_metadata, :text_field, label: 'Date', collection: collection) }
  let!(:works) { %w[First Second].map { |title| create(:work_with_pages, collection: collection, owner: owner, owner_user_id: owner.id, title: title) } }
  let!(:run) { create(:segmentation_run, work: works[0], user: owner, status: :created, source_title: 'Box 4') }

  before do
    works.each { |work| run.segmentation_items.create!(page: work.pages.first, title: work.title, work: work) }
    create(:ai_work_metadata, work: works[0], status: :finished, metadata_json: { field.id.to_s => '1862 March 12' })
    login_as(owner, scope: :user)
  end

  it 'opens each work with its AI draft filled in and moves on when it is done' do
    visit split_metadata_collection_work_path(owner, collection, works[0], run_id: run.id)
    within('.split-metadata_table tbody tr', text: 'First') { click_link I18n.t('work.split_metadata.show.describe') }

    expect(page).to have_css('.split-metadata-banner', text: 'Box 4')
    expect(page).to have_field(with: '1862 March 12')
    click_button 'finish_button_top'

    expect(page).to have_current_path(describe_collection_work_path(owner, collection, works[1], split_run_id: run.id))
    expect(page).to have_css('.flash-notice', text: I18n.t('work.save_description.next_split_work', title: 'First'))
    expect(JSON.parse(works[0].reload.metadata_description).first['value']).to eq('1862 March 12')
    expect(works[0].description_status).to eq(Work::DescriptionStatus::DESCRIBED)
  end
end
