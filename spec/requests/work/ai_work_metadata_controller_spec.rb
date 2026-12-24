require 'spec_helper'

describe Work::AiWorkMetadataController do
  before do
    Current.user = owner
  end

  let!(:owner) { create(:unique_user, :owner) }
  let!(:user) { create(:unique_user) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: [], data_entry_type: 'metadata') }
  let!(:work) { create(:work, owner_user_id: owner.id, collection: collection) }
  let!(:text_field) do
    create(:transcription_field, :as_metadata, :text_field,
           label: 'Title', collection: collection, position: 1, line_number: 1)
  end

  let!(:ai_work_metadata) { create(:ai_work_metadata, work_id: work.id, status: :finished, metadata_json: { text_field&.id.to_s => 'Original title' }, reasoning: nil, created_at: 1.hour.ago) }

  describe '#show' do
    let(:action_path) { collection_work_ai_work_metadatum_path(owner, collection, work, ai_work_metadata) }

    let(:subject) { get action_path }

    it 'redirects when unauthorized' do
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(dashboard_path)
    end

    context 'when accessed by owner' do
      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:show)
      end

      it 'shows input tokens served from a context cache' do
        ai_work_metadata.update!(metadata: { 'total_token_count' => 1_000, 'cached_token_count' => 800 })
        login_as owner
        subject

        expect(response.body).to include(I18n.t('work.ai_work_metadata.show.cached_tokens', count: 800))
      end
    end
  end

  describe '#create' do
    let(:action_path) { collection_work_ai_work_metadata_path(owner, collection, work) }

    let(:subject) { post action_path, as: :turbo_stream }

    it 'redirects when unauthorized' do
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(dashboard_path)
    end

    context 'when accessed by owner' do
      before do
        login_as owner
        get '/feature/ai_work_metadata/enable'
      end

      it 'renders status and template' do
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:create)
      end

      it 'renders regeneration as a text button in a Turbo POST form' do
        get edit_collection_work_ai_transcriptions_path(owner, collection, work)

        form = response.parsed_body.at_css('#ai-work-metadata-settings form[data-turbo="true"][method="post"]')
        expect(form['action']).to eq(action_path)
        expect(form.at_css('button.button.action-btn[type="submit"] span').text).to eq('Regenerate AI metadata draft')
      end

      it 'queues a new draft with the saved fields and instructions and preserves the finished draft' do
        collection.update!(description_instructions: 'Use the new instructions')
        text_field.update!(label: 'Updated title')
        previous_metadata = work.metadata_description

        expect { subject }.to change { work.ai_work_metadata.count }.by(1)

        draft = work.ai_work_metadata.order(:id).last
        expect(AiWorkMetadata::GenerateJob).to have_been_enqueued.with(user_id: owner.id, ai_work_metadata_id: draft.id)
        expect(AiWorkMetadata::BulkGenerateJob).not_to have_been_enqueued
        expect(draft).to be_status_new
        expect(draft.prompt).to include('Use the new instructions', 'Updated title')
        expect(ai_work_metadata.reload).to be_status_finished
        expect(ai_work_metadata.metadata_json).to eq(text_field.id.to_s => 'Original title')
        expect(work.reload.metadata_description).to eq(previous_metadata)
        expect(response.body).to include('AI metadata draft queued.', 'data-controller="auto-refresh"', 'Current draft')
        expect(response.body).not_to include('Regenerate AI metadata draft')
      end

      it 'reports an existing attempt without queuing again' do
        ai_work_metadata.update!(status: :processing)

        expect { subject }.not_to have_enqueued_job(AiWorkMetadata::GenerateJob)
        expect(response.body).to include('AI metadata generation is already in progress.')
      end

      it 'offers retry and identifies a successful draft made with previous settings' do
        ai_work_metadata.update!(generation_configuration: AiWorkMetadata::Lib::Configuration.capture(collection))
        text_field.update!(label: 'Updated title')
        create(:ai_work_metadata, work: work, status: :error, metadata: { error_message: 'Generation failed.' })

        get edit_collection_work_ai_transcriptions_path(owner, collection, work)

        expect(response.body).to include('Retry AI metadata draft', 'Generation failed.', 'Generated with previous project settings')
      end

      context 'when the collection has no metadata fields' do
        let!(:text_field) { nil }
        let!(:collection) { create(:collection, owner_user_id: owner.id, works: [], data_entry_type: 'metadata') }

        it 'still renders the create template' do
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:create)
        end
      end
    end

    context 'when the feature is disabled' do
      it 'does not enable metadata drafts for a collection without them' do
        login_as owner
        ai_work_metadata.destroy!

        expect { subject }.not_to change(AiWorkMetadata, :count)
        expect(AiWorkMetadata::GenerateJob).not_to have_been_enqueued
        expect(response).to have_http_status(:not_found)
      end

      it 'allows metadata drafts to run when they are already enabled for the collection' do
        login_as owner

        expect { subject }.to have_enqueued_job(AiWorkMetadata::GenerateJob)
        expect(response).to have_http_status(:ok)
      end
    end
  end
end
