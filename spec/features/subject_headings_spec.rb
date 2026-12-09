require 'spec_helper'

describe 'Project owner subject heading configuration', js: true do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: [], data_entry_type: Collection::DataEntryType::TEXT_AND_METADATA) }
  let!(:field) { create(:transcription_field, :as_metadata, collection: collection, label: 'Topics', input_type: 'subject_headings', line_number: 1) }

  before do
    Current.user = owner
    login_as owner
    @original_queue_adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
  end

  after do
    ActiveJob::Base.queue_adapter = @original_queue_adapter
    collection.destroy!
    owner.destroy!
  end

  it 'opens configuration from the field editor and imports 3,000 headings through the modal' do
    visit collection_edit_metadata_fields_path(owner, collection)
    click_link 'Configure Subject Headings'
    expect(page).to have_button('Browse')
    file = Tempfile.new(['subjects', '.csv'])
    rows = ['Agriculture,https://id.loc.gov/authorities/subjects/sh85002415'] + 2999.times.map { |i| "Legacy topic #{i}," }
    file.write("heading,uri\n#{rows.join("\n")}\n")
    file.rewind
    within('.litebox-embed') do
      attach_file 'Subject Headings File', file.path, make_visible: true
      expect(find('.input-file input[type="text"]').value).to end_with(File.basename(file.path))
      fill_in 'Subject Assignment Guidelines (optional)', with: 'Use broad topics.'
      click_button 'Save Subject Headings'
    end
    expect(page).to have_current_path(collection_edit_metadata_fields_path(owner, collection))
    expect(page).not_to have_css('.litebox.visible')
    expect(page).to have_css('.flash-notice', text: 'Subject headings saved.')
    expect(page).to have_css('.subject-heading-count', text: '3000 headings configured')
    click_link 'Configure Subject Headings'
    expect(page).to have_content('3,000 rows · 3,000 unique headings')
    expect(field.reload.subject_heading_instructions).to eq('Use broad topics.')
    expect(field.subject_heading_inventory.subject_headings.find_by(heading: 'Agriculture').uri).to eq('https://id.loc.gov/authorities/subjects/sh85002415')
  end

  it 'shows invalid uploads using the standard modal validation styling' do
    visit collection_edit_metadata_fields_path(owner, collection)
    click_link 'Configure Subject Headings'
    file = Tempfile.new(['invalid-subjects', '.csv'])
    file.write("subject\nAgriculture\n")
    file.rewind
    within('.litebox-embed') do
      fill_in 'Subject Assignment Guidelines (optional)', with: 'Keep these guidelines.'
      attach_file 'Subject Headings File', file.path, make_visible: true
      click_button 'Save Subject Headings'
      error = find('.validation[role="alert"]')
      expect(error).to have_css('.validation_summary li', text: 'CSV requires a heading column.')
      expect(error.style('border-left-width')['border-left-width']).to eq('3px')
      expect(page).to have_field('Subject Assignment Guidelines (optional)', with: 'Keep these guidelines.')
      expect(page).to have_button('Save Subject Headings')
    end
    expect(field.reload.subject_heading_inventory).to be_nil
  ensure
    file&.close!
  end

  it 'validates a file in the background, then reviews it and switches between the modals' do
    import_headings(field, "heading\nSaved\n")
    visit collection_edit_metadata_fields_path(owner, collection)
    click_link 'Validate Subject Headings'
    file = Tempfile.new(['local', '.csv'])
    file.write("heading\nReplacement\nReplacement.\nDifferent\n")
    file.rewind
    within('.litebox-embed') do
      expect(page).to have_content('It does not save any headings to this field.')
      expect(page).to have_button('Start Validation', disabled: true)
      attach_file 'file', file.path, make_visible: true
      click_button 'Start Validation'
    end
    expect(page).to have_current_path(collection_edit_metadata_fields_path(owner, collection))
    expect(page).to have_css('.flash-info', text: "Validation started. Email will be sent to #{owner.email} when it is finished.")
    expect(page).to have_button(text: 'Validating… 0%', disabled: true)
    validation = field.reload.subject_heading_validation
    expect(validation).to have_attributes(status: 'queued', row_count: 3, total_count: 2)
    expect(field.subject_heading_inventory.subject_headings.pluck(:heading)).to eq(['Saved'])

    validation.update!(status: 'completed_with_issues', report_csv: SubjectHeadings::Report.generate([
      { 'heading' => 'Replacement', 'result' => 'exact_match' },
      { 'heading' => 'Different', 'result' => 'lookup_error' }
    ]))
    using_wait_time(10) do
      expect(page).to have_link(text: 'Review Validation')
    end
    expect(find('.subject-heading-badge').text).to eq('1')
    click_link(text: 'Review Validation')
    within('.litebox-embed') do
      expect(page).to have_content('2 headings were checked against Library of Congress authority records.')
      expect(page).to have_button('Retry Lookup Errors')
      within('ol') { click_link 'Configure Subject Headings' }
      expect(page).to have_css('h3', text: 'Configure Subject Headings')
      expect(page).to have_content('1 row · 1 unique heading')
      click_link 'Validate Subject Headings'
      expect(page).to have_css('h3', text: 'Validate Subject Headings')
      click_button 'Cancel'
    end
    expect(page).not_to have_css('.litebox.visible')
    expect(field.reload.subject_heading_inventory.subject_headings.pluck(:heading)).to eq(['Saved'])
  ensure
    file&.close!
  end

  it 'replaces validation progress with a failure link without reloading the page' do
    validation = validation_for(field, status: 'running')
    visit collection_edit_metadata_fields_path(owner, collection)
    expect(page).to have_button(text: 'Validating… 0%', disabled: true)

    validation.update!(status: 'failed', error_message: 'The database connection was interrupted.')
    using_wait_time(10) do
      expect(page).to have_link(text: 'Validation Failed', class: 'subject-heading-failure')
    end
    expect(page).not_to have_css('.subject-heading-buttons progress')
    click_link 'Validation Failed'
    within('.litebox-embed') do
      expect(page).to have_css('[role="alert"]', text: 'The database connection was interrupted.')
      expect(page).to have_button('Try Validation Again')
    end
  end

  it 'fits desktop and mobile screens and cancels guideline edits without saving' do
    visit collection_edit_metadata_fields_path(owner, collection)
    click_link 'Configure Subject Headings'
    dialog = find('.litebox-embed.subject-heading-modal')
    expect(dialog.rect.width).to be_between(650, 750)
    expect(dialog).to have_css('.subject-heading-section', count: 2)
    expect(find_button('Save Subject Headings').rect.height).to eq(find_button('Browse').rect.height)
    expect(find_button('Cancel').rect.height).to eq(find_button('Browse').rect.height)
    expect(find('#instructions')[:rows]).to eq('5')
    fill_in 'Subject Assignment Guidelines (optional)', with: 'Unsaved guideline'
    page.current_window.resize_to(390, 844)
    expect(page.evaluate_script("document.querySelector('.subject-heading-modal').getBoundingClientRect().right <= window.innerWidth")).to be(true)
    expect(page.evaluate_script("Array.from(document.querySelectorAll('.subject-heading-modal button')).every(button => button.scrollWidth <= button.clientWidth && button.getBoundingClientRect().right <= window.innerWidth)")).to be(true)
    click_button 'Cancel'
    expect(page).not_to have_css('.litebox.visible')
    expect(field.reload.subject_heading_instructions).to be_nil
    expect(field.subject_heading_inventory).to be_nil
  ensure
    page.current_window.resize_to(1200, 900)
  end

  it 'saves guidelines without a new file' do
    original = import_headings(field)
    visit collection_edit_metadata_fields_path(owner, collection)
    click_link 'Configure Subject Headings'
    expect(find('#file', visible: :all).evaluate_script('this.required')).to be(false)
    expect(page).to have_content('Replacing this file changes which headings are available for future assignments. Headings already saved to item descriptions will not be changed.')
    fill_in 'Subject Assignment Guidelines (optional)', with: 'Prefer local cataloging conventions.'
    click_button 'Save Subject Headings'
    expect(page).to have_current_path(collection_edit_metadata_fields_path(owner, collection))
    expect(page).not_to have_css('.litebox.visible')
    expect(page).to have_css('.flash-notice', text: 'Subject headings saved.')
    click_link 'Configure Subject Headings'
    expect(page).to have_field('Subject Assignment Guidelines (optional)', with: 'Prefer local cataloging conventions.')
    expect(field.reload.subject_heading_inventory.id).to eq(original.id)
  end

  it 'previews searchable multiple selections and saves them on a work' do
    import_headings(field, "heading\nAgriculture\nAbolitionists\nLocal history\n")
    visit collection_edit_metadata_fields_path(owner, collection)
    expect(page).to have_css('.subject-heading-count', text: '3 headings configured')
    within('.field-wrapper') do
      find('.select2-search__field').set('agri')
    end
    expect(page).to have_css('.select2-results__option', text: 'Agriculture')
    expect(page).not_to have_css('.select2-results__option', text: 'Abolitionists')
    find('.select2-results__option', text: 'Agriculture', exact_text: true).click
    find('.field-wrapper .select2-search__field').set('abol')
    find('.select2-results__option', text: 'Abolitionists', exact_text: true).click
    expect(find('.field-wrapper select', visible: :all).value).to contain_exactly('Agriculture', 'Abolitionists')

    work = create(:work_with_pages, collection: collection, owner: owner, owner_user_id: owner.id)
    visit describe_collection_work_path(owner, collection, work)
    find('.field-wrapper .select2-search__field').set('agri')
    find('.select2-results__option', text: 'Agriculture', exact_text: true).click
    find('.field-wrapper .select2-search__field').set('abol')
    find('.select2-results__option', text: 'Abolitionists', exact_text: true).click
    click_button 'save_button_top'
    expect(page).to have_current_path(save_description_collection_work_path(owner, collection, work))
    expect(page).to have_css('.flash-notice', text: 'Your description has been saved')
    expect(page).to have_css('.select2-selection__choice', count: 2)
    values = JSON.parse(work.reload.metadata_description).find { |entry| entry['transcription_field_id'] == field.id }['value']
    expect(values).to contain_exactly('Agriculture', 'Abolitionists')

    import_headings(field, "heading\nReplacement\n")
    visit describe_collection_work_path(owner, collection, work)
    expect(find('.field-wrapper select', visible: :all).value).to contain_exactly('Agriculture', 'Abolitionists')
    expect(page).to have_css('.select2-selection__choice', count: 2)
    click_button 'save_button_top'
    expect(page).to have_current_path(save_description_collection_work_path(owner, collection, work))
    expect(page).to have_css('.flash-notice', text: 'Your description has been saved')
    expect(JSON.parse(work.reload.metadata_description).first['value']).to contain_exactly('Agriculture', 'Abolitionists')
  end

  it 'fills the subject heading field from the AI draft' do
    import_headings(field, "heading\nAgriculture\nAbolitionists\nLocal history\n")
    work = create(:work_with_pages, collection: collection, owner: owner, owner_user_id: owner.id)
    create(:ai_work_metadata, work: work, status: :finished, metadata_json: {},
                              subject_heading_candidates: { field.id.to_s => [{ 'heading' => 'Agriculture' }, { 'heading' => 'Local history' }] })

    visit describe_collection_work_path(owner, collection, work)
    # Wait for select2 to take over the subject heading field before applying the draft
    expect(page).to have_css('.field-wrapper .select2-container')
    expect(page).not_to have_css('.select2-selection__choice')
    find('#ai-draft-metadata-fields').click

    expect(page).to have_css('.select2-selection__choice', count: 2)
    expect(find('.field-wrapper select', visible: :all).value).to contain_exactly('Agriculture', 'Local history')
    click_button 'save_button_top'
    expect(page).to have_current_path(save_description_collection_work_path(owner, collection, work))
    expect(page).to have_css('.flash-notice', text: 'Your description has been saved')
    values = JSON.parse(work.reload.metadata_description).find { |entry| entry['transcription_field_id'] == field.id }['value']
    expect(values).to contain_exactly('Agriculture', 'Local history')
  end
end
