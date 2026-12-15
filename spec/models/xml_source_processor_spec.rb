require 'spec_helper'

SOURCE_TEXT = "With an [[Old Subject|old subject]] and a short [[Old Subject]]. With a [[New Text Link|new links]] and a [[New Short Text Link]]"
EXPECTED_XML = <<EOF.chomp
<?xml version='1.0' encoding='UTF-8'?>#{'    '}
      <page>
        <p>With an <link link_id='1' target_id='1' target_title='Old Subject'>old subject</link> and a short <link link_id='2' target_id='1' target_title='Old Subject'>Old Subject</link>. With a <link link_id='3' target_id='2' target_title='New Text Link'>new links</link> and a <link link_id='4' target_id='3' target_title='New Short Text Link'>New Short Text Link</link></p>
      </page>
EOF

EXPECTED_XML_DISABLED = <<EOF.chomp
<?xml version='1.0' encoding='UTF-8'?>#{'    '}
      <page>
        <p>With an [[Old Subject|old subject]] and a short [[Old Subject]]. With a [[New Text Link|new links]] and a [[New Short Text Link]]</p>
      </page>
EOF

SOURCE_TEXT_ILLEGAL_CHARS = "\fWith a lo\vad of illegal \u000C charac\u0014ters and a tab\t"
EXPECTED_XML_ILLEGAL_CHARS = <<EOF.chomp
<?xml version='1.0' encoding='UTF-8'?>#{'    '}
      <page>
        <p> With a lo ad of illegal   charac ters and a tab\t</p>
      </page>
EOF

