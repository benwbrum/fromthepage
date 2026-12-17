require 'spec_helper'

describe TranscribeController do
  before do
    Current.user = owner
  end

  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id) }
  let!(:page) { create(:page, work: work) }

  describe '#guest' do
    let(:guest_path) { collection_guest_page_path(owner, collection, work, page) }
    let(:editor_path) { collection_transcribe_page_path(owner, collection, work, page) }

    it 'redirects a signed-in user to the editor for the same page' do
      login_as owner

      get guest_path

      expect(response).to redirect_to(editor_path)
    end

    it 'lets the editor enforce work restrictions for a signed-in user' do
      work.update!(restrict_scribes: true)
      login_as create(:unique_user)

      get guest_path

      expect(response).to redirect_to(editor_path)
      follow_redirect!
      expect(response).to redirect_to(collection_display_page_path(owner, collection, work, page))
    end

    it 'renders guest transcription for a signed-out visitor to a public collection' do
      get guest_path

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:guest)
    end
  end

  describe '#display_page' do
    let(:action_path) { collection_transcribe_page_path(owner, collection, work, page) }
    let(:subject) { get action_path }

    context 'when user is not logged in' do
      it 'redirects' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context 'when collection is inactive' do
      let!(:user) { create(:unique_user) }

      before do
        collection.update!(is_active: false)
      end

      it 'redirects to collection overview instead of display page' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_path(owner, collection))
      end
    end

    context 'when read-only document set and user is not a collaborator' do
      let!(:document_set) { create(:document_set, :read_only, owner_user_id: owner.id, collection_id: collection.id) }
      let!(:user) { create(:unique_user) }
      let(:action_path) { collection_transcribe_page_path(owner, document_set, work, page) }

      it 'redirects' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_display_page_path(owner, document_set, work, page))
      end
    end

    context 'when collection is field_based' do
      context 'when with field cells' do
        let!(:collection) { create(:collection, owner_user_id: owner.id, field_based: true) }
        let!(:text_field) do
          create(:transcription_field, :as_transcription, collection: collection, label: 'Text Field', input_type: 'text')
        end
        let!(:select_field) do
          create(:transcription_field, :as_transcription, collection: collection, label: 'Select Field',
                                                          input_type: 'select', options: 'one;two;three;')
        end
        let!(:date_field) do
          create(:transcription_field, :as_transcription, collection: collection, label: 'Select Field',
                                                          input_type: 'date')
        end
        let!(:text_area_field) do
          create(:transcription_field, :as_transcription, collection: collection, label: 'Select Field',
                                                          input_type: 'textarea')
        end
        let!(:description_field) do
          create(:transcription_field, :as_transcription, collection: collection, label: 'Description Field',
                                                          input_type: 'description')
        end
        let!(:instruction_field) do
          create(:transcription_field, :as_transcription, collection: collection, label: 'Description Field',
                                                          input_type: 'instruction')
        end
        let!(:alt_text_field) do
          create(:transcription_field, :as_transcription, collection: collection, label: 'Alt Text Field',
                                                          input_type: 'alt text')
        end
        let!(:spreadsheet_field) do
          create(:transcription_field, :as_transcription, collection: collection, label: 'Spreadsheet Field',
                                                          input_type: 'spreadsheet')
        end
        let!(:text_column) do
          create(:spreadsheet_column, transcription_field: spreadsheet_field, label: 'Text Column', input_type: 'text')
        end
        let!(:numeric_column) do
          create(:spreadsheet_column, transcription_field: spreadsheet_field, label: 'Numeric Column',
                                      input_type: 'numeric')
        end
        let!(:select_column) do
          create(:spreadsheet_column, transcription_field: spreadsheet_field, label: 'Select Column',
                                      options: 'one;two;three;', input_type: 'select')
        end
        let!(:checkbox_column) do
          create(:spreadsheet_column, transcription_field: spreadsheet_field, label: 'Checkbox Column',
                                      input_type: 'checkbox')
        end
        let!(:date) do
          create(:spreadsheet_column, transcription_field: spreadsheet_field, label: 'Date Column',
                                      input_type: 'date')
        end

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:display_page)
        end

        context 'when old table_cells system' do
          before do
            page.update_column(:transcription_json, nil)
          end

          let!(:text_field_cell) do
            create(:table_cell, work: work, page: page, transcription_field: text_field)
          end
          let!(:spreadsheet_column_cell) do
            create(:table_cell, work: work, page: page, transcription_field: spreadsheet_field, header: 'Text Column')
          end

          it 'renders status and template' do
            login_as owner
            subject

            expect(response).to have_http_status(:ok)
            expect(response).to render_template(:display_page)
          end

          context 'with broken tag' do
            let!(:text_field_cell) do
              create(:table_cell, work: work, page: page, transcription_field: text_field, content: '<Broken tag')
            end
            let!(:spreadsheet_column_cell) do
              create(:table_cell, work: work, page: page, transcription_field: spreadsheet_field, header: 'Text Column', content: '<Broken tag')
            end

            it 'renders status and template' do
              login_as owner
              subject

              expect(response).to have_http_status(:ok)
              expect(response).to render_template(:display_page)
            end
          end
        end

        context 'when without field cells' do
          before do
            page.update_column(:transcription_json, nil)
          end

          it 'renders status and template' do
            login_as owner
            subject

            expect(response).to have_http_status(:ok)
            expect(response).to render_template(:display_page)
          end
        end
      end
    end

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:display_page)
    end

    it 'starts with AI draft use disabled' do
      login_as owner
      subject

      ai_draft_field = response.parsed_body.at_css('input[name="ai_draft_used"]')
      expect(ai_draft_field['value']).to eq('false')
    end
  end

  describe '#save_transcription' do
    # TODO: Move logic to interactor for better isolation testing
    # Temporary, do not do this pattern for request tests
    context 'Article rename race check' do
      # Scenario:
      # Article is renamed and rename job is still running.
      # Another user made update to current page
      # while rename job is unfinished
      let!(:page) { create(:page, work: work, source_text: '[[Original]]', source_translation: '[[Original]]') }
      let!(:category) { create(:category) }
      let!(:article) do
        create(:article, title: 'Original', collection: collection, pages: [page], categories: [category])
      end
      let!(:source_article) do
        create(:article, collection: collection.reload)
      end
      let!(:article_article_link) do
        create(:article_article_link, source_article: source_article, target_article: article)
      end

      let(:action_path) do
        collection_oneoff_review_page_save_path(
          user_slug: owner.slug,
          collection_id: collection.slug,
          page_id: page.id
        )
      end

      let(:params) do
        {
          flow: '',
          quality_sampling_id: '',
          page: {
            mark_blank: '0',
            needs_review: '0',
            source_text: '[[Original]] some change'
          },
          save_to_transcribed: '',
          'filter-brightness' => '0',
          'filter-contrast' => '0',
          'filter-threshold' => '0'
        }
      end

      let(:subject) { patch action_path, params: params }

      it 'updates page without losing article links' do
        source_article.update_column(:source_text, '[[Original]]')
        article.update!(title: 'Renamed')

        login_as owner
        subject

        expect(page.reload.source_text).to include('[[Original]] some change')
        expect(page.articles.reload).to include(article)
        expect(article.reload.categories).to include(category)
      end
    end

    context 'Page version creation trigger' do
      # Scenario:
      # Page is created, a separate `save!` is called after the creation
      # ex: Image upload/rotate, some rake metadata update, etc
      # This creates unnecessary page_version, which then makes initial
      # deed creation an `edit` instead of `transcribe`
      let!(:page) { create(:page, work: work, source_text: '[[Original]]', source_translation: '[[Original]]') }

      let(:action_path) { transcribe_save_transcription_path(page_id: page.id) }

      let(:params) do
        {
          page: {
            mark_blank: '0',
            needs_review: '0',
            source_text: '[[Original]] some change'
          },
          save_to_transcribed: '1'
        }
      end

      let(:subject) { patch action_path, params: params }

      it 'creates correct initial deed type' do
        expect(page.page_versions.count).to eq(1)
        expect(page.deeds.count).to eq(0)
        page.update!(base_height: 1080)
        expect(page.page_versions.count).to eq(1)
        expect(page.deeds.count).to eq(0)

        login_as owner
        subject

        expect(page.reload.page_versions.count).to eq(2)
        # 1 for page_trans
        # 2 for index
        expect(page.reload.deeds.count).to eq(2)
        expect(page.reload.deeds.first.deed_type).to eq(DeedType::PAGE_TRANSCRIPTION)
      end
    end
  end

  describe '#help' do
    let(:action_path) { collection_help_page_path(owner, collection, work, page) }

    let(:subject) { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:help)
    end
  end

  describe '#mark_page_blank' do
    let(:action_path) { transcribe_mark_page_blank_path(page_id: page.id) }

    let(:subject) { post action_path, as: :turbo_stream }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:mark_page_blank)
    end
  end

  # TODO: Full test suite for save_transcription
  # For now, we cover the branch for mark_blank logic
  describe '#save_transcription' do
    let(:action_path) { transcribe_save_transcription_path }
    let(:params) { {} }

    let(:subject) { patch action_path, params: params }

    context 'when an AI draft is used' do
      let(:draft_text) { 'Text copied from an AI draft' }
      let(:base_params) do
        {
          page_id: page.id,
          ai_draft_used: 'true',
          page: {
            mark_blank: '0',
            needs_review: '0',
            source_text: draft_text
          }
        }
      end

      before { login_as owner }

      def preserved_ai_draft_value
        response.parsed_body.at_css('input[name="ai_draft_used"]')['value']
      end

      def expect_ai_draft_tracking
        ai_deeds = Deed.where(page_id: page.id, user_id: owner.id, deed_type: DeedType::AI_DRAFT)
        changed_version = page.reload.page_versions.find_by(transcription: draft_text)

        expect(ai_deeds.count).to eq(1)
        expect(changed_version).to be_present
        expect(changed_version.ai_draft_used).to be(true)
      end

      it 'tracks an AI draft saved immediately' do
        patch action_path, params: base_params.merge(save_to_incomplete: 'Save')

        expect(response).to have_http_status(:redirect)
        expect_ai_draft_tracking
      end

      it 'preserves AI draft use through preview and edit before saving' do
        patch action_path, params: base_params.merge(preview: 'Preview')
        expect(response).to have_http_status(:ok)
        expect(preserved_ai_draft_value).to eq('true')

        patch action_path, params: base_params.merge(ai_draft_used: preserved_ai_draft_value, edit: 'Edit')
        expect(response).to have_http_status(:ok)
        expect(preserved_ai_draft_value).to eq('true')

        patch action_path,
              params: base_params.merge(ai_draft_used: preserved_ai_draft_value, save_to_incomplete: 'Save')

        expect(response).to have_http_status(:redirect)
        expect_ai_draft_tracking
      end

      it 'preserves AI draft use through autolinking before saving' do
        patch action_path, params: base_params.merge(autolink: 'Autolink')
        expect(response).to have_http_status(:ok)
        expect(preserved_ai_draft_value).to eq('true')

        patch action_path,
              params: base_params.merge(ai_draft_used: preserved_ai_draft_value, save_to_incomplete: 'Save')

        expect(response).to have_http_status(:redirect)
        expect_ai_draft_tracking
      end

      it 'preserves AI draft use through a failed submission and corrected save' do
        invalid_params = base_params.deep_merge(page: { source_text: '<hi rend="bold">Unclosed' })
        patch action_path, params: invalid_params.merge(save_to_incomplete: 'Save')

        expect(response).to have_http_status(:unprocessable_entity)
        expect(preserved_ai_draft_value).to eq('true')
        expect(Deed.where(page_id: page.id, deed_type: DeedType::AI_DRAFT)).to be_empty

        patch action_path,
              params: base_params.merge(ai_draft_used: preserved_ai_draft_value, save_to_incomplete: 'Save')

        expect(response).to have_http_status(:redirect)
        expect_ai_draft_tracking
      end
    end

    context 'mark_blank_logic' do
      let!(:search_attempt) do
        create(:search_attempt, user_id: owner.id, search_type: 'findaproject', query: page.title)
      end
      let(:params) do
        {
          page_id: page.id,
          page: {
            mark_blank: '1'
          }
        }
      end

      before do
        allow(Current).to receive(:session).and_return({ search_attempt_id: search_attempt.id })
      end

      context 'when non-blank page is set to blank and there is next page' do
        let!(:next_page) { create(:page, work: work) }

        it 'redirects' do
          login_as owner
          subject

          expect(response).to have_http_status(:redirect)
          expect(response).to redirect_to(
            collection_transcribe_page_path(collection.owner, collection, page.work, next_page.id)
          )
        end
      end

      context 'when last non-blank page is set to blank' do
        it 'redirects' do
          login_as owner
          subject

          expect(response).to have_http_status(:redirect)
          expect(response).to redirect_to(
            collection_transcribe_page_path(collection.owner, collection, page.work, page.id)
          )
        end
      end

      context 'when only the translation is marked blank' do
        let!(:page) { create(:page, work: work, status: :new, translation_status: :blank) }

        it 'persists the blank transcription before redirecting' do
          login_as owner
          subject

          expect(response).to have_http_status(:redirect)
          expect(page.reload).to be_status_blank
          expect(page).to be_translation_status_blank
        end

        it 'allows an ordinary transcription save with the box unchecked' do
          login_as owner
          patch action_path, params: {
            page_id: page.id, save: 'Save', page: { mark_blank: '0', source_text: 'First line' }
          }

          expect(page.reload.source_text).to eq('First line')
          expect(page).to be_status_transcribed
        end
      end

      context 'when last blank page was set to blank again' do
        let!(:page) { create(:page, work: work, status: :blank, translation_status: :blank) }

        it 'redirects' do
          login_as owner
          subject

          expect(response).to have_http_status(:redirect)
          expect(response).to redirect_to(
            collection_transcribe_page_path(collection.owner, collection, page.work, page.id)
          )
        end
      end

      context 'when last non-blank page was set to not blank again' do
        let(:params) do
          {
            page_id: page.id,
            page: {
              mark_blank: '0'
            }
          }
        end

        it 'renders status' do
          login_as owner
          subject

          # This branch will go through the rest of the save_transcription logic
          # TODO: Add tests for said branch
          expect(response).to have_http_status(:ok)
        end
      end

      context 'when last blank page was set to not blank' do
        let!(:page) { create(:page, work: work, status: :blank, translation_status: :blank) }

        let(:params) do
          {
            page_id: page.id,
            page: {
              mark_blank: '0'
            }
          }
        end

        it 'redirects' do
          login_as owner
          subject

          expect(response).to have_http_status(:redirect)
          expect(response).to redirect_to(
            collection_transcribe_page_path(collection.owner, collection, page.work, page.id)
          )
        end
      end

      context 'when needs_review == 1' do
        let(:params) do
          {
            page_id: page.id,
            page: {
              mark_blank: '0',
              needs_review: '1'
            }
          }
        end

        it 'renders status' do
          login_as owner
          subject

          # This branch will go through the rest of the needs_review logic
          # TODO: Add tests for said branch
          expect(response).to have_http_status(:ok)
        end
      end
    end

    context 'preview logic' do
      let(:source_text) { 'Hello world' }
      let(:params) do
        {
          page_id: page.id,
          preview: '1',
          page: {
            source_text: source_text
          }
        }
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:display_page)
      end

      context 'when previewing subjects' do
        let(:source_text) { '[[Hello]] world' }

        it 'renders status and template and does not create articles' do
          articles_count = collection.articles.count
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:display_page)

          expect(articles_count).to eq(collection.reload.articles.count)
        end
      end

      context 'with transcription errors' do
        let(:source_text) { '<hi rend="bold">Unclosed' }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response).to render_template(:display_page)
        end
      end
    end
  end

  # TODO: Full test suite for save_translation
  # For now, we cover the branch for mark_blank logic
  describe '#save_translation' do
    let(:action_path) { transcribe_save_translation_path }
    let(:params) { {} }

    let(:subject) { patch action_path, params: params }

    context 'mark_blank_logic' do
      let!(:search_attempt) do
        create(:search_attempt, user_id: owner.id, search_type: 'findaproject', query: page.title)
      end
      let(:params) do
        {
          page_id: page.id,
          page: {
            mark_blank: '1'
          }
        }
      end

      before do
        allow(Current).to receive(:session).and_return({ search_attempt_id: search_attempt.id })
      end

      context 'when non-blank page is set to blank' do
        it 'redirects' do
          login_as owner
          subject

          expect(response).to have_http_status(:redirect)
          expect(response).to redirect_to(
            collection_display_page_path(collection.owner, collection, page.work, page.id)
          )
        end
      end

      context 'when only the transcription is marked blank' do
        let!(:page) { create(:page, work: work, status: :blank, translation_status: :new) }

        it 'persists the blank translation before redirecting' do
          login_as owner
          subject

          expect(response).to have_http_status(:redirect)
          expect(page.reload).to be_translation_status_blank
          expect(page).to be_status_blank
        end
      end

      context 'when blank page was set to blank again' do
        let!(:page) { create(:page, work: work, status: :blank, translation_status: :blank) }

        it 'redirects' do
          login_as owner
          subject

          expect(response).to have_http_status(:redirect)
          expect(response).to redirect_to(
            collection_display_page_path(collection.owner, collection, page.work, page.id)
          )
        end
      end

      context 'when non-blank page was set to not blank again' do
        let(:params) do
          {
            page_id: page.id,
            page: {
              mark_blank: '0'
            }
          }
        end

        it 'renders status' do
          login_as owner
          subject

          # This branch will go through the rest of the save_transcription logic
          # TODO: Add tests for said branch
          expect(response).to have_http_status(:ok)
        end
      end

      context 'when blank page was set to not blank' do
        let!(:page) { create(:page, work: work, status: :blank, translation_status: :blank) }

        let(:params) do
          {
            page_id: page.id,
            page: {
              mark_blank: '0'
            }
          }
        end

        it 'redirects' do
          login_as owner
          subject

          expect(response).to have_http_status(:redirect)
          expect(response).to redirect_to(
            collection_display_page_path(collection.owner, collection, page.work, page.id)
          )
        end
      end

      context 'when needs_review == 1' do
        let(:params) do
          {
            page_id: page.id,
            page: {
              mark_blank: '0',
              needs_review: '1'
            }
          }
        end

        it 'renders status' do
          login_as owner
          subject

          # This branch will go through the rest of the needs_review logic
          # TODO: Add tests for said branch
          expect(response).to have_http_status(:ok)
        end
      end
    end

    context 'preview logic' do
      let(:source_translation) { 'Hello world' }
      let(:params) do
        {
          page_id: page.id,
          preview: '1',
          page: {
            source_translation: source_translation
          }
        }
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:translate)
      end

      context 'when previewing subjects' do
        let(:source_translation) { '[[Hello]] world' }

        it 'renders status and template and does not create articles' do
          articles_count = collection.articles.count
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:translate)

          expect(articles_count).to eq(collection.reload.articles.count)
        end
      end

      context 'with transcription errors' do
        let(:source_translation) { '<hi rend="bold">Unclosed' }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response).to render_template(:translate)
        end
      end
    end
  end
end
