require 'spec_helper'

describe TranscriptionField do
  describe '.option_list' do
    it 'splits select options on semicolons, keeping commas inside options' do
      expect(described_class.option_list('Education, Oklahoma State Department of; Tourism, Oklahoma', 'select'))
        .to eq(['Education, Oklahoma State Department of', 'Tourism, Oklahoma'])
    end

    it 'splits multiselect options on line breaks' do
      expect(described_class.option_list("Tulsa, Oklahoma\r\nNorman, Oklahoma\n", 'multiselect'))
        .to eq(['Tulsa, Oklahoma', 'Norman, Oklahoma'])
    end

    it 'treats semicolons in multiselect options as part of the option' do
      expect(described_class.option_list("A;B\nC", 'multiselect')).to eq(['A;B', 'C'])
    end

    it 'strips whitespace and drops blank options' do
      expect(described_class.option_list(" \r\n ;Autauga ;;Calhoun;", 'select')).to eq(%w[Autauga Calhoun])
    end

    it 'returns an empty list for blank options' do
      expect(described_class.option_list(nil, 'select')).to eq([])
      expect(described_class.option_list('', 'multiselect')).to eq([])
    end
  end
end
