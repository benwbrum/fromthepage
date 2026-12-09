require 'spec_helper'

describe WorkController, 'metadata source text' do
  let(:owner) { User.find_by(owner: true) }
  let(:collection) { create(:collection, owner_user_id: owner.id) }
  let(:work) { create(:work, collection: collection, owner_user_id: owner.id) }

  before do
    Current.user = owner
  end

  it 'uses the wide layout for the metadata overview, description, and AI draft' do
    create(:page, work: work)
    create(:ai_work_metadata, work: work, status: :finished)
    login_as owner

    %i[metadata_overview_collection_work_path describe_collection_work_path collection_work_ai_metadata_path].each do |path_helper|
      get public_send(path_helper, owner, collection, work)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.at_css('body.layout-wide main.page-area > .page-body')).to be_present
    end
  end

  %i[describe_collection_work_path collection_work_ai_metadata_path].each do |path_helper|
    it "shows saved transcriptions and labels AI Draft fallbacks on #{path_helper}" do
      create(:ai_work_metadata, work: work, status: :finished)
      transcribed_page = create(:page, work: work, status: :transcribed,
                                      xml_text: "<?xml version='1.0' encoding='UTF-8'?><page><p>Saved transcription</p></page>")
      draft_page = create(:page, work: work,
                                 xml_text: "<?xml version='1.0' encoding='UTF-8'?><page><p><lb/>&#160;</p></page>")
      draft_only_page = create(:page, work: work)
      blank_page = create(:page, work: work, status: :blank)
      create(:ai_transcription, page: transcribed_page, status: :finished, source_text: 'Superseded draft')
      create(:ai_transcription, page: blank_page, status: :finished, source_text: 'Draft of a blank page')
      create(:ai_transcription, page: draft_page, status: :finished, source_text: 'Older draft',
                                created_at: Time.utc(2026, 10, 8))
      create(:ai_transcription, page: draft_page, status: :finished, source_text: "First draft line\nSecond <em>draft</em> line",
                                model: 'claude-3-5-sonnet', created_at: Time.utc(2026, 10, 9))
      create(:ai_transcription, page: draft_page, status: :processing, source_text: 'Unfinished draft',
                                created_at: Time.utc(2026, 10, 10))
      create(:ai_transcription, page: draft_only_page, status: :finished, source_text: 'Draft with no saved markup')
      login_as owner

      get public_send(path_helper, owner, collection, work)

      expect(response).to have_http_status(:ok)
      source_text = Nokogiri::HTML(response.body).at_css('.work-page_content')
      expect(source_text.text).to include('Saved transcription', 'First draft line', 'Second <em>draft</em> line',
                                          'Draft with no saved markup', 'This page is blank')
      expect(source_text.text).not_to include('Superseded draft', 'Older draft', 'Unfinished draft', 'Draft of a blank page')
      robot = source_text.at_css('.ai-draft-provenance')
      expect(robot['title']).to eq('AI text generated with claude-3-5-sonnet on October 9, 2026')
      expect(robot.at_css('use')['xlink:href']).to end_with('#icon-robot')
      expect(source_text.at_css('h4.work-page_title .ai-draft-provenance')).to eq(robot)
      expect(robot.parent.text).to eq(draft_page.title)
      expect(robot.parent.next_element.at_css('br')).to be_present
      expect(source_text.at_css('.work-page_text .ai-draft-provenance')).to be_nil
      expect(source_text.css('.ai-draft-provenance').size).to eq(2)
    end
  end

  it 'keeps drafts hidden from metadata contributors when the collection disables AI Drafts' do
    collection.update!(ai_draft_disabled: true)
    page = create(:page, work: work)
    create(:ai_transcription, page: page, status: :finished, source_text: 'Hidden draft')
    login_as create(:user)

    get describe_collection_work_path(owner, collection, work)

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include('Hidden draft', 'ai-draft-provenance')
  end
end
