# == Schema Information
#
# Table name: users
#
#  id                          :integer          not null, primary key
#  about                       :text(65535)
#  account_type                :string(255)
#  activity_email              :boolean
#  admin                       :boolean          default(FALSE)
#  api_key                     :string(255)
#  current_sign_in_at          :datetime
#  current_sign_in_ip          :string(255)
#  deleted                     :boolean          default(FALSE)
#  dictation_language          :string(255)      default("en-US")
#  display_name                :string(255)
#  document_sets_on_owner_page :boolean          default(FALSE)
#  email                       :string(255)
#  encrypted_password          :string(255)      default(""), not null
#  footer_block                :text(16777215)
#  guest                       :boolean
#  help                        :text(65535)
#  last_sign_in_at             :datetime
#  last_sign_in_ip             :string(255)
#  location                    :string(255)
#  login                       :string(255)
#  orcid                       :string(255)
#  owner                       :boolean          default(FALSE)
#  paid_date                   :datetime
#  password_salt               :string(255)      default(""), not null
#  picture                     :string(255)
#  preferred_locale            :string(255)
#  provider                    :string(255)
#  real_name                   :string(255)
#  remember_created_at         :datetime
#  remember_token              :string(255)
#  remember_token_expires_at   :datetime
#  reset_password_sent_at      :datetime
#  reset_password_token        :string(255)
#  segmentation_enabled        :boolean          default(FALSE)
#  sign_in_count               :integer          default(0), not null
#  slug                        :string(255)
#  sso_issuer                  :string(255)
#  start_date                  :datetime
#  uid                         :string(255)
#  website                     :string(255)
#  created_at                  :datetime
#  updated_at                  :datetime
#  external_id                 :string(255)
#
# Indexes
#
#  index_users_on_deleted               (deleted)
#  index_users_on_login                 (login)
#  index_users_on_reset_password_token  (reset_password_token) UNIQUE
#  index_users_on_slug                  (slug) UNIQUE
#
class User < ApplicationRecord
  WEBSITE_SCHEME_REGEX = /\Ahttps?:\/\//i
  ANY_SCHEME_REGEX = /\A[a-z][a-z0-9+\-.]*:\/\//i

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable and :omniauthable
  devise :database_authenticatable, :registerable, :masqueradable,
         :recoverable, :rememberable, :trackable, :validatable, :lockable, :timeoutable,
         :omniauthable, omniauth_providers: [:google_oauth2, :saml]
  # After devise, so its valid_password? / password= wrap Devise's bcrypt ones.
  include LegacyPasswordHash

  include OwnerStatistic
  extend FriendlyId
  friendly_id :slug_candidates, use: [:slugged, :history]

  attr_accessor :login_id

  mount_uploader :picture, PictureUploader

  has_many :uploaded_works, foreign_key: 'owner_user_id', class_name: 'Work'
  has_many :collections, foreign_key: 'owner_user_id'
  has_many :document_sets, foreign_key: 'owner_user_id'
  has_many :ia_works
  has_many :visits
  has_many :bulk_exports
  has_many :document_uploads
  has_many :external_api_requests
  has_many :flags, foreign_key: 'author_user_id'
  has_one :notification, dependent: :destroy

  has_many :collection_blocks, dependent: :destroy
  has_many :blocked_collections, through: :collection_blocks, source: :collection
  has_many :ahoy_activity_summaries

  has_and_belongs_to_many(:scribe_works,
                          join_table: 'transcribe_authorizations',
                          class_name: 'Work')
  has_and_belongs_to_many(:owned_collections,
                          join_table: 'collection_owners',
                          class_name: 'Collection')
  has_and_belongs_to_many(:document_set_collaborations,
                          join_table: 'document_set_collaborators',
                          class_name: 'DocumentSet')
  has_and_belongs_to_many(:collection_collaborations,
                          join_table: 'collection_collaborators',
                          class_name: 'Collection')
  has_and_belongs_to_many(:review_collections,
                          join_table: 'collection_reviewers',
                          class_name: 'Collection')

  has_many :page_versions, -> { order(created_on: :desc) }
  has_many :article_versions, -> { order(created_on: :desc) }
  has_many :notes, -> { order(created_at: :desc) }
  has_many :deeds

  has_many :random_collections,   -> { unrestricted.has_intro_block.not_near_complete.not_empty },
    class_name: 'Collection',  foreign_key: 'owner_user_id'
  has_many :random_document_sets, -> { unrestricted.has_intro_block.not_near_complete.not_empty },
    class_name: 'DocumentSet', foreign_key: 'owner_user_id'

  has_many :metadata_description_versions, dependent: :destroy

  has_one :privacy_preference
  accepts_nested_attributes_for :privacy_preference

  scope :owners,           -> { where(owner: true) }
  scope :trial_owners,     -> { owners.where(account_type: 'Trial') }

  scope :with_owner_works, -> { joins(:uploaded_works).distinct }
  # scope for users with public collections or document sets
  scope :with_public_projects, lambda {
    left_outer_joins(:collections, :document_sets)
      .where(
        'collections.visibility IN (:public_visibilities) OR document_sets.visibility IN (:public_visibilities)',
        public_visibilities: [:public, :read_only]
      )
      .distinct
  }
  scope :findaproject_orgs, -> { owners.where(account_type: ['Large Institution', 'Small Organization']) }
  scope :findaproject_individuals, -> { owners.where(account_type: ['Legacy', 'Individual Researcher']) }
  scope :paid_owners,      -> { non_trial_owners.where('paid_date > ?', Time.now) }
  scope :expired_owners,   -> { non_trial_owners.where('paid_date <= ?', Time.now) }
  scope :active_mailers,   -> { where(activity_email: true) }

  validates :login, presence: true,
                    uniqueness: { case_sensitive: false },
                    format: { with: /\A[^<>]*\z/,
                              message: ->(_, _) { I18n.t('devise.errors.messages.login.format') } },
                    exclusion: { in: %w[transcribe translate work collection deed],
                                 message: ->(_, _) { I18n.t('devise.errors.messages.login.exclusion') } }

  validate :website_format
  validate :email_does_not_match_denylist
  validate :display_name_presence
  validate :email_domain_blacklist, if: -> { validation_context == :registration }

  before_validation :normalize_website
  before_validation :update_display_name

  after_save :create_notifications
  after_create :set_default_footer_block
  # before_destroy :clean_up_orphans

  update_index('users', if: -> { ELASTIC_ENABLED && !destroyed? }) { self }
  after_destroy :handle_index_deletion

  def self.es_search(query:, extra_fields: [])
    fields = [
      'about',
      'real_name',
      'website'
    ]
    fields += extra_fields

    UsersIndex.query(
      bool: {
        must: {
          simple_query_string: {
            query: query,
            fields: fields
          }
        },
        filter: []
      }
    )
  end

  def email_does_not_match_denylist
    raw = PageBlock.where(view: 'email_denylist').first
    if raw
      patterns = raw.html.split(/\s+/)
      if patterns.detect { |pattern| self.email.match(/#{pattern}/) }
        errors.add(:email, 'error 38')
      end
    end
  end

  def display_name_presence
    return unless validation_context == :registration
    return unless new_record?
    return unless owner

    errors.add(:display_name, :blank) if self[:display_name].blank?
  end

  def update_display_name
    self.real_name = nil if self.real_name.blank?

    if self.owner
      self[:display_name] = self.real_name
    else
      self[:display_name] = self.login
    end
  end

  def normalize_website
    return if website.nil?

    normalized_website = website.strip
    if normalized_website.present? && !normalized_website.match?(ANY_SCHEME_REGEX)
      normalized_website = "https://#{normalized_website}"
    end

    self.website = normalized_website
  end

  def website_format
    return if website.blank?

    parsed_website = URI.parse(website)
    return if parsed_website.is_a?(URI::HTTP) && parsed_website.host.present? && parsed_website.userinfo.nil?

    errors.add(:website, :invalid)
  rescue URI::InvalidURIError
    errors.add(:website, :invalid)
  end

  def self.from_omniauth(access_token)
    issuer = nil

    if access_token['extra']
      if access_token['extra']['response_object']
        if !access_token['extra']['response_object'].issuers.empty?
          issuer = access_token['extra']['response_object'].issuers.first
        end
      end
    end

    data = access_token.info

    if data['external_id'] && !data['external_id'].blank?
      user = User.where(external_id: data['external_id'], sso_issuer: issuer).first
    end
    if !user && !data['email'].blank?
      user = User.where(email: data['email']).first
    end
    if !user && !data['email2'].blank?
      user = User.where(email: data['email2']).first
    end
    if !user && !data['email3'].blank?
      user = User.where(email: data['email3']).first
    end

    logger.info('User record before save:')
    logger.info(user.to_json)
    logger.info('Data from SAML response:')
    logger.info(data.to_json)

    # update the user's SSO if they don't have one
    if user && user.sso_issuer.nil?
      user.sso_issuer = issuer
      user.save!
    end

    # create users if they don't exist
    unless user
      email = data['email3'] unless data['email3'].blank?
      email = data['email2'] unless data['email2'].blank?
      email = data['email'] unless data['email'].blank?
      login = email.gsub(/@.*/, '')
      # avoid duplicate logins
      while User.where(login: login).exists? do
        login += '_'
      end

      user = User.create(
         login: login,
         email: email,
         external_id: data['external_id'],
         password: Devise.friendly_token[0, 20],
         display_name: data['name'],
         real_name: data['name'],
         sso_issuer: issuer
      )
    end

    user
  end

  def all_owner_collections
    Collection.where(owner_user_id: id).or(Collection.where(id: owned_collections.select(:id))).distinct.order(:title)
  end

  def most_recently_managed_collection_id
    last_work = self.owner_works.order(:created_on).last
    if last_work && last_work.collection
      last_work.collection.id.to_i
    else
      nil
    end
  end

  def owner_works
    Work.where(collection_id: all_owner_collections.select(:id))
  end

  # TODO: Deprecate. Duplicated in Permissions::WorkRules.transcriber? (app/lib/permissions).
  # Keep both in sync until every controller uses require_permission.
  def can_transcribe?(work, collection = nil)
    return true if like_owner?(collection)

    collection ||= work.access_object(self) || work.collection

    return true if collection.is_a?(DocumentSet) && like_owner?(work)

    has_collection_access =
      collection.visibility_public? ||
      collection.collaborators.exists?(id: id) ||
      (collection.collection&.collaborators&.exists?(id: id) if collection.is_a?(DocumentSet))

    has_scribe_access = work&.scribes&.include?(self)

    return false unless has_collection_access || has_scribe_access

    !work&.restrict_scribes || has_scribe_access || like_owner?(work)
  end

  # TODO: Deprecate. Duplicated in Permissions::CollectionRules.reviewer? (app/lib/permissions).
  # Keep both in sync until every controller uses require_permission.
  def can_review?(obj)
    # object could be a page or a collection
    if obj.is_a? Page
      obj=obj.work.collection
    end

    if obj.review_type_restricted?
      obj.reviewers.include?(self) || self.like_owner?(obj)
    else
      true
    end
  end

  # TODO: Deprecate. Duplicated in Permissions::CollectionRules.collaborator? and
  # Permissions::DocumentSetRules.collaborator? (app/lib/permissions).
  # Keep both in sync until every controller uses require_permission.
  def collaborator?(obj)
    if obj.is_a? DocumentSet
      obj.collection.collaborators.include?(self) || obj.collaborators.include?(self)
    else
      obj.collaborators.include?(self)
    end
  end

  # TODO: Deprecate. Duplicated in Permissions::{Collection,DocumentSet,Work}Rules.owner?
  # (app/lib/permissions). Keep both in sync until every controller uses require_permission.
  def like_owner?(obj)
    if Collection == obj.class
      return self == obj.owner || obj.owners.include?(self)
    end
    if Work == obj.class
      if obj.collection
        return self == obj.collection.owner || obj.collection.owners.include?(self)
      else
        self == obj.owner
      end
    end
    if DocumentSet == obj.class
      if obj.collection
        return self == obj.collection.owner || obj.collection.owners.include?(self)
      else
        self == obj.owner
      end
    end
    false
  end

  def display_name
    if self.guest
      'Guest'
    else
      self[:display_name].presence || self[:login]
    end
  end

  def name_with_identifier
    self.display_name + ' - ' + self.email
  end

  def collections
    Collection
      .where(id: owned_collections.select(:id))
      .or(Collection.where(owner_user_id: id))
  end

  def self.find_first_by_auth_conditions(warden_conditions)
    conditions = warden_conditions.dup
    if login = conditions.delete(:login_id)
      where(conditions).where(['login = :value OR lower(email) = lower(:value)', { value: login }]).first
    else
      where(conditions).first
    end
  end

  def unrestricted_collections
    self.all_owner_collections.unrestricted
  end

  def unrestricted_document_sets
    document_sets.where(visibility: [:public, :read_only])
  end


  def collections_and_document_sets
    (collections + document_sets).sort_by { |obj| obj.title }
  end

  def visible_collections_and_document_sets(user)
    # collection show_to? logic:
    #  (!self.restricted && self.works.present?) || (user && user.like_owner?(self)) || (user && user.collaborator?(self))
    # document set show_to? logic:
    #     (!self.restricted && self.works.present?) || (user && user.like_owner?(self)) || (user && user.collaborator?(self))
    public_collections = self.unrestricted_collections
    blocked_collection_ids = CollectionBlock.where(user_id: user&.id).pluck(:collection_id)
    filtered_public_collections = public_collections.where.not(id: blocked_collection_ids)
    public_sets = self.unrestricted_document_sets

    if user
      collaborator_collections = self.all_owner_collections.where(visibility: :private).joins(:collaborators).where('collection_collaborators.user_id = ?', user.id)

      collaborator_sets = self.document_sets.restricted.joins(:collaborators).where('document_set_collaborators.user_id = ?', user.id)
      parent_collaborator_sets = []
      collaborator_collections.each { |c| parent_collaborator_sets += c.document_sets }

      (filtered_public_collections+collaborator_collections+public_sets+collaborator_sets+parent_collaborator_sets).uniq
    else
      (filtered_public_collections+public_sets)
    end
  end

  def slug_candidates
    if self.slug
      [:slug]
    else
      [
        :login,
        [:login, :id]
      ]
    end
  end

  def should_generate_new_friendly_id?
    slug_changed? || super
  end

  def normalize_friendly_id(string)
    super.truncate(240, separator: '-', omission: '').gsub('_', '-')
  end

  def expunge
    self.notes.each { |note| note.destroy }
    self.page_versions.each { |version| version.expunge }
    self.article_versions.each { |version| version.expunge }
    self.deeds.each { |deed| deed.destroy }
    self.destroy!  # need to decide whether to truly delete users or not
    self.flags.each { |flag| flag.revert_content! }
  end

  def soft_delete
    if self.deeds.blank?
      self.destroy
    else
      self.login = "deleted_#{self.id}_#{self.login}"
      self.email = "deleted_#{self.email}"
      self.display_name = '[deleted]'
      self.deleted = true
      self.admin = false
      self.owner = false
      self.password = Devise.friendly_token(32)
      self.save!
    end
  end

  def last_deed_at
    deeds.maximum(:created_at)
  end

  def self.search(search)
    wildcard = "%#{search}%"
    where('display_name LIKE ? OR login LIKE ? OR real_name LIKE ? OR email LIKE ?', wildcard, wildcard, wildcard, wildcard)
  end

  def create_notifications
    unless self.notification
      self.notification = Notification.new
      self.notification.add_as_owner = self.activity_email
      self.notification.add_as_collaborator = self.activity_email
      self.notification.note_added = self.activity_email
      self.notification.user_activity = self.activity_email
      if self.owner
        self.notification.owner_stats = self.activity_email
      end
      self.notification.save
    end
  end

  def join_collection(collection_id)
    collection = Collection.find(collection_id)

    return unless collection.visibility_public?

    deed = Deed.new
    deed.collection = collection
    deed.deed_type = DeedType::COLLECTION_JOINED
    deed.user = self
    deed.save!
  end

  def downgrade
    self.owner = false
    self.account_type = nil

    self.collections.each do |c|
      c.is_active = false
      c.visibility = :private
      c.save
    end

    self.save
  end

  # Generate a unique API key
  def self.generate_api_key
    loop do
      token = SecureRandom.base64.tr('+/=', 'Qrt')
      break token unless User.exists?(api_key: token)
    end
  end

  def set_default_footer_block
    self.footer_block = 'For questions about this project, contact at.'
    save
  end

  def organization?
    self.owner? && self.account_type != 'Staff'
  end

  def staff?
    self.account_type == 'Staff'
  end

  def individual_researcher?
    self.account_type == 'Individual Researcher'
  end

  private

  def email_domain_blacklist
    return if email.blank?

    domain = email.split('@').last&.downcase
    tld = domain.split('.').last

    return unless Settings.spammy_emails.tlds.include?(tld)

    errors.add(:email, :spammy)
  end

  def handle_index_deletion
    return unless ELASTIC_ENABLED

    Chewy.client.delete(
      index: UsersIndex.index_name,
      id: id
    )
  rescue StandardError => _e
    # Make sure it does not fail
  end
end
