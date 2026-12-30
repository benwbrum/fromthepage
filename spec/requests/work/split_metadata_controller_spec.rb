require 'spec_helper'

describe Work::SplitMetadataController do
  include ActiveJob::TestHelper

  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: [], data_entry_type: 'text_and_metadata') }
  let!(:field) { create(:transcription_field, :as_metadata, :text_field, label: 'Date', collection: collection) }
  let!(:original) { create(:work, owner_user_id: owner.id, pages: [], collection: collection, title: 'Letter one') }
  let!(:second) { create(:work, owner_user_id: owner.id, pages: [], collection: collection, title: 'Letter two') }
  let!(:third) { create(:work, owner_user_id: owner.id, pages: [], collection: collection, title: 'Letter three') }
  let!(:run) do
    create(:segmentation_run, work: original, user: owner, status: :created, works_created_at: Time.current,
                              source_title: 'Box 4, Series 2', source_work_id: original.id)
  end

  let(:queue_path) { split_metadata_collection_work_path(owner, collection, original, run_id: run.id) }

  before do
    Current.user = owner
    [original, second, third].each do |work|
      page = create(:page, work: work, position: 1)
      run.segmentation_items.create!(page: page, title: work.title, work: work)
    end
    second.update!(description_status: Work::DescriptionStatus::DESCRIBED)
  end

  def draft_run
    collection.ai_work_metadata_runs.create!(kind: 'split', user: owner, segmentation_run: run, started_at: Time.current)
  end

  # AI metadata is available to a collection once any of its works has a draft
  def enable_ai_metadata
    create(:ai_work_metadata, work: create(:work, collection: collection), status: :finished)
  end

  def body_text
    Nokogiri::HTML(response.body).text.squish
  end

  describe '#show' do
    it 'lists the works not done yet, in page order, with links to the describe form' do
      login_as owner
      get queue_path

      expect(response).to have_http_status(:ok)
      expect(body_text).to include(I18n.t('work.split_metadata.show.intro', works: 3, title: 'Box 4, Series 2'),
                                   I18n.t('work.split_metadata.show.counts', done: 1, not_done: 2))
      rows = Nokogiri::HTML(response.body).css('.split-metadata_table tbody tr').map { |row| row.css('td')[1].text.squish }
      expect(rows).to eq(['Letter one', 'Letter three'])
      expect(response.body).to include(describe_collection_work_path(owner, collection, third, split_run_id: run.id))
    end

    it 'filters to the done works or all of them' do
      login_as owner
      get queue_path, params: { filter: 'done' }
      expect(Nokogiri::HTML(response.body).css('.split-metadata_table tbody tr').size).to eq(1)

      get queue_path, params: { filter: 'all' }
      expect(Nokogiri::HTML(response.body).css('.split-metadata_table tbody tr').size).to eq(3)

      third.update!(description_status: Work::DescriptionStatus::NEEDS_REVIEW)
      original.update!(description_status: Work::DescriptionStatus::DESCRIBED)
      get queue_path
      expect(body_text).to include(I18n.t('work.split_metadata.show.empty.not_done'))
    end

    it 'offers to draft metadata with AI when the collection can' do
      enable_ai_metadata
      login_as owner
      get queue_path

      expect(response.body).to include(I18n.t('work.split_metadata.show.draft'))
    end

    it 'shows each draft\'s status, the failed count and the suggested titles' do
      metadata_run = draft_run
      create(:ai_work_metadata, work: original, ai_work_metadata_run: metadata_run, status: :finished,
                                metadata: { 'suggested_title' => 'Letter one, 1862 March 12' })
      create(:ai_work_metadata, work: third, ai_work_metadata_run: metadata_run, status: :error)
      login_as owner
      get queue_path

      expect(body_text).to include(I18n.t('work.split_metadata.show.draft_counts', finished: 1, drafting: 0, failed: 1),
                                   "#{I18n.t('work.split_metadata.show.suggests')} Letter one, 1862 March 12",
                                   I18n.t('work.split_metadata.show.draft_statuses.error'))
      expect(response.body).to include(I18n.t('work.split_metadata.show.retry', count: 1), I18n.t('work.split_metadata.show.use_suggestion'))
      expect(response.body).not_to include(I18n.t('work.split_metadata.show.draft'))
    end

    it 'sends a split not yet created back to the AI settings' do
      run.update!(status: :ready)
      login_as owner
      get queue_path

      expect(response).to redirect_to(edit_collection_work_ai_transcriptions_path(owner, collection, original))
      expect(flash[:alert]).to eq(I18n.t('work.split_metadata.not_found'))
    end

    it 'is only for the split\'s own work' do
      login_as owner
      get split_metadata_collection_work_path(owner, collection, second, run_id: run.id)

      expect(response).to redirect_to(edit_collection_work_ai_transcriptions_path(owner, collection, second))
    end

    it 'leaves out a work since moved to another collection' do
      third.update!(collection: create(:collection, owner_user_id: create(:unique_user, :owner).id))
      login_as owner
      get queue_path, params: { filter: 'all' }

      expect(body_text).to include(I18n.t('work.split_metadata.show.intro', works: 2, title: 'Box 4, Series 2'))
      expect(body_text).not_to include('Letter three')
    end

    it 'works through a document set\'s URL' do
      collection.update!(supports_document_sets: true)
      document_set = create(:document_set, owner_user_id: owner.id, collection_id: collection.id, works: [original, second, third])
      login_as owner
      get split_metadata_collection_work_path(owner, document_set, original, run_id: run.id)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(describe_collection_work_path(owner, collection, third, split_run_id: run.id))
    end

    it 'is not for other users' do
      login_as create(:unique_user, :owner, segmentation_enabled: true)
      get queue_path

      expect(response).to redirect_to(dashboard_path)
    end
  end

  describe '#create' do
    it 'drafts metadata for every work in the split' do
      enable_ai_metadata
      login_as owner
      expect { post draft_split_metadata_collection_work_path(owner, collection, original, run_id: run.id) }
        .to have_enqueued_job(AiWorkMetadata::BulkGenerateJob)

      expect(response).to redirect_to(queue_path)
      expect(flash[:notice]).to eq(I18n.t('work.split_metadata.create.success'))
      expect(run.metadata_run.ai_work_metadata.pluck(:work_id)).to contain_exactly(original.id, second.id, third.id)
    end

    it 'reports why drafting could not start' do
      enable_ai_metadata
      draft_run
      login_as owner
      post draft_split_metadata_collection_work_path(owner, collection, original, run_id: run.id)

      expect(response).to redirect_to(queue_path)
      expect(flash[:alert]).to include('already been drafted')
    end

    it 'is not available where AI metadata is not' do
      login_as owner
      expect { post draft_split_metadata_collection_work_path(owner, collection, original, run_id: run.id) }
        .not_to have_enqueued_job(AiWorkMetadata::BulkGenerateJob)

      expect(response).to have_http_status(:not_found)
      expect(post(retry_split_metadata_collection_work_path(owner, collection, original, run_id: run.id))).to eq(404)
    end
  end

  describe '#retry' do
    it 'drafts the failed works again' do
      failed = create(:ai_work_metadata, work: third, ai_work_metadata_run: draft_run, status: :error)
      login_as owner
      expect { post retry_split_metadata_collection_work_path(owner, collection, original, run_id: run.id, filter: 'all') }
        .to have_enqueued_job(AiWorkMetadata::GenerateJob)

      expect(response).to redirect_to(split_metadata_collection_work_path(owner, collection, original, run_id: run.id, filter: 'all'))
      expect(failed.reload).to be_status_new
    end
  end

  describe '#use_suggested_title' do
    let(:title_path) { split_metadata_title_collection_work_path(owner, collection, original, run_id: run.id, target_work_id: third.id) }

    it 'retitles the work with its draft\'s suggestion' do
      create(:ai_work_metadata, work: third, ai_work_metadata_run: draft_run, status: :finished,
                                metadata: { 'suggested_title' => 'Letter three, 1863 June 3' })
      login_as owner
      patch title_path

      expect(response).to redirect_to(queue_path)
      expect(third.reload.title).to eq('Letter three, 1863 June 3')
      expect(flash[:notice]).to eq(I18n.t('work.split_metadata.use_suggested_title.success', title: 'Letter three, 1863 June 3'))
    end

    it 'changes nothing without a suggestion' do
      login_as owner
      patch title_path

      expect(third.reload.title).to eq('Letter three')
      expect(flash[:alert]).to eq(I18n.t('work.split_metadata.use_suggested_title.failed'))
    end

    it 'does not retitle a work since moved to another collection' do
      create(:ai_work_metadata, work: third, ai_work_metadata_run: draft_run, status: :finished, metadata: { 'suggested_title' => 'Changed' })
      third.update!(collection: create(:collection, owner_user_id: create(:unique_user, :owner).id))
      login_as owner
      patch title_path

      expect(third.reload.title).to eq('Letter three')
    end

    it 'only retitles the split\'s works' do
      other = create(:work, collection: collection, title: 'Other')
      create(:ai_work_metadata, work: other, ai_work_metadata_run: draft_run, status: :finished, metadata: { 'suggested_title' => 'Changed' })
      login_as owner
      patch split_metadata_title_collection_work_path(owner, collection, original, run_id: run.id, target_work_id: other.id)

      expect(other.reload.title).to eq('Other')
    end
  end

  describe 'the describe form opened from the queue' do
    let(:describe_path) { describe_collection_work_path(owner, collection, original, split_run_id: run.id) }

    def finish(work)
      patch save_description_collection_work_path(owner, collection, work), params: {
        split_run_id: run.id, fields: { field.id.to_s => { 'Date' => '1862' } }, save_to_transcribed: '1'
      }
    end

    it 'shows the split, the works left and the way back to the queue' do
      login_as owner
      get describe_path

      expect(body_text).to include(I18n.t('work.split_metadata.banner.reviewing', title: 'Box 4, Series 2'),
                                   I18n.t('work.split_metadata.banner.not_done', count: 2))
      expect(response.body).to include(queue_path, %(name="split_run_id"))
    end

    it 'fills in the AI draft of a work not yet described' do
      create(:ai_work_metadata, work: original, status: :finished, metadata_json: { field.id.to_s => '1862' })
      login_as owner
      get describe_path

      expect(response.body).to include("getElementById('ai-draft-metadata-fields')")
    end

    it 'has no banner when opened another way' do
      login_as owner
      get describe_collection_work_path(owner, collection, original)

      expect(response.body).not_to include('split-metadata-banner')
    end

    it 'has no banner for a work outside the split' do
      other = create(:work, collection: collection, owner_user_id: owner.id)
      login_as owner
      get describe_collection_work_path(owner, collection, other, split_run_id: run.id)

      expect(response.body).not_to include('split-metadata-banner')
    end

    it 'opens the next work not done once a work is done' do
      login_as owner
      finish(original)

      expect(response).to redirect_to(describe_collection_work_path(owner, collection, third, split_run_id: run.id))
      expect(flash[:notice]).to eq(I18n.t('work.save_description.next_split_work', title: 'Letter one'))
      expect(original.reload.description_status).to eq(Work::DescriptionStatus::DESCRIBED)
    end

    it 'goes back to the queue once every work is done' do
      original.update!(description_status: Work::DescriptionStatus::DESCRIBED)
      login_as owner
      finish(third)

      expect(response).to redirect_to(queue_path)
      expect(flash[:notice]).to eq(I18n.t('work.save_description.split_works_done'))
    end

    it 'stays on a work saved without marking it done' do
      login_as owner
      patch save_description_collection_work_path(owner, collection, original), params: {
        split_run_id: run.id, fields: { field.id.to_s => { 'Date' => '1862' } }, save_to_incomplete: '1'
      }

      expect(response).to have_http_status(:ok)
      expect(original.reload.description_status).to eq(Work::DescriptionStatus::INCOMPLETE)
      expect(response.body).to include('split-metadata-banner')
    end
  end

  describe 'the AI settings section' do
    it 'links to the queue under the work\'s own collection when opened through a document set' do
      collection.update!(supports_document_sets: true)
      document_set = create(:document_set, owner_user_id: owner.id, collection_id: collection.id, works: [original])
      login_as owner
      get edit_collection_work_ai_transcriptions_path(owner, document_set, original)

      expect(response.body).to include(queue_path)
    end

    it 'links a created split to its queue' do
      login_as owner
      get edit_collection_work_ai_transcriptions_path(owner, collection, original)

      expect(response.body).to include(queue_path, I18n.t('work.segmentation_runs.section.describe_works'))
    end

    it 'has no queue without metadata fields' do
      field.destroy!
      login_as owner
      get edit_collection_work_ai_transcriptions_path(owner, collection, original)

      expect(response.body).not_to include(I18n.t('work.segmentation_runs.section.describe_works'))
    end
  end
end
