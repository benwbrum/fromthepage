require 'spec_helper'

describe Article do
  describe 'bibliography XML validation' do
    around { |example| DatabaseCleaner.cleaning { example.run } }

    it 'normalizes pasted attribute quotes, bare ampersands and line breaks on save' do
      article = create(:article, bibliography: '<hi rend=”italic”>Census</hi>, Towns, &c.<lb></lb>')
      expect(article.reload.bibliography).to eq('<hi rend="italic">Census</hi>, Towns, &amp;c.<lb/>')
    end

    it 'rejects an unbalanced tag' do
      article = build(:article, bibliography: '<hi>Unclosed citation')
      expect(article).not_to be_valid
      expect(article.errors[:bibliography].join).to include('contains invalid XML')
    end

    it 'allows unrelated edits to legacy invalid bibliographies' do
      article = create(:article)
      article.update_column(:bibliography, '<hi>Legacy citation')
      expect(article.update(short_summary: 'Updated summary')).to be true
      expect(article.reload.bibliography).to eq('<hi>Legacy citation')
    end

    it 'allows an empty bibliography' do
      expect(build(:article, bibliography: '')).to be_valid
    end
  end

  describe '#possible_duplicates' do
    let(:owner) { create(:unique_user, :owner) }
    let(:collection) { create(:collection, owner_user_id: owner.id) }

    def make_article(title)
      create(:article, title: title, collection: collection)
    end

    context 'with a name containing short initials (e.g. "F. R. Calvert")' do
      it 'does not return false positives from single-letter initials' do
        subject_article = make_article('F. R. Calvert')
        calvert_george  = make_article('Calvert, George')
        smith_robert    = make_article('Smith, Robert')

        duplicates = subject_article.possible_duplicates

        expect(duplicates).to include(calvert_george)
        expect(duplicates).not_to include(smith_robert)
      end
    end

    context 'when the title contains a short abbreviation like "Fr." (2 chars)' do
      it 'does not match articles that only share the short abbreviation as a substring' do
        # "Fr. Calvert" - old algorithm searched for "Fr" which matched
        # "Frederick", "Alfred", etc. via LIKE '%Fr%'
        subject_article = make_article('Fr. Calvert')
        # These should NOT be duplicates – they only contain "Fr" as a substring
        frederick_smith  = make_article('Frederick Smith')
        alfred_johnson   = make_article('Alfred Johnson')
        # This SHOULD be a duplicate – it shares the significant word "Calvert"
        calvert_george   = make_article('Calvert, George')

        duplicates = subject_article.possible_duplicates

        expect(duplicates).to include(calvert_george)
        expect(duplicates).not_to include(frederick_smith)
        expect(duplicates).not_to include(alfred_johnson)
      end
    end

    context 'when two articles share a meaningful word' do
      it 'finds articles that contain the shared word as a whole word' do
        subject_article = make_article('John Smith')
        smith_mary      = make_article('Smith, Mary')
        john_calvert    = make_article('John Calvert')

        duplicates = subject_article.possible_duplicates

        expect(duplicates).to include(smith_mary)
        expect(duplicates).to include(john_calvert)
      end
    end

    context 'when another article only shares the word as a substring' do
      it 'does not return the article as a duplicate (whole-word matching)' do
        subject_article = make_article('John Smith')
        # "Smithson" contains "Smith" as a substring but not as a whole word
        smithson_william = make_article('Smithson, William')

        duplicates = subject_article.possible_duplicates

        expect(duplicates).not_to include(smithson_william)
      end
    end

    context 'when the title has no words with 4 or more alphabetic characters' do
      it 'returns an empty list' do
        subject_article = make_article('J. R. B.')
        other_article = make_article('Some Random Article Title')

        duplicates = subject_article.possible_duplicates

        expect(duplicates).to be_empty
        expect(duplicates).not_to include(other_article)
      end
    end

    context 'when articles are in different collections' do
      it 'does not return articles from a different collection' do
        other_collection = create(:collection, owner_user_id: owner.id)
        subject_article = make_article('John Smith')
        other_coll_article = create(:article, title: 'John Smith', collection: other_collection)

        expect(subject_article.possible_duplicates).not_to include(other_coll_article)
      end
    end

    context 'when articles share multiple words' do
      it 'returns articles sharing multiple words before single-word matches' do
        subject_article    = make_article('Frederick Calvert')
        both_words         = make_article('Calvert, Frederick')
        only_calvert       = make_article('Calvert, George')
        only_frederick     = make_article('Frederick Smith')

        duplicates = subject_article.possible_duplicates

        expect(duplicates).to include(both_words)
        expect(duplicates).to include(only_calvert)
        expect(duplicates).to include(only_frederick)
        # The article sharing both words should appear first (higher priority).
        # The include assertions above guarantee non-nil index lookups below.
        both_words_idx     = duplicates.index(both_words)
        only_calvert_idx   = duplicates.index(only_calvert)
        only_frederick_idx = duplicates.index(only_frederick)
        expect(both_words_idx).to be < only_calvert_idx
        expect(both_words_idx).to be < only_frederick_idx
      end
    end
  end

  describe 'validations' do
    let(:collection) { create(:collection) }

    it 'prevents duplicate titles in the same collection without relying on a database constraint' do
      create(:article, collection: collection, title: 'John Smith')

      duplicate = build(:article, collection: collection, title: 'john smith')

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:title]).to include('has already been used in this collection')
    end

    it 'allows the same title in different collections' do
      create(:article, collection: collection, title: 'John Smith')

      expect(build(:article, collection: create(:collection), title: 'John Smith')).to be_valid
    end
  end
end
