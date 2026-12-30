require 'spec_helper'

# The split review screen and its autosave endpoints (Work::SegmentationRunsController#show, #update and
# #page_details, Work::SegmentationItemsController)
describe 'Split review' do
  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, owner_user_id: owner.id, pages: [], collection: collection, title: 'Reel 50409') }
  let!(:pages) { (1..3).map { |position| create(:page, work: work, position: position) } }
  let!(:run) { create(:segmentation_run, work: work, user: owner, status: :ready) }
  let!(:first) { run.segmentation_items.create!(page: pages[0], ai_title: 'Dodge v James', title: 'Dodge v James') }
  let!(:third) { run.segmentation_items.create!(page: pages[2], ai_title: 'Austin v Detchmendy', title: 'Austin v Detchmendy') }
  let(:run_path) { collection_work_segmentation_run_path(owner, collection, work) }
  let(:items_path) { collection_work_segmentation_run_items_path(owner, collection, work) }

  def item_path(item, run_id: run.id)
    "#{items_path}/#{item.id}?run_id=#{run_id}"
  end

  before { login_as owner }

  def json
    JSON.parse(response.body)
  end

  describe 'the review screen' do
    it 'draws every page and the proposed works' do
      get run_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('data-controller="segmentation-review"', I18n.t('work.segmentation_runs.show.heading'))
      expect(response.body).to include(CGI.escapeHTML(run.items.map(&:review_json).to_json))
      expect(response.body).to include(%(data-segmentation-review-items-url-value="#{items_path}"), %(data-segmentation-review-run-id-value="#{run.id}"))
    end

    it 'opens where the owner left off' do
      run.update!(review_position: 3)
      get run_path

      expect(response.body).to include('data-segmentation-review-position-value="3"')
    end

    it 'sends the owner back to the AI settings when there is nothing to review' do
      run.update!(status: :discarded)
      get run_path

      expect(response).to redirect_to(edit_collection_work_ai_transcriptions_path(owner, collection, work))
      expect(flash[:alert]).to eq(I18n.t('work.segmentation_runs.not_ready'))
    end

    it 'is linked from the ready state on the AI settings' do
      get edit_collection_work_ai_transcriptions_path(owner, collection, work)

      expect(response.body).to include(%(href="#{run_path}"), I18n.t('work.segmentation_runs.section.review'))
    end

    it 'refuses users who do not own the work' do
      login_as create(:unique_user, :owner)
      get run_path

      expect(response.body).not_to include('data-controller="segmentation-review"')
    end
  end

  it 'remembers the page being reviewed, within the work' do
    patch run_path, params: { run_id: run.id, review_position: 99 }, as: :json

    expect(response).to have_http_status(:no_content)
    expect(run.reload.review_position).to eq(3)
  end

  it 'ignores a position from a screen drawn for another run' do
    patch run_path, params: { run_id: run.id + 1, review_position: 2 }, as: :json

    expect(response).to have_http_status(:conflict)
    expect(run.reload.review_position).to be_nil
  end

  describe 'page details' do
    it 'gives a page’s image and AI text' do
      create(:ai_transcription, page_id: pages[1].id, status: :finished, source_text: 'Dear Sir,')
      get page_details_collection_work_segmentation_run_path(owner, collection, work, page_id: pages[1].id), as: :json

      expect(json).to include('id' => pages[1].id, 'text' => 'Dear Sir,')
    end

    it 'refuses pages of other works' do
      other = create(:page, work: create(:work, collection: collection, owner_user_id: owner.id, pages: []), position: 1)
      get page_details_collection_work_segmentation_run_path(owner, collection, work, page_id: other.id), as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'redirects to a page’s thumbnail, and answers not found without one' do
      allow(Segmentation::Lib::ReviewPages).to receive(:thumbnail_url).and_return('https://images.example.org/2.jpg', nil)
      thumbnail_path = page_thumbnail_collection_work_segmentation_run_path(owner, collection, work, page_id: pages[1].id)

      get thumbnail_path
      expect(response).to redirect_to('https://images.example.org/2.jpg')
      get thumbnail_path
      expect(response).to have_http_status(:not_found)
    end

    it 'answers a conflict when the run is no longer open for review' do
      run.update!(status: :discarded)
      get page_details_collection_work_segmentation_run_path(owner, collection, work, page_id: pages[1].id), as: :json

      expect(response).to have_http_status(:conflict)
    end
  end

  describe 'autosave' do
    it 'splits at a page' do
      post items_path, params: { run_id: run.id, page_id: pages[1].id }, as: :json

      expect(response).to have_http_status(:ok)
      expect(json['item']).to include('page_id' => pages[1].id, 'title' => '', 'title_source' => 'manual', 'break_source' => 'human')
      expect(run.items.count).to eq(3)
    end

    it 'retitles a work' do
      patch item_path(third), params: { title: 'Moses Austin v Pascal Detchmendy' }, as: :json

      expect(json['item']).to include('title' => 'Moses Austin v Pascal Detchmendy', 'title_source' => 'edited')
    end

    it 'clears a title, leaving the work to be titled' do
      patch item_path(third), params: { title: '' }, as: :json

      expect(response).to have_http_status(:ok)
      expect(json['item']).to include('title' => '', 'title_source' => 'manual')
    end

    it 'needs a title to retitle' do
      patch item_path(third), params: {}, as: :json

      expect(response).to have_http_status(:bad_request)
    end

    it 'merges a work into the one before' do
      delete item_path(third), as: :json

      expect(response).to have_http_status(:ok)
      expect(json['item']).to be_nil
      expect(third.reload).to be_removed
    end

    it 'explains a change it refuses' do
      delete item_path(first), as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json['error']).to eq('The first work has no work before it to join')
    end

    it 'refuses items of other runs' do
      other = create(:segmentation_run, work: work, user: owner, status: :discarded).segmentation_items.create!(page: pages[1])
      patch item_path(other), params: { title: 'x' }, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'refuses changes from a screen drawn for an earlier run, leaving the new run alone' do
      run.update!(status: :discarded)
      newer = create(:segmentation_run, work: work, user: owner, status: :ready)
      newer.segmentation_items.create!(page: pages[0])
      post items_path, params: { run_id: run.id, page_id: pages[1].id }, as: :json

      expect(response).to have_http_status(:conflict)
      expect(json['error']).to eq(I18n.t('work.segmentation_runs.not_ready'))
      expect(newer.items.count).to eq(1)
    end

    it 'refuses requests naming no run' do
      post items_path, params: { page_id: pages[1].id }, as: :json

      expect(response).to have_http_status(:conflict)
    end

    it 'refuses splitting a page of another work' do
      other = create(:page, work: create(:work, collection: collection, owner_user_id: owner.id, pages: []), position: 2)
      post items_path, params: { run_id: run.id, page_id: other.id }, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json['error']).to eq('That page is not in this work')
    end

    it 'refuses users who do not own the work' do
      login_as create(:unique_user, :owner)
      post items_path, params: { run_id: run.id, page_id: pages[1].id }, as: :json

      expect(run.items.count).to eq(2)
    end
  end

  describe 'creating the works' do
    let(:create_path) { create_works_collection_work_segmentation_run_path(owner, collection, work) }

    it 'queues the works and returns to the AI settings' do
      expect { post create_path, params: { run_id: run.id } }.to have_enqueued_job(Segmentation::CreateWorksJob)

      expect(response).to redirect_to(edit_collection_work_ai_transcriptions_path(owner, collection, work))
      expect(flash[:notice]).to eq(I18n.t('work.segmentation_runs.create_works.success'))
      expect(run.reload).to be_creating
    end

    it 'sends the owner back to the review with the reason when a title needs fixing' do
      third.update!(title: nil)
      post create_path, params: { run_id: run.id }

      expect(response).to redirect_to(run_path)
      expect(flash[:alert]).to include('Works to fix: 2')
      expect(run.reload).to be_ready
    end

    it 'refuses a screen drawn for another run' do
      post create_path, params: { run_id: run.id + 1 }

      expect(response).to redirect_to(run_path)
      expect(flash[:alert]).to eq(I18n.t('work.segmentation_runs.create_works.stale'))
      expect(run.reload).to be_ready
    end

    it 'has the button on the review screen' do
      get run_path

      expect(response.body).to include(%(action="#{create_path}"), I18n.t('work.segmentation_runs.show.create_works'))
    end
  end
end
