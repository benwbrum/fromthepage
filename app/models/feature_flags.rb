# Switches for features that only the hosted FromThePage site uses.
# Each is off unless enabled through Settings.features (see config/settings.yml):
# a per-feature value wins, otherwise the `hosted` master switch decides.
module FeatureFlags
  HOSTED_FEATURES = [:trial_signup].freeze

  def self.enabled?(name)
    name = name.to_sym
    raise ArgumentError, "Unknown feature flag: #{name}" unless HOSTED_FEATURES.include?(name)

    override = cast(Settings.features[name])
    override.nil? ? hosted? : override
  end

  def self.hosted?
    cast(Settings.features.hosted) || false
  end

  def self.cast(value)
    ActiveModel::Type::Boolean.new.cast(value.to_s.presence)
  end
  private_class_method :cast
end
