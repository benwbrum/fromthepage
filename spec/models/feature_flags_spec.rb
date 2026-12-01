require 'spec_helper'

RSpec.describe FeatureFlags do
  def stub_features(**values)
    allow(Settings).to receive(:features).and_return(Config::Options.new.merge!(values))
  end

  describe '.enabled?' do
    it 'is off when nothing is configured' do
      stub_features(hosted: nil, trial_signup: nil)

      expect(described_class.enabled?(:trial_signup)).to be(false)
    end

    it 'follows the hosted master switch when the feature is not set' do
      stub_features(hosted: 'true', trial_signup: nil)

      expect(described_class.enabled?(:trial_signup)).to be(true)
    end

    it 'treats a blank feature value as not set' do
      stub_features(hosted: true, trial_signup: '')

      expect(described_class.enabled?(:trial_signup)).to be(true)
    end

    it 'lets a feature value turn the feature off on a hosted install' do
      stub_features(hosted: true, trial_signup: 'false')

      expect(described_class.enabled?(:trial_signup)).to be(false)
    end

    it 'lets a feature value turn the feature on without the hosted switch' do
      stub_features(hosted: nil, trial_signup: true)

      expect(described_class.enabled?('trial_signup')).to be(true)
    end

    it 'rejects unknown feature names' do
      expect { described_class.enabled?(:not_a_feature) }.to raise_error(ArgumentError, /not_a_feature/)
    end
  end

  describe '.hosted?' do
    it 'is false when unset' do
      stub_features(hosted: nil)

      expect(described_class.hosted?).to be(false)
    end

    it 'is true when set to true' do
      stub_features(hosted: 'true')

      expect(described_class.hosted?).to be(true)
    end
  end
end
