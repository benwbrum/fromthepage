# frozen_string_literal: true

require 'spec_helper'

# The split review screen in a browser: each change is saved as it is made and can be undone (#6161)
describe 'split review screen', js: true do
  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
  let!(:pages) { (1..4).map { |position| create(:page, work: work, position: position) } }
  let!(:run) { create(:segmentation_run, work: work, user: owner, status: :ready) }

  before do
    run.segmentation_items.create!(page: pages[0], ai_title: 'Dodge v James', title: 'Dodge v James')
    run.segmentation_items.create!(page: pages[2], ai_title: 'Austin v Detchmendy', title: 'Austin v Detchmendy')
    login_as(owner, scope: :user)
    visit collection_work_segmentation_run_path(owner, collection, work)
    expect(page).to have_css('.segmentation-review_work', count: 2)
  end

  def kept_titles
    run.items.reload.map { |item| [item.page.position, item.title] }
  end

  def saved
    expect(page).to have_css('[data-segmentation-review-target="status"]', text: 'All changes saved')
  end

  def title_box(work_number)
    all('.segmentation-review_work')[work_number - 1].find('input.segmentation-review_title')
  end

  # The review position is saved a moment after the owner stops moving
  def eventually(timeout: 5)
    deadline = Time.current + timeout
    sleep 0.2 until yield || Time.current > deadline
    yield
  end

  it 'splits, retitles, merges and undoes, saving each change' do
    expect(page).to have_content('Pages: 4 · Works: 2')
    expect(page).to have_content('Every work has a title')
    within(all('.segmentation-review_work')[0]) do
      expect(page).to have_no_button('Merge ↑')
      expect(page).to have_no_button('Restore AI draft')
    end
    expect(page).to have_no_button('Split here')

    find('.segmentation-review_frame[data-index="1"]').click
    click_button 'Split here'
    expect(page).to have_css('.segmentation-review_work', count: 3)
    saved
    expect(page).to have_content('Works without a title: 1')
    expect(kept_titles).to eq([[1, 'Dodge v James'], [2, nil], [3, 'Austin v Detchmendy']])

    title_box(2).fill_in(with: "Israel Dodge's answer\n")
    expect(page).to have_content('Every work has a title')
    saved
    expect(kept_titles[1]).to eq([2, "Israel Dodge's answer"])

    within(all('.segmentation-review_work')[2]) { click_button 'Merge ↑' }
    expect(page).to have_css('.segmentation-review_work', count: 2)
    saved
    expect(run.segmentation_items.find_by(page: pages[2])).to be_removed

    click_button 'Undo'
    expect(page).to have_css('.segmentation-review_work', count: 3)
    saved
    expect(kept_titles[2]).to eq([3, 'Austin v Detchmendy'])
  end

  it 'undoes the title still being saved when Undo is clicked, not the one before' do
    # Each box already holds a title, so it is cleared first
    title_box(1).set("Israel Dodge v Moses Austin\n", clear: :backspace)
    saved
    title_box(2).set('Moses Austin v Pascal Detchmendy', clear: :backspace)
    click_button 'Undo'

    within(all('.segmentation-review_work')[1]) { expect(page).to have_field(with: 'Austin v Detchmendy') }
    saved
    expect(eventually { kept_titles == [[1, 'Israel Dodge v Moses Austin'], [3, 'Austin v Detchmendy']] }).to be(true)
    expect(title_box(1).value).to eq('Israel Dodge v Moses Austin')
  end

  it 'edits a title and restores the AI draft' do
    title_box(2).fill_in(with: "Moses Austin v Pascal Detchmendy\n")
    within(all('.segmentation-review_work')[1]) do
      expect(page).to have_content('Edited by you')
      click_button 'Restore AI draft'
      expect(page).to have_content('AI draft')
    end
    saved
    expect(kept_titles[1]).to eq([3, 'Austin v Detchmendy'])
  end

  it 'moves with the keyboard, splits with S and remembers the page' do
    find('.segmentation-review_list').click
    find('.segmentation-review_frame[data-index="0"]').click
    find('body').send_keys(:arrow_right)
    expect(page).to have_css('.segmentation-review_frame.is-selected[data-index="1"]')
    expect(page).to have_content('Work 1 · page 2 of 2')

    find('body').send_keys('s')
    expect(page).to have_css('.segmentation-review_work', count: 3)
    saved
    expect(eventually { run.reload.review_position == 2 }).to be(true)
  end

  it 'saves a title typed just before creating the works, then creates them' do
    find('.segmentation-review_frame[data-index="1"]').click
    click_button 'Split here'
    saved
    click_button 'Create works'
    expect(page).to have_css('.segmentation-review_frame.is-selected[data-index="1"]')
    expect(run.reload).to be_ready

    title_box(2).fill_in(with: "Israel Dodge's answer")
    accept_confirm('Create 3 works?') { click_button 'Create works' }

    expect(page).to have_content(I18n.t('work.segmentation_runs.create_works.success'))
    expect(run.reload).to be_creating
    expect(run.items.map(&:title)).to eq(['Dodge v James', "Israel Dodge's answer", 'Austin v Detchmendy'])
  end

  it 'asks for a reload instead of creating works after a change failed to save' do
    SegmentationRun.find(run.id).discard!
    title_box(2).fill_in(with: "Moses Austin v Pascal Detchmendy\n")
    expect(page).to have_content("Couldn't save")

    click_button 'Create works'
    expect(page).to have_content(I18n.t('work.segmentation_runs.show.js.reload_first'))
    expect(run.reload).to be_discarded
  end
end
