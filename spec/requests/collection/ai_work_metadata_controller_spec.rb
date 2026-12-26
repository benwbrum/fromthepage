require 'spec_helper'

describe Collection::AiWorkMetadataController do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: [], data_entry_type: 'metadata') }
  let!(:work) { create(:work, owner_user_id: owner.id, collection: collection) }
  let!(:ai_work_metadata) do
    create(:ai_work_metadata, work_id: work.id, status: :finished, metadata_json: {}, reasoning: nil,
                              metadata: { 'total_token_count' => 1_000, 'cached_token_count' => 800 })
  end

  before { Current.user = owner }

  describe '#show' do
    it 'shows the tokens used, including input tokens served from a context cache' do
      login_as owner
      get collection_ai_work_metadatum_path(owner, collection, ai_work_metadata)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(I18n.t('collection.ai_work_metadata.show.tokens_used', count: 1_000),
                                        I18n.t('collection.ai_work_metadata.show.cached_tokens', count: 800))
    end
  end
end
