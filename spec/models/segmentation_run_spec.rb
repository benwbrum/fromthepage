require 'spec_helper'

describe SegmentationRun do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:work) { create(:work, collection: create(:collection, owner_user_id: owner.id, works: []), owner_user_id: owner.id, pages: []) }
  let!(:pages) { [2, 1].map { |position| create(:page, work: work, position: position) } }
  let!(:run) { create(:segmentation_run, work: work, user: owner) }

  it 'lists its items in page order' do
    later = run.segmentation_items.create!(page: pages[0], title: 'Second')
    earlier = run.segmentation_items.create!(page: pages[1], title: 'First')

    expect(run.items).to eq([earlier, later])
  end

  it 'counts waiting and analyzing runs as active' do
    expect(described_class.active).to include(run)
    expect(run).to be_active

    run.update!(status: :ready)
    expect(described_class.active).not_to include(run)
    expect(run).not_to be_active
  end

  it 'counts ready runs as unfinished, but not failed or discarded ones' do
    expect(described_class::UNFINISHED_STATUSES).to eq(%w[waiting analyzing ready creating])

    run.update!(status: :ready)
    expect(described_class.unfinished).to include(run)
    expect(run).to be_unfinished

    run.update!(status: :failed)
    expect(described_class.unfinished).not_to include(run)
  end

  it 'moves to analyzing only from waiting' do
    expect(run.start_analyzing!).to be(true)
    expect(run.reload).to be_analyzing

    run.update!(status: :discarded)
    expect(run.start_analyzing!).to be(false)
    expect(run.reload).to be_discarded
  end

  it 'does not let a failure overwrite a discarded run' do
    run.update!(status: :discarded)

    expect(run.fail!('boom')).to be(false)
    expect(run.reload).to have_attributes(status: 'discarded', error_message: nil)
  end

  it 'checks the stored status, not a stale copy' do
    SegmentationRun.find(run.id).discard!

    expect(run.start_analyzing!).to be(false)
    expect(run).to be_discarded
  end

  describe '#notify_owner' do
    include ActiveJob::TestHelper

    it 'emails the owner about ready or failed runs, with the status it was sent for' do
      run.update!(status: :ready)

      expect { run.notify_owner }.to have_enqueued_mail(UserMailer, :segmentation_run_finished).with(run, 'ready')
    end

    it 'sends nothing for other statuses or a run without its work' do
      expect { run.notify_owner }.not_to have_enqueued_mail
      run.update!(status: :failed, work: nil)
      expect { run.notify_owner }.not_to have_enqueued_mail
    end
  end

  it 'discards unfinished runs only' do
    run.discard!
    expect(run.reload).to be_discarded

    run.update!(status: :failed)
    run.discard!
    expect(run.reload).to be_failed
  end

  it 'neither discards nor fails a run while its works are being created, and can reopen it for review' do
    run.update!(status: :creating)

    expect(run.discard!).to be(false)
    expect(run.fail!('boom')).to be(false)
    expect(run.reload).to be_creating

    expect(run.reopen_for_review!('Title is too short')).to be(true)
    expect(run.reload).to have_attributes(status: 'ready', error_message: 'Title is too short')
    expect(run.reopen_for_review!('again')).to be(false)
  end

  it 'keeps the run, without its work, when the work is deleted' do
    work.destroy

    expect(run.reload.work_id).to be_nil
  end

  it 'drops an item when its first page is deleted' do
    item = run.segmentation_items.create!(page: pages[0], title: 'Gone')

    pages[0].destroy
    expect(SegmentationItem.exists?(item.id)).to be(false)
  end
end
