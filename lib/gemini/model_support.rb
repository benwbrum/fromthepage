module Gemini
  # !!! READ BEFORE CHANGING OR UPGRADING ANY GEMINI MODEL !!!
  # (AiTranscription::DEFAULT_MODEL, AiWorkMetadata::DEFAULT_MODEL, AiWorkMetadata::SUBJECT_HEADING_MODEL,
  # SegmentationRun::MODEL)
  #
  # 1. Every model we call must be listed in VERSION_MAP. A missing model is sent to the `v1` API and
  #    silently loses its thinking configuration, because REASONING_MAP is derived from VERSION_MAP.
  #
  # 2. Subject heading drafts rely on explicit context caching (cachedContents, see
  #    AiWorkMetadata::Lib::SubjectHeadingCache). The controlled vocabulary in the subject heading prompt can be
  #    ~120k tokens, sent once per work; with the cache, nearly all of it is billed at the cached rate.
  #    EXPLICIT_CACHE_MODELS lists the models that support it.
  #    - Gemini 4 models do NOT support explicit caching (by design, per Google): creating a cache returns
  #      HTTP 400. Moving SUBJECT_HEADING_MODEL to one silently falls back to implicit caching, which got
  #      0 hits in 16 requests for this prompt on Gemini 3 models (#6139) and is reported as unreliable on
  #      Gemini 4. Without caching, a 100-work run sends ~12M full-price input tokens per subject heading field.
  #    - Thinking cost and accuracy change between models too. On a complete 15,626-heading vocabulary,
  #      gemini-3.7-flash found more cataloged headings than gemini-3.6-flash with ~25% more thinking; high
  #      thinking added nothing on either (#6139).
  #    Re-measure caching and thinking tokens with the new model before upgrading.
  #    spec/lib/gemini/model_support_spec.rb fails if a model constant is missing from these lists.
  #
  #    https://github.com/benwbrum/fromthepage/issues/6139
  #    https://ai.google.dev/gemini-api/docs/generate-content/caching
  module ModelSupport
    VERSION_MAP = {
      'gemini-3.1-pro-preview' => 'v1beta',
      'gemini-3-flash-preview' => 'v1beta',
      'gemini-3.5-flash' => 'v1beta',
      'gemini-3.6-flash' => 'v1beta',
      'gemini-3.7-flash' => 'v1beta'
    }.freeze

    REASONING_MAP = VERSION_MAP.keys.to_h { |model| [model, true] }.freeze

    # Models whose explicit context caching (cachedContents, v1beta) we rely on. Kept separate from VERSION_MAP
    # so that registering a model's API version doesn't claim caching support for it: add a model here only
    # after checking that creating a cache works for it. Never add a Gemini 4 model here.
    EXPLICIT_CACHE_MODELS = %w[
      gemini-3.1-pro-preview
      gemini-3-flash-preview
      gemini-3.5-flash
      gemini-3.6-flash
      gemini-3.7-flash
    ].freeze

    def self.explicit_cache?(model)
      EXPLICIT_CACHE_MODELS.include?(model.to_s)
    end
  end
end