RSpec.describe XmlSourceProcessor, type: :model do
  describe '#wiki_to_xml' do
  before :each do
    DatabaseCleaner.clean_with(:truncation)
  end

  let(:collection) { create(:collection) }
  let(:work)      { create(:work, collection: collection) }
  let(:page)      { create(:page, work: work, source_text: SOURCE_TEXT) }
  let(:old_link)  { build_stubbed(:article, title: 'Old Subject', collection: collection) }

    context 'subject linking not disabled (default)' do
      it 'builds the xml document' do
        expect(work.collection).to eq(collection)
        xml = page.wiki_to_xml(page, Page::TEXT_TYPE::TRANSCRIPTION)
        expect(Article.all.count).to eq(3)
        expect(PageArticleLink.all.count).to eq(4)
        expect(xml).to eq(EXPECTED_XML)
      end
    end
    context 'subject linking disabled' do
      it 'builds the xml document' do
        collection.subjects_disabled = true

        xml = page.wiki_to_xml(page, Page::TEXT_TYPE::TRANSCRIPTION)
        expect(xml).to eq(EXPECTED_XML_DISABLED)
        expect(Article.all.count).to eq(0)
        expect(PageArticleLink.all.count).to eq(0)
      end
    end

    context 'with wiki heading markup containing a wiki link' do
      let(:page) { create(:page, work: work, source_text: '==[[Alexander A. S. Garrotte]]==') }

      it 'converts the line to an entryHeading and preserves the linked title' do
        xml = page.wiki_to_xml(page, Page::TEXT_TYPE::TRANSCRIPTION)
        doc = REXML::Document.new(xml)
        heading = doc.elements['//entryHeading']

        expect(heading).to be_present
        expect(heading.attributes['title']).to eq('Alexander A. S. Garrotte')
        expect(heading.attributes['depth']).to eq('2')
        expect(heading.elements['link']).to be_present
      end
    end
  end
  describe 'case-insensitive subject linking' do
    before { DatabaseCleaner.clean_with(:truncation) }

    let(:collection) { create(:collection) }
    let(:work) { create(:work, collection: collection) }
    let(:page) { create(:page, work: work) }
    let(:source) { '[[William Warner]] and [[WILLIAM WARNER|Mr. Warner]]' }

    it 'saves a transcription using the existing subject and preserves the transcribed text' do
      article = create(:article, collection: collection, title: 'William WArner')
      article.article_versions.update_all(created_on: 2.hours.ago)

      expect { page.update!(source_text: source) }.not_to change(Article, :count)

      expect(page.reload.source_text).to eq(source)
      expect(page.page_article_links.reload.pluck(:article_id)).to eq([article.id, article.id])
      expect(page.page_article_links.reload.pluck(:display_text)).to eq(['William Warner', 'Mr. Warner'])
      links = REXML::Document.new(page.xml_text).get_elements('//link')
      expect(links.map { |link| link.attributes['target_id'] }).to eq([article.id.to_s] * 2)
      expect(links.map(&:text)).to eq(['William Warner', 'Mr. Warner'])
      expect(article.reload.title).to eq('William WArner')
    end

    it 'reuses a subject created earlier in the same save' do
      expect { page.update!(source_text: source) }.to change(Article, :count).by(1)

      article = collection.articles.find_by!(title: 'William Warner')
      expect(page.page_article_links.reload.pluck(:article_id)).to eq([article.id, article.id])
      expect(page.page_article_links.reload.pluck(:display_text)).to eq(['William Warner', 'Mr. Warner'])
    end

    it 'keeps subject matching scoped to the collection' do
      other_article = create(:article, collection: create(:collection), title: 'William WArner')

      expect { page.update!(source_text: '[[William Warner]]') }.to change(Article, :count).by(1)

      link = page.page_article_links.reload.first
      expect(link.article.collection_id).to eq(collection.id)
      expect(link.article_id).not_to eq(other_article.id)
    end

    it 'also reuses the subject when saving a translation' do
      article = create(:article, collection: collection, title: 'William WArner')
      article.article_versions.update_all(created_on: 2.hours.ago)

      expect { page.update!(source_translation: source) }.not_to change(Article, :count)

      expect(page.reload.source_translation).to eq(source)
      expect(page.page_article_links.reload.pluck(:article_id)).to eq([article.id, article.id])
      expect(page.page_article_links.reload.pluck(:text_type)).to eq([Page::TEXT_TYPE::TRANSLATION] * 2)
    end

    it 'does not create articles or links in preview mode' do
      create(:article, collection: collection, title: 'William WArner')
      page.source_text = source
      xml = nil

      expect do
        expect do
          xml = page.wiki_to_xml(page, Page::TEXT_TYPE::TRANSCRIPTION, true)
        end.not_to change(Article, :count)
      end.not_to change(PageArticleLink, :count)

      expect(REXML::Document.new(xml).get_elements('//link').map(&:text)).to eq(['William Warner', 'Mr. Warner'])
    end

    it 'prefers an exact match when historical case variants exist' do
      article = create(:article, collection: collection, title: 'William Warner')
      legacy_article = build(:article, collection: collection, title: 'William WArner')
      legacy_article.save!(validate: false)

      page.update!(source_text: '[[William Warner]]')

      expect(page.page_article_links.reload.pluck(:article_id)).to eq([article.id])
    end

    it 'still matches historical titles with surrounding whitespace' do
      article = create(:article, collection: collection, title: 'William WArner')
      article.update_column(:title, ' William WArner ')
      article.article_versions.update_all(created_on: 2.hours.ago)

      expect { page.update!(source_text: '[[William Warner]]') }.not_to change(Article, :count)

      expect(page.page_article_links.reload.pluck(:article_id)).to eq([article.id])
    end
  end

  describe '#valid_xml_from_source' do
    let(:collection) { build_stubbed(:collection) }
    let(:work)      { build_stubbed(:work, collection: collection) }
    let(:page)      { build_stubbed(:page, work: work, source_text: SOURCE_TEXT_ILLEGAL_CHARS) }

    it 'builds the xml document' do
      expect(work.collection).to eq(collection)
      xml = page.wiki_to_xml(page, Page::TEXT_TYPE::TRANSCRIPTION)
      expect(xml).to eq(EXPECTED_XML_ILLEGAL_CHARS)
    end
  end
  describe '#rename_article_links' do
    let(:page_full_link) do
      build_stubbed(
        :page, source_text: '[[Old Title|old title verbatim]]',
              source_translation: '[[Old Translation|old translation verbatim]]'
      )
    end
    let(:page_short_link) do
      build_stubbed(:page, source_text: '[[Old Title]]')
    end

    let(:page_full_link_newline) do
      build_stubbed(:page, source_text: "[[Old\nTitle|old title\nverbatim]]")
    end
    let(:page_short_link_newline) do
      build_stubbed(:page, source_text: "[[Old\nTitle]]")
    end
    let(:page_multilink) do
      build_stubbed(:page, source_text: "[[Old Title]][[Unchanged]]")
    end
    let(:page_full_link_paren) do
      build_stubbed(:page, source_text: "[[Old Title (Parenthetical)|old title parenthetical]]")
    end

    it 'should rename links in the format [[Title|verbatim]]' do
      expected = '[[New Title|old title verbatim]]'
      page_full_link.rename_article_links('Old Title', 'New Title')
      expect(page_full_link.source_text).to eq(expected)
    end

    it 'should rename links in the format [[Title]]' do
      expected = '[[New Title|Old Title]]'
      page_short_link.rename_article_links('Old Title', 'New Title')
      expect(page_short_link.source_text).to eq(expected)
    end

    it 'should rename links that contained newlines like [[Old Title| old title\nverbatim]]' do
      expected = "[[New Title|old title\nverbatim]]"
      page_full_link_newline.rename_article_links('Old Title', 'New Title')
      expect(page_full_link_newline.source_text).to eq(expected)
    end

    it 'should rename links that contained newlines like [[New\nline]]' do
      # Titles are always sanitized in their canonical form, so the search
      # 'Old Title' will always use ' ' rather than '\n'.
      expected = "[[New Title|Old\nTitle]]"
      page_short_link_newline.rename_article_links('Old Title', 'New Title')
      expect(page_short_link_newline.source_text).to eq(expected)
    end

    it 'should rename links that contained parentheses [[Old Title (Parenthetical)| old title parenthetical]]' do
      expected = "[[New Title|old title parenthetical]]"
      page_full_link_paren.rename_article_links('Old Title (Parenthetical)', 'New Title')
      expect(page_full_link_paren.source_text).to eq(expected)
    end


    it 'should rename links in both transcription and translation texts' do
      expected = '[[New Translation|old translation verbatim]]'
      page_full_link.rename_article_links('Old Translation', 'New Translation')
      expect(page_full_link.source_translation).to eq(expected)
    end
    it 'should only change links containing Old Title' do
      expected = '[[New Title|Old Title]][[Unchanged]]'
      page_multilink.rename_article_links('Old Title', 'New Title')
      expect(page_multilink.source_text).to eq(expected)
    end

    # #5776: the subject title is the link target without its tags
    context 'when the link target has formatting tags' do
      let(:formatted) { '<hi rend="underline">Lt</hi> Taunt' }

      it 'renames [[<tag>Title</tag>]] and keeps the formatted text as the display text' do
        page = build_stubbed(:page, source_text: "Met [[#{formatted}]] today")
        page.rename_article_links('Lt Taunt', 'Taunt')
        expect(page.source_text).to eq("Met [[Taunt|#{formatted}]] today")
      end

      it 'renames [[<tag>Title</tag>|Display]]' do
        page = build_stubbed(:page, source_text: "[[#{formatted}|the Lieutenant]]")
        page.rename_article_links('Lt Taunt', 'Taunt')
        expect(page.source_text).to eq('[[Taunt|the Lieutenant]]')
      end

      it 'unlinks it and keeps the formatted text' do
        page = build_stubbed(:page, source_text: "Met [[#{formatted}]] today")
        page.rename_article_links('Lt Taunt', '')
        expect(page.source_text).to eq("Met #{formatted} today")
      end
    end

    # A target is not trimmed when it becomes a title, so these are different subjects
    it 'does not treat a target with a leading space as the same subject' do
      page = build_stubbed(:page, source_text: '[[ Old Title]] and [[Old Title]]')
      page.rename_article_links('Old Title', 'New Title')
      expect(page.source_text).to eq('[[ Old Title]] and [[New Title|Old Title]]')

      page = build_stubbed(:page, source_text: '[[ Old Title]] and [[Old Title]]')
      page.rename_article_links(' Old Title', 'New Title')
      expect(page.source_text).to eq('[[New Title| Old Title]] and [[Old Title]]')
    end

    it 'matches a title containing a double quote, which is stored as &quot;' do
      page = build_stubbed(:page, source_text: '[["Big" Jim]]')
      page.rename_article_links('&quot;Big&quot; Jim', 'Jim')
      expect(page.source_text).to eq('[[Jim|"Big" Jim]]')
    end
  end

  describe 'validation' do
    before :each do
      DatabaseCleaner.clean_with(:truncation)
    end

    let(:collection) { create(:collection) }
    let(:work) { create(:work, collection: collection) }

    # Text with unbalanced brackets that would normally cause validation errors
    let(:problematic_text) { 'MEDBREY[[SIC] and other [[ unbalanced brackets' }

    context 'regular collections' do
      let(:page) { build(:page, work: work, source_text: problematic_text) }

      it 'should validate subject linking syntax and add errors' do
        page.validate_source
        expect(page.errors).not_to be_empty
        expect(page.errors[:base]).to include(match(/Subject Linking Error/))
      end
    end

    context 'field-based collections' do
      let(:field_based_collection) { create(:collection, field_based: true) }
      let(:field_based_work) { create(:work, collection: field_based_collection) }
      let(:field_based_page) { build(:page, work: field_based_work, source_text: problematic_text) }

      it 'should skip subject linking validation' do
        field_based_page.validate_source
        expect(field_based_page.errors).to be_empty
      end
    end

    context 'collections with subjects disabled' do
      let(:subjects_disabled_collection) { create(:collection, subjects_disabled: true) }
      let(:subjects_disabled_work) { create(:work, collection: subjects_disabled_collection) }
      let(:subjects_disabled_page) { build(:page, work: subjects_disabled_work, source_text: problematic_text) }

      it 'should skip subject linking validation' do
        subjects_disabled_page.validate_source
        expect(subjects_disabled_page.errors).to be_empty
      end
    end

    context 'translation validation' do
      let(:field_based_collection) { create(:collection, field_based: true) }
      let(:field_based_work) { create(:work, collection: field_based_collection) }
      let(:field_based_page) { build(:page, work: field_based_work, source_translation: problematic_text) }

      it 'should skip subject linking validation for translations in field-based collections' do
        field_based_page.validate_source_translation
        expect(field_based_page.errors).to be_empty
      end
    end
  end

  describe '#process_initial_whitespace' do
    let(:collection) { build_stubbed(:collection) }
    let(:work) { build_stubbed(:work, collection: collection) }
    let(:page) { build_stubbed(:page, work: work) }

    it 'should convert leading spaces at the beginning of text to indent elements' do
      text = "   This has three leading spaces"
      result = page.process_initial_whitespace(text)
      expect(result).to eq('<indent spaces="3"/>This has three leading spaces')
    end

    it 'should convert leading spaces after newlines to indent elements' do
      text = "First line\n  Second line with 2 spaces\n    Third line with 4 spaces"
      result = page.process_initial_whitespace(text)
      expect(result).to eq("First line\n<indent spaces=\"2\"/>Second line with 2 spaces\n<indent spaces=\"4\"/>Third line with 4 spaces")
    end

    it 'should handle text with no leading spaces' do
      text = "No leading spaces\nAlso no leading spaces"
      result = page.process_initial_whitespace(text)
      expect(result).to eq("No leading spaces\nAlso no leading spaces")
    end

    it 'should handle mixed lines with and without leading spaces' do
      text = "First line\n  Indented\nNot indented\n    More indent"
      result = page.process_initial_whitespace(text)
      expect(result).to eq("First line\n<indent spaces=\"2\"/>Indented\nNot indented\n<indent spaces=\"4\"/>More indent")
    end

    it 'should handle CRLF line endings' do
      text = "First line\r\n  Second line"
      result = page.process_initial_whitespace(text)
      expect(result).to eq("First line\r\n<indent spaces=\"2\"/>Second line")
    end

    it 'should handle single spaces' do
      text = "Line one\n Line two"
      result = page.process_initial_whitespace(text)
      expect(result).to eq("Line one\n<indent spaces=\"1\"/>Line two")
    end

    it 'should not affect spaces in the middle of lines' do
      text = "Word   with   spaces"
      result = page.process_initial_whitespace(text)
      expect(result).to eq("Word   with   spaces")
    end
  end

  describe '#process_linewise_markup table processing' do
    let(:collection) { build_stubbed(:collection) }
    let(:work) { build_stubbed(:work, collection: collection) }
    let(:page) { build_stubbed(:page, work: work) }

    it 'should handle tables with initial blank cells' do
      table_text = <<~TABLE
        Title | Author | Publisher
        --- | --- | ---
         | Steam and the Steam Engine | Crosby Lockwood & Co.
        Book Title | John Author | Some Publisher
      TABLE

      page.source_text = table_text
      result = page.process_linewise_markup(table_text)

      # The result should contain a table with an empty first cell in the first data row
      expect(result).to include('<table class="tabular">')
      expect(result).to include('<th>Title</th>')
      expect(result).to include('<th>Author</th>')
      expect(result).to include('<th>Publisher</th>')

      # Most importantly, the first data row should have an empty first cell
      expect(result).to include('<td></td> <td>Steam and the Steam Engine</td>')
      expect(result).to include('<td>Crosby Lockwood & Co.</td>')
    end

    it 'should handle single row table starting with blank cell' do
      table_text = " | Steam and the Steam Engine | Crosby Lockwood & Co.\n"

      page.source_text = table_text
      result = page.process_linewise_markup(table_text)

      # Should create a table with empty first header
      expect(result).to include('<table class="tabular">')
      expect(result).to include('<th></th>')
      expect(result).to include('<th>Steam and the Steam Engine</th>')
      expect(result).to include('<th>Crosby Lockwood & Co.</th>')
    end

    it 'should handle multiple initial blank cells' do
      table_text = " | | Third Column\n"

      page.source_text = table_text
      result = page.process_linewise_markup(table_text)

      # Should create a table with empty first and second headers
      expect(result).to include('<table class="tabular">')
      expect(result).to include('<th></th> <th></th>')
      expect(result).to include('<th>Third Column</th>')
    end

    it 'should preserve existing behavior for tables starting with pipe' do
      table_text = "| First | Second | Third\n"

      page.source_text = table_text
      result = page.process_linewise_markup(table_text)

      # Should work as before
      expect(result).to include('<table class="tabular">')
      expect(result).to include('<th>First</th>')
      expect(result).to include('<th>Second</th>')
      expect(result).to include('<th>Third</th>')
    end
  end
end
