class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  include AreaLocated

  # O ponto do cleaner é o do primeiro bairro que ele atende. Ele nunca informa endereço.
  self.area_source = :neighborhoods

  enum :role, { host: "host", cleaner: "cleaner", admin: "admin" }, default: "host"
  # Plano de repasse do cleaner: o plus antecipa o pagamento e dá destaque nas candidaturas.
  enum :payout_plan, { standard: "standard", plus: "plus" }, default: "standard", prefix: :payout, validate: true

  has_many :properties, dependent: :destroy, inverse_of: :user
  has_many :host_bookings, through: :properties, source: :bookings
  has_many :cleaner_bookings, class_name: "Booking", foreign_key: :cleaner_id, dependent: :restrict_with_exception
  has_many :availabilities, dependent: :destroy, inverse_of: :user
  has_many :support_tickets, dependent: :destroy
  has_many :job_applications, foreign_key: :cleaner_id, dependent: :destroy, inverse_of: :cleaner
  has_many :notifications, foreign_key: :recipient_id, dependent: :destroy, inverse_of: :recipient

  has_many :cleaner_service_areas, foreign_key: :cleaner_id, dependent: :destroy, inverse_of: :cleaner
  has_many :service_areas, through: :cleaner_service_areas, source: :geographic_area

  # Depois das associações: as avaliações do cleaner passam por cleaner_bookings.
  include CleanerRating

  # Perfil do host. Os números dos documentos ficam cifrados no banco e os arquivos no Cloudinary
  # autenticado, com URL assinada. Nada disso vai para o LLM nem para a observabilidade.
  HOST_DOCUMENTS = %i[rg_document cpf_document passport_document].freeze
  DOCUMENT_CONTENT_TYPES = %w[application/pdf image/jpeg image/png].freeze
  DOCUMENT_MAX_SIZE = 5.megabytes

  encrypts :rg_number, :cpf_number, :passport_number
  has_one_attached :rg_document
  has_one_attached :cpf_document
  has_one_attached :passport_document

  PROFILE_PHOTO_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze
  PROFILE_PHOTO_MAX_SIZE = 5.megabytes

  has_one_attached :profile_photo
  attr_accessor :profile_photo_upload

  attribute :remove_profile_photo, :boolean

  validates :price_per_cleaning, numericality: { greater_than_or_equal_to: 0 }, if: :cleaner?
  validates :phone, :address, :postal_code, :rg_number, :cpf_number, :passport_number, length: { maximum: 120 }
  validate :validate_host_documents
  validate :validate_profile_photo_upload, if: -> { profile_photo_upload.present? }
  before_save :save_profile_photo, if: -> { profile_photo_upload.present? || remove_profile_photo }

  scope :active, -> { where(active: true) }
  scope :cleaners, -> { where(role: :cleaner) }

  # A comma-separated list declares a neighborhood if any item contains a non-space character.
  DECLARED_NEIGHBORHOOD = /[^,[:space:]]/

  scope :with_complete_cleaner_profile, lambda {
    cleaners.where("users.price_per_cleaning > 0 AND users.neighborhoods ~ ?", DECLARED_NEIGHBORHOOD.source)
  }

  def cleaner_profile_complete?
    cleaner? && price_per_cleaning.to_i.positive? && DECLARED_NEIGHBORHOOD.match?(neighborhoods)
  end

  # Host verificado = perfil completo: todos os campos preenchidos e os três documentos enviados.
  # Com ele, os imóveis do host ganham o selo de perfil verificado.
  HOST_PROFILE_FIELDS = %i[name phone address postal_code rg_number cpf_number passport_number].freeze

  def host_profile_missing
    HOST_PROFILE_FIELDS.select { |field| public_send(field).blank? } +
      HOST_DOCUMENTS.reject { |document| public_send(document).attached? }
  end

  def verified_host?
    host? && host_profile_missing.empty?
  end

  def update_profile(attributes)
    with_lock(requires_new: true) { update!(attributes) }
  rescue ActiveRecord::RecordInvalid => e
    raise unless e.record.equal?(self)

    false
  end

  def self.available_for(starts_at, ends_at, exclude_booking_id: nil)
    window = booking_window(starts_at, ends_at)
    return none unless window

    cleaners_available_during(*window, exclude_booking_id: exclude_booking_id)
  end

  def self.booking_window(starts_at, ends_at)
    starts_at = parse_booking_time(starts_at)
    ends_at = parse_booking_time(ends_at)
    return unless starts_at && ends_at && ends_at > starts_at && starts_at.to_date == ends_at.to_date

    [starts_at, ends_at]
  end

  def self.cleaners_available_during(starts_at, ends_at, exclude_booking_id:)
    booked_cleaners = overlapping_bookings(starts_at, ends_at, exclude_booking_id).select(:cleaner_id)
    cleaners_working_during(starts_at, ends_at).active.where.not(id: booked_cleaners).distinct
  end

  def self.cleaners_working_during(starts_at, ends_at)
    cleaners.joins(:availabilities)
            .where(availabilities: { wday: starts_at.wday })
            .where("availabilities.starts_at <= ? AND availabilities.ends_at >= ?",
                   starts_at.strftime("%H:%M:%S"), ends_at.strftime("%H:%M:%S"))
  end

  def self.overlapping_bookings(starts_at, ends_at, exclude_booking_id)
    bookings = Booking.where(status: Booking::CONFIRMED_STATUSES).overlapping(starts_at, ends_at)
    exclude_booking_id ? bookings.where.not(id: exclude_booking_id) : bookings
  end

  def self.parse_booking_time(value)
    return value.in_time_zone if value.respond_to?(:in_time_zone)
    return if value.blank?

    Time.zone.parse(value)
  rescue ArgumentError, TypeError
    nil
  end

  private

  def validate_profile_photo_upload
    if profile_photo_upload.is_a?(ActionDispatch::Http::UploadedFile)
      @profile_photo_content_type = Marcel::MimeType.for(profile_photo_upload.tempfile)
      if profile_photo_upload.size > PROFILE_PHOTO_MAX_SIZE
        errors.add(:profile_photo_upload, I18n.t("profile_photo.too_large"))
      end
      return if @profile_photo_content_type.in?(PROFILE_PHOTO_CONTENT_TYPES)
    end

    errors.add(:profile_photo_upload, I18n.t("profile_photo.invalid_type"))
  end

  def save_profile_photo
    if profile_photo_upload.present?
      # O upload padrão roda após o commit. Envie primeiro para preservar a foto atual em caso de falha.
      self.profile_photo = ActiveStorage::Blob.create_and_upload!(
        io: profile_photo_upload.open,
        filename: profile_photo_upload.original_filename,
        content_type: @profile_photo_content_type,
        identify: false
      )
    else
      self.profile_photo = nil
    end
  rescue ActiveStorage::IntegrityError, Timeout::Error
    errors.add(:profile_photo_upload, I18n.t("profile_photo.upload_failed"))
    raise ActiveRecord::RecordInvalid, self
  end

  # Confere só os documentos enviados nesta requisição (os já guardados passaram na validação ao subir).
  def validate_host_documents
    HOST_DOCUMENTS.each do |name|
      change = attachment_changes[name.to_s]
      next unless change.respond_to?(:attachable) && change.attachable.present?

      validate_document_upload(name, change)
    end
  end

  # Recebe o nome do anexo (ex.: :cpf_document) e a mudança pendente do Active Storage:
  # change.attachable é o arquivo enviado (ActionDispatch::Http::UploadedFile) e change.blob, o blob a gravar.
  def validate_document_upload(name, change)
    # O tipo declarado pelo navegador vem do nome do arquivo e pode mentir: no upload, quem decide
    # são os primeiros bytes do conteúdo, lidos pelo Marcel (mesma regra das fotos do imóvel).
    content_type = if change.attachable.is_a?(ActionDispatch::Http::UploadedFile)
                     Marcel::MimeType.for(change.attachable.tempfile)
                   else
                     change.blob.content_type
                   end

    errors.add(name, I18n.t("host.profile_page.document_invalid_type")) unless content_type.in?(DOCUMENT_CONTENT_TYPES)
    errors.add(name, I18n.t("host.profile_page.document_too_large")) if change.blob.byte_size > DOCUMENT_MAX_SIZE
  end
end
