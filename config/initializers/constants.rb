IMAGE_FILE_EXTENSIONS = ['jpg', 'JPG', 'jpeg', 'JPEG', 'png', 'PNG']
IMAGE_FILE_EXTENSIONS_PATTERN = /jpg|JPG|jpeg|JPEG|png|PNG/
TIFF_FILE_EXTENSIONS_PATTERN = /tif|TIF|tiff|TIFF/

INGESTOR_ALLOWLIST =  [
  'title',
  'identifier',
  'description',
  'restrict_scribes',
  'physical_description',
  'document_history',
  'permission_description',
  'location_of_composition',
  'author',
  'transcription_conventions',
  'scribes_can_edit_titles',
  'supports_translation',
  'translation_instructions',
  'pages_are_meaningful',
  'document_set',
  'slug'
].freeze

DEFAULT_ARTICLES_PER_GRAPH = 40
GIS_DECIMAL_PRECISION = 5
LIST_NUM_COLUMNS = 3

SUPPORT_EMAIL = 'support@fromthepage.com'

# Page images go to ActiveStorage only when a service is set; otherwise they're files under public/images
ACTIVE_STORAGE_ENABLED = ENV['ACTIVE_STORAGE_SERVICE'].present?

ACTIVE_STORAGE_PROXY_LIST = [
  'acadcurator'
].freeze
