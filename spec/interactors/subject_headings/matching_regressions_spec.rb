require 'spec_helper'

describe 'Evidence-based LC matching', :subject_headings do
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:service) { SubjectHeadings::AuthorityLookup.new(cache: cache, sleeper: ->(_) { }) }
  let(:mads) { SubjectHeadings::AuthorityLookup::MADS }

  before do
    SubjectHeadings::AuthorityLookup::SOURCES.each do |source|
      stub_request(:get, "https://id.loc.gov/authorities/#{source}/suggest2/")
        .with(query: hash_including('count' => '20'))
        .to_return(body: { count: 0, hits: [] }.to_json)
    end
  end

  def record(label, source: 'subjects', id: 'sh123', variants: [])
    uri = "https://id.loc.gov/authorities/#{source}/#{id}"
    nodes = [{ '@id' => uri, "#{mads}authoritativeLabel" => [{ '@value' => label }],
      "#{mads}hasVariant" => variants.each_index.map { |i| { '@id' => "_:v#{i}" } } }]
    variants.each_with_index { |variant, i| nodes << { '@id' => "_:v#{i}", "#{mads}variantLabel" => [{ '@value' => variant }] } }
    stub_request(:get, "#{uri}.madsrdf_raw.jsonld").to_return(body: nodes.to_json)
    { 'aLabel' => label, 'uri' => uri }
  end

  def search(query, hits, source: 'subjects', mode: 'leftanchored')
    stub_request(:get, "https://id.loc.gov/authorities/#{source}/suggest2/")
      .with(query: { 'q' => query, 'count' => '20', 'searchtype' => mode })
      .to_return(body: { count: hits.size, hits: hits }.to_json)
  end

  def result(heading, uri: nil)
    SubjectHeadings::Report.result({ 'heading' => heading, 'uri' => uri }, service.call(heading, identifier: uri))
  end

  ['African Americans', 'Agricultural laborers', 'American Missionary Association'].each do |heading|
    it "prefers the authorized #{heading} label over narrower or subordinate search results" do
      exact = record(heading)
      related = { 'aLabel' => "#{heading}--Related organization or activity", 'uri' => 'https://id.loc.gov/authorities/subjects/sh456' }
      search(heading, [related, exact])
      matched = result(heading)
      expect(matched['result']).to eq('exact_match')
      expect(matched['suggested_heading']).to eq(heading)
      expect(matched['authority_type']).to eq('Subject')
    end
  end

  { 'Acquisition of property.' => 'Acquisition of property', 'Alcohol.' => 'Alcohol', 'Alabama.Governor' => 'Alabama. Governor' }.each do |heading, authorized|
    it "retries conservative formatting for #{heading}" do
      hit = record(authorized)
      search(authorized, [hit])
      matched = result(heading)
      expect(matched['heading']).to eq(heading)
      expect(matched['result']).to eq('formatting_suggestion')
      expect(matched['suggested_heading']).to eq(authorized)
    end
  end

  describe 'subdivided subject headings' do
    it 'discovers a full authority with spaces and preserves the uploaded punctuation and URI' do
      heading = 'Academic libraries--Oklahoma.'
      full = record('Academic libraries--Oklahoma')
      search('Academic libraries Oklahoma', [full.merge('aLabel' => 'Academic libraries Oklahoma')])
      expect(result(heading, uri: 'https://example.org/local')).to include(
        'heading' => heading, 'uri' => 'https://example.org/local', 'result' => 'formatting_suggestion',
        'suggested_heading' => full['aLabel'], 'suggested_uri' => full['uri'])
      expect(a_request(:get, /suggest2/).with(query: hash_including('q' => 'Academic libraries'))).not_to have_been_made
    end

    it 'preserves exact matches for literal subdivisions and normalizes separator spacing' do
      heading = 'Academic libraries--Oklahoma--Statistics'
      search(heading, [record(heading)])
      expect(result(heading)['result']).to eq('exact_match')
      expect(result('Academic libraries -- Oklahoma — Statistics.')['result']).to eq('formatting_suggestion')
      expect(a_request(:get, /suggest2/).with(query: hash_including('q' => 'Academic libraries Oklahoma Statistics'))).not_to have_been_made
    end

    it 'reports verified components without assigning a component URI to a constructed heading' do
      search('Academic libraries', [record('Academic libraries')])
      search('Oklahoma', [record('Oklahoma', source: 'names', id: 'n123')], source: 'names')
      search('Statistics', [record('Statistics', id: 'sh234')])
      search('Periodicals', [record('Periodicals', id: 'sh345')])
      matched = result('Academic libraries--Oklahoma--Statistics.')
      expect(matched['result']).to eq('all_components_matched')
      expect(matched['component_matches'].lines(chomp: true)).to eq([
        '1. Academic libraries (Subject, exact) https://id.loc.gov/authorities/subjects/sh123',
        '2. Oklahoma (Name, exact) https://id.loc.gov/authorities/names/n123',
        '3. Statistics (Subject, exact) https://id.loc.gov/authorities/subjects/sh234'
      ])
      expect(matched['rationale']).to include('3 of 3 components', 'Review the combined heading')
      expect(matched['suggested_heading']).to be_nil
      expect(matched['suggested_uri']).to be_nil

      partial = result('Academic libraries--Oklahoma--Stillwater--Periodicals.')
      expect(partial['result']).to eq('partial_component_match')
      expect(partial['component_matches'].lines(chomp: true)).to eq([
        '1. Academic libraries (Subject, exact) https://id.loc.gov/authorities/subjects/sh123',
        '2. Oklahoma (Name, exact) https://id.loc.gov/authorities/names/n123',
        '3. Stillwater (unverified)',
        '4. Periodicals (Subject, exact) https://id.loc.gov/authorities/subjects/sh345'
      ])
      expect(partial['rationale']).to include('3 of 4 components', 'Unverified components: Stillwater')
      expect(partial['suggested_uri']).to be_nil
      expect(a_request(:get, %r{subjects/suggest2/}).with(query: hash_including('q' => 'Academic libraries'))).to have_been_made.once
    end

    it 'lists verified alternatives per component and round-trips the original heading and URI' do
      heading = 'Old term--Maps.'
      supplied = record('Different heading', id: 'sh999')
      variant = record('Preferred term', variants: ['Old term'])
      search('Old term', [variant.merge('suggestLabel' => 'Old term')])
      subject = record('Maps.', id: 'sh234')
      unrelated = record('Atlases', id: 'sh345')
      search('Maps', [subject, subject, unrelated.merge('suggestLabel' => 'Maps')])
      genre = record('Maps', source: 'genreForms', id: 'gf123')
      search('Maps', [genre], source: 'genreForms')

      matched = result(heading, uri: supplied['uri'])
      expect(matched['result']).to eq('all_components_matched')
      expect(matched['rationale']).to include('2 of 2 components', 'Supplied identifier')
      csv = SubjectHeadings::Report.generate([matched])
      row = CSV.parse(csv.delete_prefix("\uFEFF"), headers: true).first
      expect(row['component_matches'].lines(chomp: true)).to eq([
        "1. Old term → Preferred term (Subject, variant) #{variant['uri']}",
        "2. Maps → Maps. (Subject, formatting) #{subject['uri']}",
        "2. Maps (Genre/form, exact) #{genre['uri']}"
      ])
      expect(row['suggested_heading']).to be_nil
      expect(row['suggested_uri']).to be_nil
      expect(SubjectHeadings::Import.parse(heading_upload(csv))).to eq([{ 'heading' => heading, 'uri' => supplied['uri'] }])
    end

    it 'bypasses cached component flags and count-only heading results' do
      heading = 'Academic libraries--Oklahoma.'
      key = Digest::SHA256.hexdigest([heading, nil].to_json)
      cache.write("subject-headings/loc/v3/#{key}", [{ 'evidence' => 'components', 'total' => 2, 'missing' => [] }])
      cache.write("subject-headings/component/v1/#{Digest::SHA256.hexdigest('Academic libraries')}", true)
      search('Academic libraries', [record('Academic libraries')])
      search('Oklahoma', [record('Oklahoma', id: 'sh456')])
      expect(result(heading)['component_matches']).to include('subjects/sh123', 'subjects/sh456')
    end

    it 'does not treat spaces, extra subdivisions or unverified hints as matching the full string' do
      search('Academic libraries Oklahoma', [record('Academic libraries Oklahoma'),
        record('Academic libraries--Oklahoma--Stillwater--History', id: 'sh456')])
      search('Academic libraries', [record('Different topic', id: 'sh789').merge('aLabel' => 'Academic libraries')])
      matched = result('Academic libraries--Oklahoma.')
      expect(matched['result']).to eq('possible_match')
      expect(matched['rationale']).to include('Related search results only')
      expect(matched['suggested_uri']).to be_nil
    end

    it 'propagates component lookup failures and rechecks them on retry' do
      search('Academic libraries', [record('Academic libraries')])
      stub_request(:get, %r{subjects/suggest2/}).with(query: hash_including('q' => 'Oklahoma')).to_timeout
      expect { result('Academic libraries--Oklahoma.') }.to raise_error(SubjectHeadings::AuthorityLookup::LookupError)
      search('Oklahoma', [record('Oklahoma', id: 'sh234')])
      expect(result('Academic libraries--Oklahoma.')['rationale']).to include('2 of 2 components')
    end

    it 'bounds component lookups while still checking long headings as a whole' do
      heading = (['Libraries'] + Array.new(8, 'Unknown')).join('--')
      expect(result(heading)['result']).to eq('no_match_found')
      expect(a_request(:get, /suggest2/).with(query: hash_including('q' => heading.tr('-', ' ').squeeze(' ')))).to have_been_made
      expect(a_request(:get, /suggest2/).with(query: hash_including('q' => 'Libraries'))).not_to have_been_made
    end

    it 'leaves an unrecognized constructed string unmatched and preserves single hyphens' do
      expect(result('Unknown term--Oklahoma.')['result']).to eq('no_match_found')
      expect(result('French-Canadian literature')['result']).to eq('no_match_found')
      expect(a_request(:get, /suggest2/).with(query: hash_including('q' => 'French Canadian literature'))).not_to have_been_made
    end
  end

  %w[Account\ books Abstracts].each do |heading|
    it "reports multiple authorities for #{heading} only with verified matching labels" do
      subject = record(heading)
      genre = record(heading, source: 'genreForms', id: 'gf123')
      search(heading, [subject])
      search(heading, [genre], source: 'genreForms')
      matched = result(heading)
      expect(matched['result']).to eq('multiple_authority_matches')
      expect(matched['authority_type']).to eq('Subject; Genre/form')
      expect(matched['suggested_uri']).to be_nil
      expect(matched['subject_candidates']).to include(subject['uri'])
      expect(matched['genre_form_candidates']).to include(genre['uri'])
      expect(matched['name_candidates']).to be_nil
      expect(matched['rationale']).to eq('Matching records found in both subject and genre/form vocabularies; review the records.')
    end
  end

  it 'does not make an unverified Alcorn suggestion into a documented name variant' do
    heading = 'Alcorn, James Lusk, 1816-1894'
    hit = record('Alcorn, James L., 1816-1894', source: 'names', id: 'n123')
    search(heading, [hit.merge('suggestLabel' => heading)], source: 'names')
    expect(result(heading)['result']).to eq('possible_match')
  end

  it 'recognizes Alcorn only when the authority graph explicitly records the variant' do
    heading = 'Alcorn, James Lusk, 1816-1894'
    hit = record('Alcorn, James L., 1816-1894', source: 'names', id: 'n123', variants: [heading])
    search(heading, [hit], source: 'names')
    expect(result(heading)).to include('result' => 'variant_match', 'authority_type' => 'Name')
  end

  it 'does not equate Aliens with loosely related keyword candidates' do
    hits = [record('Illegal immigration'), record('Noncitizens', id: 'sh456')]
    search('Aliens', hits, mode: 'keyword')
    matched = result('Aliens')
    expect(matched['result']).to eq('possible_match')
    expect(matched['suggested_uri']).to be_nil
    expect(matched['suggested_heading']).to be_nil
  end

  it 'can match Aliens when an authority explicitly establishes that variant' do
    hit = record('Noncitizens', variants: ['Aliens'])
    search('Aliens', [hit.merge('suggestLabel' => 'Aliens')], mode: 'keyword')
    expect(result('Aliens')['result']).to eq('variant_match')
  end

  it 'resolves an Alabama hit with a missing authorized-label hint through its authority record' do
    hit = record('Alabama', source: 'names', id: 'n123')
    search('Alabama', [hit.except('aLabel')], source: 'names')
    expect(result('Alabama')).to include('result' => 'possible_match', 'authority_type' => 'Name')
  end

  it 'reads the untagged authorized label when a record also lists vernacular script forms' do
    # Shape of the live names/n79027034 record: the root is not the first node and
    # authoritativeLabel holds "Alabama" plus language-tagged non-Latin forms.
    uri = 'https://id.loc.gov/authorities/names/n79027034'
    nodes = [
      { '@id' => '_:b1', "#{mads}elementValue" => [{ '@value' => 'AL' }] },
      { '@id' => uri, "#{mads}authoritativeLabel" => [
        { '@value' => 'Alabama' }, { '@language' => 'und-cyrl', '@value' => 'Алабама' }, { '@language' => 'ko-hang', '@value' => '앨라배마' }
      ], "#{mads}hasVariant" => [{ '@id' => '_:v1' }] },
      { '@id' => '_:v1', "#{mads}variantLabel" => [{ '@value' => 'State of Alabama' }] }
    ]
    stub_request(:get, "#{uri}.madsrdf_raw.jsonld").to_return(body: nodes.to_json)
    search('Alabama', [{ 'aLabel' => 'Alabama', 'uri' => uri }], source: 'names')
    hits = service.call('Alabama')
    expect(hits.first).to include('aLabel' => 'Alabama', 'authority_type' => 'Name')
    expect(hits.first['variants']).to contain_exactly('Алабама', '앨라배마', 'State of Alabama')
    expect(result('Alabama')).to include('result' => 'possible_match', 'suggested_uri' => uri)
  end

  it 'still rejects a record with more than one untagged authorized label' do
    hit = record('Alabama')
    search('Alabama', [hit])
    stub_request(:get, "#{hit['uri']}.madsrdf_raw.jsonld").to_return(body: [
      { '@id' => hit['uri'], "#{mads}authoritativeLabel" => [{ '@value' => 'Alabama' }, { '@value' => 'Alabama (State)' }] }
    ].to_json)
    expect { result('Alabama') }.to raise_error(SubjectHeadings::AuthorityLookup::LookupError, 'Authority response could not be processed.')
  end

  it 'never turns an unprocessable Alabama authority response into no match' do
    hit = record('Alabama')
    search('Alabama', [hit])
    stub_request(:get, "#{hit['uri']}.madsrdf_raw.jsonld").to_return(body: '{}')
    expect { result('Alabama') }.to raise_error(SubjectHeadings::AuthorityLookup::LookupError, 'Authority response could not be processed.')
  end

  it 'uses a supplied verified identifier to disambiguate without changing it' do
    hit = record('Account books', source: 'genreForms', id: 'gf123')
    expect(result('Account books', uri: hit['uri'])).to include('result' => 'exact_match', 'uri' => hit['uri'])
    expect(a_request(:get, /suggest2/)).not_to have_been_made
  end

  it 'reports a supplied-identifier mismatch while preserving both uploaded columns' do
    wrong = record('Alcohol', id: 'sh456')
    right = record('African Americans')
    search('African Americans', [right])
    expect(result('African Americans', uri: wrong['uri'])).to include('result' => 'exact_match', 'uri' => wrong['uri'])
    expect(result('African Americans', uri: wrong['uri'])['rationale']).to include('Supplied identifier identifies a different authority.')
  end
end
