require 'spec_helper'

RSpec.describe IaWork, type: :model do
  it 'updates the work cache key when the Internet Archive identifier changes' do
    work = create(:work)
    source = described_class.create!(work: work, book_id: 'original')

    expect { source.update!(book_id: 'corrected') }.to change { work.reload.cache_key_with_version }
  end

  describe 'description length' do
    it 'matches the maximum length accepted by Work' do
      ia_work_maximum = described_class.validators_on(:description).filter_map do |validator|
        validator.options[:maximum] if validator.is_a?(ActiveModel::Validations::LengthValidator)
      end
      work_maximum = Work.validators_on(:description).filter_map do |validator|
        validator.options[:maximum] if validator.is_a?(ActiveModel::Validations::LengthValidator)
      end

      expect(ia_work_maximum).to include(described_class::DESCRIPTION_MAX_LENGTH)
      expect(ia_work_maximum).to eq(work_maximum)
    end
  end
end
