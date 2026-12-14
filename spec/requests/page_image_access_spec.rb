require 'spec_helper'

# SEC-12: /image-service served any page's image by its id, private collections included
describe 'Page image access' do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, :private, :docset_enabled, owner_user_id: owner.id) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id) }
  let!(:page) { create(:page, :with_image, work: work) }
  let(:stranger) { create(:unique_user) }

  let(:info_path) { "/image-service/#{page.id}/info.json" }
  let(:image_path) { "/image-service/#{page.id}/full/50,/0/default.jpg" }

  def statuses(headers: {})
    [info_path, image_path].map do |path|
      get path, headers: headers
      response.status
    end
  end

  def token_for(user)
    user.update!(api_key: SecureRandom.hex(16))
    { 'Authorization' => "Token token=#{user.api_key}" }
  end

  context 'when the collection is private' do
    it 'denies signed-out visitors' do
      expect(statuses).to eq([401, 401])
      expect(response.body).to be_empty
      expect(response.headers['Cache-Control']).to eq('no-store')
    end

    it 'denies signed-in users without access' do
      login_as stranger

      expect(statuses).to eq([403, 403])
    end

    it 'allows the owner, co-owners, collaborators and admins' do
      co_owner = create(:unique_user, :owner).tap { |user| collection.owners << user }
      collaborator = create(:unique_user).tap { |user| collection.collaborators << user }

      [owner, co_owner, collaborator, create(:unique_user, :admin)].each do |user|
        login_as user

        expect(statuses).to eq([200, 200])
        expect(response.media_type).to eq('image/jpeg')
      end
    end

    # Riiif lets browsers keep images for a year, past a logout or a change of access
    it 'tells browsers not to keep the image or info.json' do
      login_as owner

      [info_path, image_path].each do |path|
        get path
        expect(response).to have_http_status(:ok)
        expect(response.headers['Cache-Control']).to eq('no-store')
      end
    end

    it "does not serve a deleted page's cached image" do
      allow(Riiif::Image).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      login_as owner
      get image_path
      expect(response).to have_http_status(:ok)
      logout

      page.destroy!

      get image_path
      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
      expect(response.headers['Cache-Control']).to eq('no-store')
    end

    # Riiif caches rendered images by page id and size only
    it 'does not serve the cached image to someone without access, or cache the denial' do
      allow(Riiif::Image).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      login_as owner
      get image_path
      image = response.body
      logout

      get image_path
      expect(response).to have_http_status(:unauthorized)
      expect(response.body).to be_empty

      login_as owner
      get image_path
      expect(response.body).to eq(image)
    end

    it 'allows API clients with the key of someone who has access' do
      expect(statuses(headers: token_for(owner))).to eq([200, 200])
      expect(statuses(headers: token_for(stranger))).to eq([403, 403])
      expect(statuses(headers: { 'Authorization' => 'Token token=wrong' })).to eq([401, 401])
      expect(statuses(headers: { 'Authorization' => 'Token token=""' })).to eq([401, 401])
    end

    it 'allows everyone when the owner enabled API access' do
      collection.update!(api_access: true)

      expect(statuses).to eq([200, 200])
    end

    it 'allows everyone when the work is in a public or read-only document set' do
      [:public, :read_only].each do |visibility|
        document_set = create(:document_set, visibility, collection_id: collection.id, owner_user_id: owner.id, works: [work])

        expect(statuses).to eq([200, 200])
        document_set.destroy!
      end
    end

    it "allows a private document set's collaborators" do
      document_set = create(:document_set, :private, collection_id: collection.id, owner_user_id: owner.id, works: [work])
      collaborator = create(:unique_user).tap { |user| document_set.collaborators << user }

      expect(statuses).to eq([401, 401])
      login_as collaborator
      expect(statuses).to eq([200, 200])
    end
  end

  it 'allows everyone when the collection is public or read-only' do
    [:public, :read_only].each do |visibility|
      collection.update!(visibility: visibility)

      expect(statuses).to eq([200, 200])
      # Public images keep Riiif's browser caching
      expect(response.headers['Cache-Control']).to match(/max-age=\d+/)
    end
  end

  it 'returns an empty 404 for a page that does not exist' do
    missing_id = Page.maximum(:id).to_i + 1000

    ["/image-service/#{missing_id}/info.json", "/image-service/#{missing_id}/full/50,/0/default.jpg"].each do |path|
      get path
      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
      expect(response.headers['Cache-Control']).to eq('no-store')
    end
  end

  it 'still redirects the bare URL, which has no image data' do
    get "/image-service/#{page.id}"

    expect(response).to redirect_to(info_path)
  end
end
