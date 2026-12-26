require 'spec_helper'

RSpec.describe SitemapController, type: :request do
  around do |example|
    DatabaseCleaner.cleaning do
      # Each sitemap returns at most 1,000 entries. Keep earlier examples off the first page.
      Collection.unrestricted.update_all(visibility: :private)
      example.run
    end
  end

  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner: owner, is_active: true, visibility: :public) }
  let!(:work) { create(:work, collection: collection) }
  let!(:page) { create(:page, work: work, status: 'transcribed') }

  # Each sitemap file lists 1000 records in id order, and other specs leave their records in the test DB,
  # so ask for the batch that starts at this spec's own records instead of the first one
  let(:listed_visibility) { { collections: { visibility: [:public, :read_only] } } }
  let(:collection_offset) do
    Collection.where(visibility: [:public, :read_only]).where(id: ...collection.id).count
  end
  let(:work_offset) do
    Work.joins(:collection).where(listed_visibility).where(works: { id: ...work.id }).count
  end
  let(:page_offset) do
    Page.joins(work: :collection).where(listed_visibility).where.not(status: ['blank', 'new'])
        .where(pages: { id: ...page.id }).count
  end

  describe "GET /sitemap.xml" do
    it "returns valid XML sitemap index" do
      get "/sitemap.xml"

      expect(response).to have_http_status(:success)
      expect(response.content_type).to include("application/xml")

      # Parse XML to validate structure
      doc = Nokogiri::XML(response.body)

      # Check for sitemapindex element with or without namespace
      sitemapindex = doc.at_xpath("//sitemapindex") || doc.at_xpath("//*[local-name()='sitemapindex']")
      expect(sitemapindex).to be_present

      # Check for sitemap elements
      sitemaps = doc.xpath("//sitemap")
      sitemaps = doc.xpath("//*[local-name()='sitemap']") if sitemaps.empty?
      expect(sitemaps.count).to eq(3) # collections, works, pages
    end
  end

  describe "GET /sitemap_collections.xml" do
    it "returns collections sitemap with correct URLs" do
      get "/sitemap_collections.xml", params: { offset: collection_offset }

      expect(response).to have_http_status(:success)
      expect(response.content_type).to include("application/xml")

      doc = Nokogiri::XML(response.body)

      # Handle both with and without namespace
      url_locs = doc.xpath("//url/loc")
      url_locs = doc.xpath("//*[local-name()='url']/*[local-name()='loc']") if url_locs.empty?

      urls = url_locs.map(&:text)

      expected_url = "#{request.protocol}#{request.host_with_port}/#{owner.slug}/#{collection.slug}"
      expect(urls).to include(expected_url)
    end
  end

  describe "GET /sitemap_works.xml" do
    it "returns works sitemap with correct URLs" do
      get "/sitemap_works.xml", params: { offset: work_offset }

      expect(response).to have_http_status(:success)
      expect(response.content_type).to include("application/xml")

      doc = Nokogiri::XML(response.body)

      # Handle both with and without namespace
      url_locs = doc.xpath("//url/loc")
      url_locs = doc.xpath("//*[local-name()='url']/*[local-name()='loc']") if url_locs.empty?

      urls = url_locs.map(&:text)

      expected_url = "#{request.protocol}#{request.host_with_port}/#{owner.slug}/#{collection.slug}/#{work.slug}"
      expect(urls).to include(expected_url)
    end
  end

  describe "GET /sitemap_pages.xml" do
    it "returns pages sitemap with correct URLs" do
      get "/sitemap_pages.xml", params: { offset: page_offset }

      expect(response).to have_http_status(:success)
      expect(response.content_type).to include("application/xml")

      doc = Nokogiri::XML(response.body)

      # Handle both with and without namespace
      url_locs = doc.xpath("//url/loc")
      url_locs = doc.xpath("//*[local-name()='url']/*[local-name()='loc']") if url_locs.empty?

      urls = url_locs.map(&:text)

      expected_url = "#{request.protocol}#{request.host_with_port}/#{owner.slug}/#{collection.slug}/#{work.slug}/display/#{page.id}"
      expect(urls).to include(expected_url)
    end
  end

  describe "restricted collections" do
    it "excludes restricted collections from sitemap" do
      restricted_collection = create(:collection, owner: owner, is_active: true, visibility: :private)

      get "/sitemap_collections.xml", params: { offset: collection_offset }

      doc = Nokogiri::XML(response.body)

      # Handle both with and without namespace
      url_locs = doc.xpath("//url/loc")
      url_locs = doc.xpath("//*[local-name()='url']/*[local-name()='loc']") if url_locs.empty?

      urls = url_locs.map(&:text)

      restricted_url = "#{request.protocol}#{request.host_with_port}/#{owner.slug}/#{restricted_collection.slug}"
      expect(urls).not_to include(restricted_url)
    end
  end

  describe "blank and new pages" do
    it "excludes blank pages from sitemap" do
      blank_page = create(:page, work: work, status: 'blank')

      get "/sitemap_pages.xml", params: { offset: page_offset }

      doc = Nokogiri::XML(response.body)

      # Handle both with and without namespace
      url_locs = doc.xpath("//url/loc")
      url_locs = doc.xpath("//*[local-name()='url']/*[local-name()='loc']") if url_locs.empty?

      urls = url_locs.map(&:text)

      blank_url = "#{request.protocol}#{request.host_with_port}/#{owner.slug}/#{collection.slug}/#{work.slug}/display/#{blank_page.id}"
      expect(urls).not_to include(blank_url)
    end

    it "excludes new status pages from sitemap" do
      new_page = create(:page, work: work, status: 'new')

      get "/sitemap_pages.xml", params: { offset: page_offset }

      doc = Nokogiri::XML(response.body)

      # Handle both with and without namespace
      url_locs = doc.xpath("//url/loc")
      url_locs = doc.xpath("//*[local-name()='url']/*[local-name()='loc']") if url_locs.empty?

      urls = url_locs.map(&:text)

      new_url = "#{request.protocol}#{request.host_with_port}/#{owner.slug}/#{collection.slug}/#{work.slug}/display/#{new_page.id}"
      expect(urls).not_to include(new_url)
    end
  end
end
