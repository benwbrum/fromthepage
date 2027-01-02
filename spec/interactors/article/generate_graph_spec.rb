require 'spec_helper'

describe Article::GenerateGraph do
  let(:owner) { create(:unique_user, :owner) }
  let(:collection) { create(:collection, owner_user_id: owner.id) }
  let(:article) { create(:article, collection: collection) }

  def interactor(min_rank: nil)
    described_class.new(article: article, min_rank: min_rank).tap do |graph|
      # neato isn't installed in CI; the attachments only need to exist
      allow(graph).to receive(:system).and_return(true)
    end
  end

  # 50 subjects linked once and 1 linked twice, so the default reduction drops the 50
  def stub_article_links
    links = (1..50).map { |i| { 'link_count' => 1, 'title' => "Once #{i}", 'article_id' => 100_000 + i } }
    links << { 'link_count' => 2, 'title' => 'Twice', 'article_id' => 200_000 }
    allow(Article.connection).to receive(:select_all).and_wrap_original do |original, sql, *args, **options|
      sql.to_s.include?('to_links') ? links : original.call(sql, *args, **options)
    end
  end

  def rendered_min_rank
    min_rank = nil
    allow(ApplicationController).to receive(:render).and_wrap_original do |original, **options|
      min_rank = options.dig(:locals, :min_rank)
      original.call(**options)
    end
    yield
    min_rank
  end

  it 'attaches the graph and its map' do
    result = interactor.call

    expect(result.success?).to be(true), result.full_errors.inspect
    expect(article.reload.graph_attachment).to be_attached
    expect(article.map_attachment).to be_attached
  end

  describe 'min_rank' do
    before { stub_article_links }

    it 'drops the least-linked subjects when none is given' do
      expect(rendered_min_rank { interactor.call }).to eq(2)
    end

    it 'keeps the one that was given' do
      expect(rendered_min_rank { interactor(min_rank: '1').call }).to eq(1)
    end
  end

  it 'does not draw the graph again when another request attached it while this one waited' do
    expect(article.graph_attachment).not_to be_attached # caches the missing attachment
    other_copy = Article.find(article.id)
    other_copy.graph_attachment.attach(io: StringIO.new('png'), filename: 'graph.png')
    other_copy.map_attachment.attach(io: StringIO.new('<map></map>'), filename: 'graph.map')
    graph = interactor
    expect(ApplicationController).not_to receive(:render)

    expect(graph.call.success?).to be(true)
  end

  it 'fails when the lock times out' do
    allow(Article).to receive(:with_advisory_lock_result)
      .and_return(WithAdvisoryLock::Result.new(lock_was_acquired: false))

    result = interactor.call

    expect(result.success?).to be(false)
    expect(result.full_errors).to be_a(WithAdvisoryLock::FailedToAcquireLock)
    expect(article.reload.graph_attachment).not_to be_attached
  end
end
