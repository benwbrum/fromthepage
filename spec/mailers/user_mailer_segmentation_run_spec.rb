require 'spec_helper'

RSpec.describe UserMailer, type: :mailer do
  describe 'segmentation_run_finished' do
    let!(:owner) { create(:unique_user, :owner) }
    let!(:collection) { create(:collection, owner_user_id: owner.id, works: [], title: 'Court records') }
    let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, pages: [], title: 'Reel 50409') }
    let!(:run) { create(:segmentation_run, work: work, user: owner, status: :ready) }
    let(:settings_url) { "/#{owner.slug}/#{collection.slug}/#{work.slug}/ai_transcriptions/edit" }
    let(:review_url) { "/#{owner.slug}/#{collection.slug}/#{work.slug}/segmentation_run" }

    it 'tells the owner how many works were suggested and links to the review screen' do
      2.times { |n| run.segmentation_items.create!(page: create(:page, work: work, position: n + 1)) }
      mail = described_class.segmentation_run_finished(run, 'ready')

      expect(mail.to).to eq([owner.email])
      expect(mail.subject).to eq('Suggestions for splitting "Reel 50409" are ready')
      expect(mail.html_part.body.to_s).to include('We found 2 documents in &quot;Reel 50409&quot;', review_url, 'Review the suggestions')
      expect(mail.text_part.body.to_s).to include('We found 2 documents in "Reel 50409" in the collection "Court records"', review_url)
    end

    it 'sends nothing if the run moved on before the email went out' do
      run.update!(status: :discarded)

      expect(described_class.segmentation_run_finished(run, 'ready').message).to be_a(ActionMailer::Base::NullMail)
    end

    it 'sends nothing if the work was deleted before the email went out' do
      run.update!(work: nil)

      expect(described_class.segmentation_run_finished(run, 'ready').message).to be_a(ActionMailer::Base::NullMail)
    end

    it 'tells the owner when the run failed' do
      run.update!(status: :failed, error_message: 'boom')
      mail = described_class.segmentation_run_finished(run, 'failed')

      expect(mail.subject).to eq('Splitting "Reel 50409" failed')
      expect(mail.text_part.body.to_s).to include("We couldn't find the document breaks in \"Reel 50409\"", settings_url)
    end
  end
end
