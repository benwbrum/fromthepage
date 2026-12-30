require 'spec_helper'

describe Work::SegmentationRunsController do
  include ActiveJob::TestHelper

  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, owner_user_id: owner.id, pages: [], collection: collection) }
  let(:settings_path) { edit_collection_work_ai_transcriptions_path(owner, collection, work) }
  let(:run_path) { collection_work_segmentation_run_path(owner, collection, work) }

  before do
    create(:page, work: work, position: 1)
    create(:page, work: work, position: 2)
  end

  def latest_run
    SegmentationRun.where(work_id: work.id).order(:id).last
  end

  describe 'the AI settings section' do
    it 'offers the start form, prefilled with the default instructions' do
      login_as owner
      get settings_path

      expect(response.body).to include(%(action="#{run_path}"), I18n.t('work.segmentation_runs.section.start'),
                                       CGI.escapeHTML(Segmentation::Lib::PromptBuilder::DEFAULT_INSTRUCTIONS.lines.first.chomp))
    end

    it 'prefills the instructions last used in the collection' do
      collection.update!(segmentation_title_instructions: 'Title pattern: <case name>')
      login_as owner
      get settings_path

      expect(response.body).to include('Title pattern: &lt;case name&gt;')
    end

    it 'shows a run in progress with a cancel button' do
      create(:segmentation_run, work: work, user: owner, status: :analyzing)
      login_as owner
      get settings_path

      expect(response.body).to include(I18n.t('work.segmentation_runs.section.analyzing'), I18n.t('work.segmentation_runs.section.cancel'))
      expect(response.body).not_to include(I18n.t('work.segmentation_runs.section.start'))
    end

    it 'summarizes ready suggestions' do
      run = create(:segmentation_run, work: work, user: owner, status: :ready)
      pages = Page.where(work_id: work.id).order(:position)
      run.segmentation_items.create!(page: pages[0], ai_title: 'First', title: 'First')
      run.segmentation_items.create!(page: pages[1])
      login_as owner
      get settings_path

      expect(response.body).to include(I18n.t('work.segmentation_runs.section.ready', works: 2, titles: 1),
                                       I18n.t('work.segmentation_runs.section.discard'))
    end

    it 'shows why the last run failed above a new start form' do
      create(:segmentation_run, work: work, user: owner, status: :failed, error_message: 'Gemini was unavailable')
      login_as owner
      get settings_path

      expect(response.body).to include('Gemini was unavailable', I18n.t('work.segmentation_runs.section.start'))
    end

    it 'shows works being created, with no way to start or discard' do
      run = create(:segmentation_run, work: work, user: owner, status: :creating)
      run.segmentation_items.create!(page: Page.where(work_id: work.id).first, title: 'First')
      login_as owner
      get settings_path

      expect(response.body).to include(I18n.t('work.segmentation_runs.section.creating', works: 1))
      expect(response.body).not_to include(I18n.t('work.segmentation_runs.section.start'), I18n.t('work.segmentation_runs.section.discard'))
    end

    it 'shows why creating the works failed beside the suggestions' do
      create(:segmentation_run, work: work, user: owner, status: :ready, error_message: 'Title is too short')
      login_as owner
      get settings_path

      expect(response.body).to include(I18n.t('work.segmentation_runs.section.create_failed', error: 'Title is too short'),
                                       I18n.t('work.segmentation_runs.section.review'))
    end

    it 'reports the works created by the last split above a new start form' do
      run = create(:segmentation_run, work: work, user: owner, status: :created, works_created_at: Time.zone.local(2026, 12, 28))
      Page.where(work_id: work.id).each { |page| run.segmentation_items.create!(page: page, title: 'Letter', work: work) }
      login_as owner
      get settings_path

      expect(response.body).to include(I18n.t('work.segmentation_runs.section.created', works: 1, date: I18n.l(Date.new(2026, 12, 28), format: :long)),
                                       I18n.t('work.segmentation_runs.section.start'))
    end
  end

  describe '#create' do
    it 'starts a run with the given instructions and redirects to the AI settings' do
      login_as owner
      expect do
        post run_path, params: { title_instructions: 'Title pattern: <date>' }
      end.to have_enqueued_job(Segmentation::StartRunJob)

      expect(response).to redirect_to(settings_path)
      expect(flash[:notice]).to eq(I18n.t('work.segmentation_runs.create.success'))
      expect(latest_run).to have_attributes(status: 'waiting', title_instructions: 'Title pattern: <date>')
      expect(collection.reload.segmentation_title_instructions).to eq('Title pattern: <date>')
    end

    it 'reports why a run could not start' do
      create(:segmentation_run, work: work, user: owner, status: :ready)
      login_as owner
      post run_path, params: { title_instructions: 'Title pattern: <date>' }

      expect(response).to redirect_to(settings_path)
      expect(flash[:alert]).to eq('This work is already being split')
    end

    it 'refuses users who do not own the work' do
      login_as create(:unique_user, :owner)
      post run_path

      expect(SegmentationRun.where(work_id: work.id)).to be_empty
    end

    it 'refuses owners who have not opted in' do
      owner.update!(segmentation_enabled: false)
      login_as owner
      post run_path

      expect(SegmentationRun.where(work_id: work.id)).to be_empty
    end
  end

  describe '#destroy' do
    it 'discards the unfinished run' do
      run = create(:segmentation_run, work: work, user: owner, status: :ready)
      login_as owner
      delete run_path

      expect(response).to redirect_to(settings_path)
      expect(run.reload).to be_discarded
    end

    it 'leaves finished runs alone' do
      run = create(:segmentation_run, work: work, user: owner, status: :failed)
      login_as owner
      delete run_path

      expect(run.reload).to be_failed
    end
  end
end
