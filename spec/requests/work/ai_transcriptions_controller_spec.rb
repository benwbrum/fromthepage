require 'spec_helper'

describe Work::AiTranscriptionsController do
  before do
    Current.user = owner
  end

  let!(:user) { create(:unique_user) }
  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:admin) { create(:unique_user, :admin) }
  let!(:user) { create(:unique_user) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, owner_user_id: owner.id, pages: [], collection: collection) }
  let(:document_set) { create(:document_set, collection_id: collection.id, owner_user_id: owner.id, works: [work]) }

  let!(:page) { create(:page, work: work) }
  let!(:ai_transcription) { create(:ai_transcription, page_id: page.id, status: :processing, source_text: nil, reasoning: nil) }

  let!(:work_2) { create(:work, owner_user_id: owner.id, pages: [], collection: collection) }

  let!(:page_2) { create(:page, work: work_2) }
  let!(:ai_transcription_2) { create(:ai_transcription, page_id: page_2.id, status: :processing, source_text: nil, reasoning: nil) }

  describe '#edit' do
    let(:action_path) { edit_collection_work_ai_transcriptions_path(owner, collection, work) }

    let(:subject) { get action_path }

    it 'redirects' do
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(dashboard_path)
    end

    context 'when accessed by owner' do
      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:edit)
      end

      it 'places metadata draft settings beneath transcription settings' do
        login_as owner
        get '/feature/ai_work_metadata/enable'
        collection.update!(data_entry_type: 'text_and_metadata')
        create(:transcription_field, :as_metadata, :text_field, collection: collection)
        subject

        metadata_settings = response.parsed_body.at_css('#ai-work-metadata-settings')

        expect(response.parsed_body.css('#ai-work-metadata-settings').size).to eq(1)
        expect(metadata_settings.ancestors('.collection-settings-wrapper').size).to eq(1)
        expect(metadata_settings.css('.collection-settings-wrapper')).to be_empty
        expect(response.parsed_body.css('#collection-settings > .collection-settings-wrapper').size).to eq(1)
      end

      it 'hides metadata draft settings when the feature is disabled' do
        login_as owner
        subject

        expect(response.parsed_body.at_css('#ai-work-metadata-settings')).not_to be_present
      end

      it 'hides metadata draft settings without the feature flag when drafts are already enabled' do
        create(:ai_work_metadata, work: work, status: :finished)
        collection.update!(data_entry_type: 'text_and_metadata')
        create(:transcription_field, :as_metadata, :text_field, collection: collection)
        login_as owner
        subject

        expect(response.parsed_body.at_css('#ai-work-metadata-settings')).not_to be_present
      end

      it 'hides metadata draft settings when metadata description is disabled' do
        create(:transcription_field, :as_metadata, :text_field, collection: collection)
        login_as owner
        get '/feature/ai_work_metadata/enable'
        subject

        expect(response.parsed_body.at_css('#ai-work-metadata-settings')).not_to be_present
      end

      it 'hides metadata draft settings when no metadata fields exist' do
        collection.update!(data_entry_type: 'text_and_metadata')
        login_as owner
        get '/feature/ai_work_metadata/enable'
        subject

        expect(response.parsed_body.at_css('#ai-work-metadata-settings')).not_to be_present
      end

      it 'shows the split section, without the old per-page split settings' do
        login_as owner
        subject

        expect(response.body).to include(%(action="#{collection_work_segmentation_run_path(owner, collection, work)}"))
        expect(response.body).not_to include('edit_metadata_after_split')
      end

      context 'through a document set' do
        let(:action_path) { edit_collection_work_ai_transcriptions_path(owner, document_set, work) }

        it 'renders the split section with a set-scoped action' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response.body).to include(%(action="#{collection_work_segmentation_run_path(owner, document_set, work)}"))
        end

        it 'renders without segmentation controls when the collection owner has not opted in' do
          owner.update!(segmentation_enabled: false)
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response.body).not_to include(%(action="#{collection_work_segmentation_run_path(owner, document_set, work)}"))
        end
      end

      it 'does not show a token count when the work has no segmentation logs' do
        login_as owner
        subject

        expect(response.body).not_to include(I18n.t('work.segmentation_runs.section.tokens_used'))
      end

      context 'when the work has finished segmentation logs' do
        let!(:segmentation_log) do
          create(:segmentation_log, page: page, work_id: work.id, metadata: {
            'prompt_token_count' => 100,
            'candidates_token_count' => 5,
            'thoughts_token_count' => 20
          })
        end

        it 'shows the total segmentation tokens used' do
          login_as owner
          subject

          expect(response.body).to include('data-prefix="125"')
          expect(response.body).to include(I18n.t('work.segmentation_runs.section.tokens_used'))
        end
      end

      context 'when the owner account is not opted into segmentation' do
        before { owner.update!(segmentation_enabled: false) }

        it 'hides the segmentation section entirely' do
          login_as owner
          subject

          expect(response.body).not_to include(%(action="#{collection_work_segmentation_run_path(owner, collection, work)}"))
        end
      end

      context 'with more than 1 result' do
        let!(:page_2) { create(:page, work: work) }
        let!(:ai_transcription_2) { create(:ai_transcription, page_id: page_2.id, status: :finished, source_text: nil, reasoning: nil) }

        let!(:page_3) { create(:page, work: work) }
        let!(:ai_transcription_3) { create(:ai_transcription, page_id: page_3.id, status: :error, source_text: nil, reasoning: nil) }

        let!(:page_4) { create(:page, work: work) }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:edit)
        end
      end

      context 'with failed transcriptions' do
        let!(:failed_page) { create(:page, work: work, title: 'Failed Work Page') }
        let!(:failed_ai_transcription) do
          create(:ai_transcription, page_id: failed_page.id, status: :error, metadata: { error_message: 'RECITATION' })
        end

        it 'renders failed transcription details' do
          login_as owner
          subject

          expect(response.body).to include('Failed transcription errors')
          expect(response.body).to include('RECITATION')
          expect(response.body).to include('Failed Work Page')
          expect(response.body).to include(collection_display_page_path(owner, collection, work, failed_page))
        end
      end
    end

    context 'when accessed by non-owner user' do
      it 'redirects' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context 'when accessed by admin' do
      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:edit)
      end
    end
  end

  describe '#create' do
    let(:action_path) { collection_ai_transcriptions_path(owner, collection) }

    let(:subject) { post action_path, as: :turbo_stream }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:create)
    end

    context 'with errors' do
      before do
        stub_const('AiTranscription::DEFAULT_MODEL', nil)
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:create)
      end
    end
  end

  describe '#update' do
    let(:action_path) { collection_work_ai_transcriptions_path(owner, collection, work) }

    let(:subject) { put action_path, as: :turbo_stream }

    let!(:ai_transcription) { create(:ai_transcription, page_id: page.id, status: :error, source_text: nil, reasoning: nil) }

    let!(:page_2) { create(:page, work: work) }
    let!(:ai_transcription_2) { create(:ai_transcription, page_id: page_2.id, status: :finished, source_text: nil, reasoning: nil) }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:update)
    end

    context 'with errors' do
      let(:result) { instance_double('Result', success?: false) }
      let(:service) { instance_double(AiTranscription::BulkRetry, call: result) }

      before do
        allow(AiTranscription::BulkRetry).to receive(:new).and_return(service)
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update)
      end
    end
  end
end
