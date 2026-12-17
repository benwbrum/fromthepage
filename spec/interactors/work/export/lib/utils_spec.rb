require 'spec_helper'

describe Work::Export::Lib::Utils do
  describe '.latex_escape' do
    it 'escapes standard LaTeX special characters' do
      expect(described_class.latex_escape('100% & more')).to eq('100\\% \\& more')
    end

    it 'strips U+2060 WORD JOINER characters' do
      text_with_wj = "NO COPYRIGHT\u{2060} - UNITED STATES"
      expect(described_class.latex_escape(text_with_wj)).to eq('NO COPYRIGHT - UNITED STATES')
    end

    it 'strips U+200B ZERO WIDTH SPACE characters' do
      text_with_zwsp = "hello\u{200B}world"
      expect(described_class.latex_escape(text_with_zwsp)).to eq('helloworld')
    end

    it 'strips U+200C ZERO WIDTH NON-JOINER characters' do
      text_with_zwnj = "hello\u{200C}world"
      expect(described_class.latex_escape(text_with_zwnj)).to eq('helloworld')
    end

    it 'strips U+200D ZERO WIDTH JOINER characters' do
      text_with_zwj = "hello\u{200D}world"
      expect(described_class.latex_escape(text_with_zwj)).to eq('helloworld')
    end

    it 'strips U+FEFF ZERO WIDTH NO-BREAK SPACE (BOM) characters' do
      text_with_bom = "\u{FEFF}hello world"
      expect(described_class.latex_escape(text_with_bom)).to eq('hello world')
    end

    it 'strips multiple invisible characters while preserving other content' do
      rights_statement = "NO COPYRIGHT\u{2060} - UNITED STATES"
      expect(described_class.latex_escape(rights_statement)).to eq('NO COPYRIGHT - UNITED STATES')
    end

    it 'escapes Unicode vulgar fractions to LaTeX-safe equivalents' do
      expect(described_class.latex_escape('1⅛ cups')).to eq('1\ensuremath{\frac{1}{8}} cups')
      expect(described_class.latex_escape('¼ ½ ¾')).to eq('\textonequarter{} \textonehalf{} \textthreequarters{}')
    end

    it 'returns empty string for blank input' do
      expect(described_class.latex_escape('')).to eq('')
      expect(described_class.latex_escape(nil)).to eq('')
    end
  end

  describe '.xml_to_latex' do
    let(:page) { nil }

    it 'preserves nested additions inside a date and produces parseable LaTeX' do
      xml = '<page><p><date when="1840-01-29">Jan<add>"</add> 29<add>th</add> 1840.</date></p></page>'

      result = described_class.xml_to_latex(page: page, xml_text: xml)

      expect(result).to eq(
        'Jan\textsuperscript{\underline{"}} 29\textsuperscript{\underline{th}} 1840.' +
        described_class::LINEBREAK_ELEMENT * 2
      )

      output, error, status = Open3.capture3('pandoc', '--from=latex+raw_tex', '--to=json', stdin_data: result)
      expect(status.success?).to be(true), error
      expect(JSON.parse(output)['blocks']).not_to be_empty
    end

    it 'escapes source text once inside unhandled containers while preserving nested formatting' do
      xml = '<page><p><span><date><hi rend="sup"><hi rend="underline">100% &amp; {x}</hi></hi></date></span></p></page>'

      result = described_class.xml_to_latex(page: page, xml_text: xml)

      expect(result).to eq(
        '\textsuperscript{\underline{100\% \& \{x\}}}' + described_class::LINEBREAK_ELEMENT * 2
      )
    end

    let(:table_xml) do
      '<table><tbody><tr><td>First</td><td>Second</td></tr></tbody></table>'
    end

    it 'does not append paragraph line breaks after a table' do
      result = described_class.xml_to_latex(page: page, xml_text: "<page><p>#{table_xml}</p></page>")

      expect(result).to end_with("\\end{xltabular}\n")
    end

    it 'removes post-table breaks while preserving subsequent transcript line breaks' do
      xml = "<page><p>#{table_xml}<lb/><lb/></p><p><lb/>After<lb/>table</p></page>"

      result = described_class.xml_to_latex(page: page, xml_text: xml)

      expect(result).to include("\\end{xltabular}\nAfter#{described_class::LINEBREAK_ELEMENT}table")
      expect(result).to include("First & Second \\\\\n")
    end

    it 'does not emit line breaks between consecutive tables' do
      xml = "<page><p>#{table_xml}</p><p>#{table_xml}</p></page>"

      result = described_class.xml_to_latex(page: page, xml_text: xml)

      expect(result).to include("\\end{xltabular}\n\\begin{xltabular}")
      expect(result).to end_with("\\end{xltabular}\n")
    end

    it 'does not append post-table paragraph breaks when line preservation is disabled' do
      xml = "<page><p>#{table_xml}</p><p>After</p></page>"

      result = described_class.xml_to_latex(page: page, xml_text: xml, preserve_lb: false)

      expect(result).to include("\\end{xltabular}\nAfter")
    end

    it 'renders table headers in a tr when thead contains direct th children' do
      xml = <<~XML
        <page><table class="tabular"><thead>
          <th>Street No.</th><th>Name</th><th>Sex</th><th>Age</th>
        </thead><tbody>
          <tr><td>458</td><td>John Smith</td><td>Male</td><td>54</td></tr>
        </tbody></table></page>
      XML

      result = described_class.xml_to_latex(page: page, xml_text: xml)

      expect(result).to include('\\begin{xltabular}{\\textwidth}{XXXX}')
      expect(result).to match(/Street No\. & Name & Sex & Age \\\\\s*\n\\midrule/)
    end

    it 'keeps malformed direct th headers separate from existing header rows' do
      xml = <<~XML
        <page><table class="tabular"><thead>
          <th>A</th><th>B</th>
          <tr><th>C</th><th>D</th></tr>
        </thead><tbody>
          <tr><td>1</td><td>2</td></tr>
        </tbody></table></page>
      XML

      result = described_class.xml_to_latex(page: page, xml_text: xml)

      expect(result).to match(/A & B \\\\\s*\nC & D \\\\\s*\n\\midrule/)
    end

    it 'escapes Unicode vulgar fractions in generated LaTeX' do
      xml = '<page><p>Use ⅛ cup sugar.</p></page>'

      result = described_class.xml_to_latex(page: page, xml_text: xml)

      expect(result).not_to include('⅛')
      expect(result).to include('\ensuremath{\frac{1}{8}}')
    end

    it 'does not double-escape th cells containing nested inline formatting' do
      xml = <<~XML
        <page><table class="tabular"><thead>
          <tr><th><u><b>-8-</b></u></th><th>Name</th></tr>
        </thead><tbody>
          <tr><td>1</td><td>John</td></tr>
        </tbody></table></page>
      XML

      result = described_class.xml_to_latex(page: page, xml_text: xml)

      expect(result).to include('\\underline{\\textbf{-8-}}')
      expect(result).not_to include('\\underline{\\textbf{-8-}\\}')
    end

    it 'does not double-escape th cells with escaped special characters' do
      xml = <<~XML
        <page><table class="tabular"><thead>
          <tr><th><b>100%</b></th><th>Total</th></tr>
        </thead><tbody>
          <tr><td>50</td><td>50</td></tr>
        </tbody></table></page>
      XML

      result = described_class.xml_to_latex(page: page, xml_text: xml)

      expect(result).to include('\\textbf{100\\%}')
    end

    context 'with tables that have no tbody' do
      it 'renders rows placed directly under table' do
        xml = '<page><table><tr><td>a</td><td>b</td></tr><tr><td>c</td><td>d</td></tr></table></page>'

        result = described_class.xml_to_latex(page: page, xml_text: xml)

        expect(result).to include("\\begin{xltabular}{\\textwidth}{XX}\n")
        expect(result).to include("a & b \\\\\nc & d \\\\\n")
      end

      it 'renders row/cell tables' do
        xml = '<page><table><row><cell>a</cell><cell>b</cell></row></table></page>'

        result = described_class.xml_to_latex(page: page, xml_text: xml)

        expect(result).to include("a & b \\\\\n")
      end

      it 'keeps header rows and renders direct rows as the body' do
        xml = '<page><table><thead><tr><th>H1</th><th>H2</th></tr></thead>' \
              '<tr><td>a</td><td>b</td></tr></table></page>'

        result = described_class.xml_to_latex(page: page, xml_text: xml)

        expect(result).to include("\\toprule\nH1 & H2 \\\\\n\\midrule\na & b \\\\\n\\bottomrule")
      end

      it 'renders tbody rows and direct rows in document order' do
        xml = '<page><table><tbody><tr><td>first</td></tr></tbody><tr><td>second</td></tr></table></page>'

        result = described_class.xml_to_latex(page: page, xml_text: xml)

        expect(result).to include("first \\\\\nsecond \\\\\n")
      end

      it 'skips an empty table instead of raising' do
        result = described_class.xml_to_latex(page: page, xml_text: '<page><p>Before</p><table></table></page>')

        expect(result).to start_with('Before')
        expect(result).not_to include('xltabular')
      end
    end
  end
end
