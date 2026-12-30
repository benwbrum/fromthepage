require 'spec_helper'

describe Page do
  describe '#normalized_image_url_for_download' do
    let(:page) { described_class.new }

    before do
      allow(page.image).to receive(:attached?).and_return(false)
      allow(FileUtils).to receive(:mkdir_p)
    end

    it 'downloads and normalizes an HTTP image' do
      url = 'https://example.org/page.jpg'
      filename = "#{Rails.root}/public/images/working/upload/#{page.id}_normalized.jpg"
      image = double('image')
      allow(page).to receive(:image_url_for_download).and_return(url)
      stub_request(:get, url).to_return(body: 'image bytes')
      expect(Magick::Image).to receive(:from_blob).with('image bytes').and_return([image])
      expect(image).to receive(:auto_orient).and_return(image)
      expect(image).to receive(:write).with(filename)
      expect(page).to receive(:image_url_from_web_path).with(filename).and_return('/normalized.jpg')

      expect(page.normalized_image_url_for_download).to eq('/normalized.jpg')
    end

    [File.expand_path(__FILE__), '|echo unsafe'].each do |location|
      it "returns nothing without opening #{location.inspect}" do
        allow(page).to receive(:image_url_for_download).and_return(location)

        expect(File).not_to receive(:open)
        expect(Kernel).not_to receive(:open)
        expect(Magick::Image).not_to receive(:from_blob)
        expect(page.normalized_image_url_for_download).to be_nil
      end
    end

    # The PDF export would otherwise hand the refused URL to Pandoc, which fetches it itself
    it 'returns nothing for an image on an internal address' do
      allow(page).to receive(:image_url_for_download).and_return('http://169.254.169.254/latest/meta-data')

      expect(Magick::Image).not_to receive(:from_blob)
      expect(page.normalized_image_url_for_download).to be_nil
      expect(a_request(:get, /169\.254\.169\.254/)).not_to have_been_made
    end
  end

  describe '#has_alto?' do
    let(:user) { create(:unique_user, :owner) }
    let(:collection) { create(:collection, owner_user_id: user.id) }
    let(:work) { create(:work, collection: collection, owner_user_id: user.id) }
    let(:page) { create(:page, work: work) }

    before do
      allow(File).to receive(:exist?).and_call_original
      allow(File).to receive(:exist?).with(page.send(:alto_path)).and_return(false)
    end

    it 'returns true when an ALTO transcription exists' do
      create(:ai_transcription, page: page, model: AiTranscription::ALTO_MODEL)

      expect(page.has_alto?).to be true
    end

    it 'selects the newest ALTO transcription even when a newer non-ALTO transcription exists' do
      older_alto = create(:ai_transcription, page: page, model: AiTranscription::ALTO_MODEL, created_at: 2.hours.ago)
      newest_alto = create(:ai_transcription, page: page, model: AiTranscription::ALTO_MODEL, created_at: 1.hour.ago)
      create(:ai_transcription, page: page, model: 'gemini-3.7-flash', created_at: Time.current)

      expect(page.has_alto?).to be true
      expect(page.alto_transcription).to eq(newest_alto)
      expect(page.alto_transcription).not_to eq(older_alto)
    end

    it 'returns false when only non-ALTO transcriptions exist' do
      create(:ai_transcription, page: page, model: 'gemini-3.7-flash')

      expect(page.has_alto?).to be false
    end

    it 'returns false when neither an ALTO transcription nor a legacy file exists' do
      expect(page.has_alto?).to be false
    end

    it 'returns true when only a legacy ALTO file exists' do
      allow(File).to receive(:exist?).with(page.send(:alto_path)).and_return(true)

      expect(page.has_alto?).to be true
    end

    it 'has the compound index for ALTO transcription lookups' do
      expect(
        ActiveRecord::Base.connection.index_exists?(
          :ai_transcriptions,
          %i[page_id model created_at],
          name: 'index_ai_transcriptions_on_page_model_created_at'
        )
      ).to be true
    end
  end

  #   context "associations" do
  #     it { should belong_to(:article) }
  #   end

  #   context "validations" do
  #     it { should validate_inclusion_of(:deed_type).in_array(DeedType.all_types) }
  #   end

  describe '#validate_blank_page' do
    let(:page) { build_stubbed(:page) }
    it 'sets :blank' do
      page.status = :blank
      page.validate_blank_page

      expect(page.status_blank?).to be_truthy
    end
    it 'keeps :blank when text is blank' do
      page.status = :blank
      page.validate_blank_page

      page.source_text = ''

      expect(page.status_blank?).to be_truthy
    end
    it 'resets page status if empty and not marked blank' do
      page.status = :transcribed
      page.source_text = ''

      page.validate_blank_page

      expect(page.status_new?).to be_truthy
    end
    it 'does not reset page status is text is not empty' do
      page.status = :blank
      page.source_text = 'Testing'

      page.validate_blank_page

      expect(page.status_blank?).to be_truthy
    end
  end

  context 'es_search' do
    let(:identifier) { 'pneumonoultramicroscopicsilicovolcanoconiosis' }

    let!(:owner) { create(:unique_user, :owner) }
    let!(:collection) { create(:collection, owner_user_id: owner.id) }
    let!(:restricted_collection) { create(:collection, owner_user_id: owner.id, visibility: :private) }
    let!(:docset) { create(:document_set, collection_id: restricted_collection.id, owner_user_id: owner.id, visibility: :public) }
    let!(:restricted_docset) { create(:document_set, collection_id: restricted_collection.id, owner_user_id: owner.id, visibility: :private) }

    let!(:public_work) { create(:work, collection_id: collection.id, owner_user_id: owner.id) }
    let!(:public_page) { create(:page, title: identifier, work_id: public_work.id) }

    let!(:restricted_work) { create(:work, collection_id: restricted_collection.id, owner_user_id: owner.id) }
    let!(:restricted_page) { create(:page, work_id: restricted_work.id) }

    let!(:restricted_col_public_set_work) { create(:work, collection_id: restricted_collection.id, owner_user_id: owner.id) }
    let!(:restricted_col_public_set_page) { create(:page, source_text: "<div>#{identifier}</div>", work_id: restricted_col_public_set_work.id) }

    let!(:restricted_col_set_work) { create(:work, collection_id: restricted_collection.id, owner_user_id: owner.id) }
    let!(:restricted_col_set_page) { create(:page, title: identifier, work_id: restricted_col_set_work.id) }

    let!(:other_user) { create(:unique_user, :owner) }
    let!(:other_collection) { create(:collection, owner_user_id: other_user.id) }
    let!(:other_restricted_collection) { create(:collection, owner_user_id: other_user.id, visibility: :private) }

    let!(:other_public_work) { create(:work, collection_id: other_collection.id, owner_user_id: other_user.id) }
    let!(:other_public_page) { create(:page, title: identifier, work_id: other_public_work.id) }

    let!(:other_restricted_work) { create(:work, collection_id: other_restricted_collection.id, owner_user_id: other_user.id) }
    let!(:other_restricted_page) { create(:page, title: identifier, work_id: other_restricted_work.id) }

    let(:records) do
      [
        owner,
        collection,
        restricted_collection,
        docset,
        restricted_docset,
        public_work,
        public_page,
        restricted_work,
        restricted_page,
        restricted_col_public_set_work,
        restricted_col_public_set_page,
        restricted_col_set_work,
        restricted_col_set_page,
        other_user,
        other_collection,
        other_restricted_collection,
        other_public_work,
        other_public_page,
        other_restricted_work,
        other_restricted_page
      ]
    end

    before(:each) do
      VCR.configure { |c| c.allow_http_connections_when_no_cassette = true }

      stub_const('ELASTIC_ENABLED', true)

      PagesIndex.purge
      records.each(&:save!)

      restricted_page.update_column(:search_text, identifier)
      docset.works << restricted_col_public_set_work
      restricted_docset.works << restricted_col_set_work

      PagesIndex.import [
        restricted_page.reload,
        restricted_col_public_set_page.reload,
        restricted_col_set_page.reload
      ]
    end

    after(:each) do
      VCR.configure { |c| c.allow_http_connections_when_no_cassette = true }

      stub_const('ELASTIC_ENABLED', true)

      records.reverse.each(&:destroy!)
      PagesIndex.purge

      VCR.configure { |c| c.allow_http_connections_when_no_cassette = false }
    end

    describe '#self.es_search' do
      let(:user) { nil }

      let(:es_search) { described_class.es_search(query: identifier, user: user, is_public: true) }

      context 'when not logged in' do
        it 'returns correct page ids' do
          expect(es_search.pluck("_id").map(&:to_i)).to match_array(
            [
              public_page.id,
              restricted_col_public_set_page.id,
              other_public_page.id
            ]
          )
        end
      end

      context 'when logged in as owner' do
        let(:user) { owner }

        it 'returns correct page ids' do
          expect(es_search.pluck("_id").map(&:to_i)).to match_array(
            [
              public_page.id,
              restricted_page.id,
              restricted_col_public_set_page.id,
              restricted_col_set_page.id,
              other_public_page.id
            ]
          )
        end
      end

      context 'when logged in as other_user and is blocked on public_collection' do
        let(:user) { other_user }

        before do
          collection.blocked_users << other_user
        end

        it 'returns correct page ids' do
          expect(es_search.pluck("_id").map(&:to_i)).to match_array(
            [
              restricted_col_public_set_page.id,
              other_public_page.id,
              other_restricted_page.id
            ]
          )
        end
      end
    end
  end

  describe '#image_url_for_download' do
    context 'when page has base_image with deployment path' do
      let(:page) { build_stubbed(:page, :with_legacy_image) }

      before do
        # Ensure no sc_canvas or ia_leaf to test the local image scenario
        allow(page).to receive(:sc_canvas).and_return(nil)
        allow(page).to receive(:ia_leaf).and_return(nil)

        # Simulate a base_image with deployment path like the issue shows
        page.base_image = '/home/fromthepage/deployment/releases/20250514221152/public/images/uploaded/32197883/page_0001.jpg'

        # Mock the default_url_options that would be set in production
        allow(Rails.application.config.action_mailer).to receive(:default_url_options).and_return({ host: 'fromthepage.com' })
      end

      it 'converts deployment path to web URL correctly' do
        result = page.image_url_for_download

        # Should not contain the deployment path
        expect(result).not_to include('/home/fromthepage/deployment/releases/')

        # Should start with https://fromthepage.com for local images
        expect(result).to start_with('https://fromthepage.com')

        # Should contain the correct image path relative to public
        expect(result).to include('/images/uploaded/32197883/page_0001.jpg')

        # Should be the complete expected URL
        expect(result).to eq('https://fromthepage.com/images/uploaded/32197883/page_0001.jpg')
      end
    end

    context 'when page has base_image with special characters' do
      let(:page) { build_stubbed(:page, :with_legacy_image) }

      before do
        # Ensure no sc_canvas or ia_leaf to test the local image scenario
        allow(page).to receive(:sc_canvas).and_return(nil)
        allow(page).to receive(:ia_leaf).and_return(nil)

        # Simulate a base_image with special characters like # and spaces
        page.base_image = '/home/fromthepage/deployment/releases/20250514221152/public/images/uploaded/32237431/ASS 642 #11 f. 1r.jpeg'

        # Mock the default_url_options that would be set in production
        allow(Rails.application.config.action_mailer).to receive(:default_url_options).and_return({ host: 'fromthepage.com' })
      end

      it 'converts path with special characters to properly encoded URL' do
        result = page.image_url_for_download

        # Should not contain the deployment path
        expect(result).not_to include('/home/fromthepage/deployment/releases/')

        # Should start with https://fromthepage.com for local images
        expect(result).to start_with('https://fromthepage.com')

        # Should contain URL-encoded special characters
        expect(result).to include('ASS%20642%20%2311%20f.%201r.jpeg')

        # Should be the complete expected URL with proper encoding
        expect(result).to eq('https://fromthepage.com/images/uploaded/32237431/ASS%20642%20%2311%20f.%201r.jpeg')
      end
    end

    context 'when page has sc_canvas (IIIF image)' do
      let(:sc_canvas) { double('sc_canvas', sc_resource_id: 'https://iiif.durham.ac.uk/iiif/trifle/32150/t1/mg/73/t1mg732d945c/c449d8a03531bef78218f0b3f3db4f01.jp2/full/full/0/default.jpg') }
      let(:page) { build_stubbed(:page) }

      before do
        allow(page).to receive(:sc_canvas).and_return(sc_canvas)
      end

      it 'returns sc_canvas resource id as-is (external IIIF URLs should not be converted)' do
        result = page.image_url_for_download
        expect(result).to eq('https://iiif.durham.ac.uk/iiif/trifle/32150/t1/mg/73/t1mg732d945c/c449d8a03531bef78218f0b3f3db4f01.jp2/full/full/0/default.jpg')

        # IIIF images should not be converted to fromthepage.com URLs
        expect(result).not_to start_with('https://fromthepage.com')
      end
    end

    context 'when page has ia_leaf' do
      let(:ia_leaf) { double('ia_leaf', facsimile_url: 'https://archive.org/image/123') }
      let(:page) { build_stubbed(:page) }

      before do
        allow(page).to receive(:sc_canvas).and_return(nil)
        allow(page).to receive(:ia_leaf).and_return(ia_leaf)
      end

      it 'returns ia_leaf facsimile url' do
        expect(page.image_url_for_download).to eq('https://archive.org/image/123')
      end
    end
  end

  describe '#image_url_for_ai' do
    let(:service_id) { 'https://iiif.example.com/image/1' }
    let(:sc_canvas) { double('sc_canvas', sc_service_id: service_id, sc_resource_id: "#{service_id}/full/full/0/default.jpg") }
    let(:page) { build_stubbed(:page) }

    before do
      allow(page).to receive(:sc_canvas).and_return(sc_canvas)
      stub_request(:get, "#{service_id}/info.json").to_return(
        status: 200,
        body: image_info.to_json,
        headers: { 'Content-Type' => 'application/json' }
      )
    end

    context 'when the IIIF image is smaller than 8000 pixels in both dimensions' do
      let(:image_info) do
        {
          width: 1651,
          height: 2551,
          sizes: [
            { width: 103, height: 159 },
            { width: 826, height: 1276 },
            { width: 1651, height: 2551 }
          ]
        }
      end

      it 'requests the full-resolution image rather than a smaller advertised size' do
        expect(page.image_url_for_ai).to eq("#{service_id}/full/full/0/default.jpg")
      end
    end

    context 'when any advertised IIIF resolution is at least 8000 pixels' do
      let(:image_info) do
        {
          width: 4000,
          height: 6000,
          sizes: [{ width: 5334, height: 8000 }]
        }
      end

      it 'requests an image constrained to the AI maximum dimensions' do
        expect(page.image_url_for_ai).to eq("#{service_id}/full/!7900,7900/0/default.jpg")
      end
    end

    context 'when an IIIF image dimension is at least 8000 pixels' do
      let(:image_info) { { width: 8000, height: 5000 } }

      it 'requests an image constrained to the AI maximum dimensions' do
        expect(page.image_url_for_ai).to eq("#{service_id}/full/!7900,7900/0/default.jpg")
      end
    end

    context 'when the IIIF image information cannot be fetched' do
      let(:image_info) { {} }

      before do
        stub_request(:get, "#{service_id}/info.json").to_return(status: 403)
      end

      it 'falls back to requesting an image constrained to the AI maximum dimensions' do
        expect(page.image_url_for_ai).to eq("#{service_id}/full/!7900,7900/0/default.jpg")
      end
    end
  end

  describe '#thumbnail_url' do
    context 'when page has base_image with special characters' do
      let(:page) { build_stubbed(:page) }

      before do
        allow(page).to receive(:sc_canvas).and_return(nil)
        allow(page).to receive(:ia_leaf).and_return(nil)
        allow(page).to receive(:thumbnail_image).and_return('/public/images/uploaded/32237431/ASS 642 #11 f. 1r_thumb.jpeg')
      end

      it 'returns URL encoded thumbnail path' do
        # Include the ApplicationHelper to access file_to_url
        page.extend(ApplicationHelper)
        result = page.thumbnail_url
        expect(result).to eq('/images/uploaded/32237431/ASS%20642%20%2311%20f.%201r_thumb.jpeg')
      end
    end

    context 'when page has sc_canvas but no local base_image' do
      let(:sc_canvas) { double('sc_canvas',
        sc_service_id: 'https://iiif.example.com/image/1',
        sc_service_context: 'http://iiif.io/api/image/2/context.json',
        thumbnail_url: 'https://iiif.example.com/image/1/full/100,/0/default.jpg') }
      let(:page) { build_stubbed(:page) }

      before do
        allow(page).to receive(:sc_canvas).and_return(sc_canvas)
        allow(page).to receive(:ia_leaf).and_return(nil)
      end

      it 'returns the IIIF canvas thumbnail URL' do
        result = page.thumbnail_url
        expect(result).to eq('https://iiif.example.com/image/1/full/100,/0/default.jpg')
      end
    end

    context 'when page has sc_canvas and a local base_image (e.g. after rotation)' do
      let(:sc_canvas) { double('sc_canvas',
        sc_service_id: 'https://iiif.example.com/image/1',
        sc_service_context: 'http://iiif.io/api/image/2/context.json',
        thumbnail_url: 'https://iiif.example.com/image/1/full/100,/0/default.jpg') }
      # build_stubbed properly sets base_image in the attribute hash, so self[:base_image] works correctly
      let(:page) { build_stubbed(:page, base_image: "#{Rails.root}/public/images/working/upload/123.jpg") }

      before do
        allow(page).to receive(:sc_canvas).and_return(sc_canvas)
        allow(page).to receive(:ia_leaf).and_return(nil)
        allow(page).to receive(:thumbnail_image).and_return("#{Rails.root}/public/images/working/upload/123_thumb.jpg")
      end

      it 'returns the local thumbnail URL instead of the IIIF canvas URL' do
        # build_stubbed does not fully replicate included modules, so we extend ApplicationHelper
        # to make file_to_url available (same pattern as the existing test above)
        page.extend(ApplicationHelper)
        result = page.thumbnail_url
        expect(result).to eq('/images/working/upload/123_thumb.jpg')
        expect(result).not_to include('iiif.example.com')
      end
    end
  end

  describe '#thumbnail_filename' do
    let(:page) { build_stubbed(:page) }

    it 'inserts _thumb before the extension' do
      page.base_image = '/images/uploaded/1/page.jpg'

      expect(page.thumbnail_filename).to eq(File.join(Rails.root, 'public', 'images/uploaded/1/page_thumb.jpg'))
    end

    it 'treats regular expression characters in the extension as literal text' do
      page.base_image = '/images/uploaded/1/page.jp(g'

      expect(page.thumbnail_filename).to eq(File.join(Rails.root, 'public', 'images/uploaded/1/page_thumb.jp(g'))
    end
  end

  describe '#ai_plaintext_has_emoji_placeholders?' do
    let(:page) { build_stubbed(:page) }

    context 'when ai_plaintext contains emoji placeholders' do
      before do
        allow(page).to receive(:ai_plaintext).and_return("This is some text with 🤔 placeholder")
      end

      it 'returns true' do
        expect(page.ai_plaintext_has_emoji_placeholders?).to be true
      end
    end

    context 'when ai_plaintext does not contain emoji placeholders' do
      before do
        allow(page).to receive(:ai_plaintext).and_return("This is some text without placeholders")
      end

      it 'returns false' do
        expect(page.ai_plaintext_has_emoji_placeholders?).to be false
      end
    end

    context 'when ai_plaintext is empty' do
      before do
        allow(page).to receive(:ai_plaintext).and_return("")
      end

      it 'returns false' do
        expect(page.ai_plaintext_has_emoji_placeholders?).to be false
      end
    end
  end

  describe '#field_ai_draft_available?' do
    let(:page) { build_stubbed(:page) }
    let(:collection) { build_stubbed(:collection) }

    before do
      allow(page).to receive(:collection).and_return(collection)
    end

    context 'when the collection is not field based' do
      before do
        allow(page).to receive(:field_based).and_return(false)
      end

      it 'returns false' do
        expect(page.field_ai_draft_available?).to be false
      end
    end

    context 'when the collection is field based' do
      before do
        allow(page).to receive(:field_based).and_return(true)
      end

      context 'when there is no finished ai transcription' do
        before do
          allow(page).to receive(:finished_ai_transcription).and_return(nil)
        end

        it 'returns false' do
          expect(page.field_ai_draft_available?).to be false
        end
      end

      context 'when there is a finished ai transcription' do
        before do
          allow(page).to receive(:finished_ai_transcription).and_return(build_stubbed(:ai_transcription, status: :finished))
        end

        context 'when the collection has a spreadsheet field' do
          before do
            allow(collection).to receive_message_chain(:transcription_fields, :where, :exists?).and_return(true)
          end

          it 'returns true' do
            expect(page.field_ai_draft_available?).to be true
          end
        end

        context 'when the collection has no spreadsheet field' do
          before do
            allow(collection).to receive_message_chain(:transcription_fields, :where, :exists?).and_return(false)
          end

          it 'returns true' do
            expect(page.field_ai_draft_available?).to be true
          end
        end
      end
    end
  end

  describe '#finished_ai_transcriptions_by_engine' do
    let(:page) { create(:page, work: create(:work)) }

    it 'returns an empty hash when there are no finished ai transcriptions' do
      create(:ai_transcription, page: page, status: :new, model: 'gemini-3-pro-preview')

      expect(page.finished_ai_transcriptions_by_engine).to eq({})
    end

    it 'excludes the alto engine' do
      create(:ai_transcription, page: page, status: :finished, model: AiTranscription::ALTO_MODEL)

      expect(page.finished_ai_transcriptions_by_engine).to eq({})
    end

    it 'returns the latest finished transcription for each engine' do
      older_gemini = create(:ai_transcription, page: page, status: :finished, model: 'gemini-3-pro-preview', created_at: 2.days.ago)
      newer_gemini = create(:ai_transcription, page: page, status: :finished, model: 'gemini-3-pro-preview', created_at: 1.day.ago)
      claude = create(:ai_transcription, page: page, status: :finished, model: 'claude-sonnet')
      create(:ai_transcription, page: page, status: :error, model: 'claude-sonnet')

      result = page.finished_ai_transcriptions_by_engine

      expect(result).to eq({ 'gemini' => newer_gemini, 'claude' => claude })
      expect(result['gemini']).not_to eq(older_gemini)
    end
  end

  describe '#plaintext_for_ai' do
    let(:work) { create(:work) }
    let(:page) { create(:page, work: work, status: status, xml_text: "<?xml version='1.0' encoding='UTF-8'?><page><p>Human transcription</p></page>") }
    let(:status) { :transcribed }

    before { create(:ai_transcription, page_id: page.id, source_text: 'AI reading of the page', status: :finished) }

    context 'when a person has transcribed the page' do
      it 'uses the human transcription' do
        expect(page.plaintext_for_ai).to eq('Human transcription')
        expect(page.machine_plaintext_for_ai?).to be_falsey
      end
    end

    context 'when a person has started but not finished the page' do
      let(:status) { :incomplete }

      it 'still prefers the human transcription' do
        expect(page.plaintext_for_ai).to eq('Human transcription')
      end
    end

    context 'when nobody has transcribed the page' do
      let(:status) { :new }

      it 'uses the AI transcription' do
        expect(page.plaintext_for_ai).to eq('AI reading of the page')
        expect(page.machine_plaintext_for_ai?).to be_truthy
      end
    end

    context 'when nobody has transcribed the page and there is no finished AI transcription' do
      let(:status) { :new }

      before { AiTranscription.where(page_id: page.id).update_all(status: :processing) }

      it 'is blank' do
        expect(page.reload.plaintext_for_ai).to eq('')
        expect(page.machine_plaintext_for_ai?).to be_falsey
      end
    end
  end

  describe '.preload_plaintext_for_ai' do
    let(:work) { create(:work) }
    let!(:human_page) do
      create(:page, work: work, position: 1, status: :transcribed,
                    xml_text: "<?xml version='1.0' encoding='UTF-8'?><page><p>Human transcription</p></page>")
    end
    let!(:ai_page) { create(:page, work: work, position: 2, status: :new) }
    let!(:unfinished_page) { create(:page, work: work, position: 3, status: :new) }
    let!(:untranscribed_page) { create(:page, work: work, position: 4, status: :new) }

    before do
      create(:ai_transcription, page_id: ai_page.id, source_text: 'Older AI text', status: :finished)
      create(:ai_transcription, page_id: ai_page.id, source_text: 'Newer AI text', status: :finished)
      create(:ai_transcription, page_id: ai_page.id, source_text: 'Unfinished AI text', status: :processing)
      create(:ai_transcription, page_id: unfinished_page.id, source_text: 'Still running', status: :processing)
    end

    it 'gives the same text as loading each page on its own' do
      pages = Page.where(id: [human_page, ai_page, unfinished_page, untranscribed_page].map(&:id)).order(:position).to_a
      described_class.preload_plaintext_for_ai(pages)

      expect(pages.map(&:plaintext_for_ai)).to eq(['Human transcription', 'Newer AI text', '', ''])
      expect(pages.map(&:plaintext_for_ai)).to eq(Page.where(id: pages.map(&:id)).order(:position).map(&:plaintext_for_ai))
    end

    it 'does not query per page' do
      pages = Page.where(work_id: work.id).to_a
      queries = 0
      counter = ->(*) { queries += 1 }
      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        described_class.preload_plaintext_for_ai(pages)
        pages.each(&:plaintext_for_ai)
      end

      expect(queries).to eq(2)
    end
  end

  # A deleted first page doesn't take its created work out of the split (#6161)
  describe 'deleting a page that starts a split work' do
    let(:owner) { create(:unique_user, :owner) }
    let(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
    let(:original) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
    let(:created) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
    let(:run) { create(:segmentation_run, work: original, user: owner, status: :created) }
    let!(:first) { create(:page, work: created, position: 1) }
    let!(:second) { create(:page, work: created, position: 2) }
    let!(:third) { create(:page, work: created, position: 3) }
    let!(:item) { run.segmentation_items.create!(page: first, title: 'Dodge v James', work: created) }

    before { Current.user = owner }

    it 'moves the item to the work’s next page, so the work stays among the run’s works' do
      first.destroy

      expect(item.reload).to have_attributes(page_id: second.id, work_id: created.id, title: 'Dodge v James')
      expect(run.created_works).to eq([created])
    end

    it 'replaces a removed suggestion on the next page' do
      run.segmentation_items.create!(page: second, removed: true)
      first.destroy

      expect(item.reload.page_id).to eq(second.id)
      expect(run.segmentation_items.count).to eq(1)
    end

    it 'leaves a next page that starts another created work alone' do
      other = run.segmentation_items.create!(page: second, title: 'Austin v Detchmendy', work: created)
      first.destroy

      expect { item.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect(other.reload.page_id).to eq(second.id)
    end

    it 'still deletes suggestions not yet created' do
      suggestion = create(:segmentation_run, work: created, user: owner, status: :ready).segmentation_items.create!(page: second, title: 'Draft')
      second.destroy

      expect { suggestion.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect(item.reload.page_id).to eq(first.id)
    end
  end
end
