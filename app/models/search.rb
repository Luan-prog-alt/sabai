# Busca do topo do workspace. Procura só no que a pessoa logada já enxerga nas telas dela:
# cada grupo parte do escopo do Pundit e pesquisa apenas colunas que aquele perfil vê.
# Endereço, instruções de acesso e coordenadas nunca entram, nem como filtro: um resultado
# que aparece ou some já confirmaria o dado.
class Search
  MIN_LENGTH = 2
  MAX_LENGTH = 80
  LIMIT = 8
  GROUPS = %i[faq tickets cleanings properties jobs messages].freeze

  BOOKING_COLUMNS = "properties.name ILIKE :q OR properties.neighborhood ILIKE :q OR bookings.note ILIKE :q".freeze
  CLEANER_NAME = "bookings.cleaner_id IN (SELECT users.id FROM users WHERE users.name ILIKE :q)".freeze
  TICKET_COLUMNS = "support_tickets.subject ILIKE :q OR support_tickets.id IN " \
                   "(SELECT support_ticket_id FROM support_ticket_messages WHERE body ILIKE :q)".freeze
  PROPERTY_COLUMNS = "properties.name ILIKE :q OR properties.neighborhood ILIKE :q OR properties.city ILIKE :q".freeze
  HOST_JOB_COLUMNS = "properties.name ILIKE :q OR properties.neighborhood ILIKE :q OR job_posts.note ILIKE :q".freeze
  MESSAGE_COLUMNS = "booking_messages.body ILIKE :q".freeze
  CLEANER_JOB_COLUMNS = "properties.neighborhood ILIKE :q OR job_posts.note ILIKE :q".freeze

  attr_reader :query

  def initialize(user, query)
    @user = user
    # Só texto: q[]=x ou q[a]=x viram busca vazia. O byte nulo sai porque o PostgreSQL o recusa.
    @query = (query.is_a?(String) ? query : "").scrub("").delete("\u0000").squish.first(MAX_LENGTH)
  end

  def searchable?
    participant? && query.length >= MIN_LENGTH
  end

  # Só os grupos com resultado, na ordem de GROUPS.
  def results
    return {} unless searchable?

    @results ||= GROUPS.index_with { |group| send(group).to_a }.reject { |_, found| found.empty? }
  end

  def any?
    results.any?
  end

  private

  attr_reader :user

  def participant?
    user.host? || user.cleaner?
  end

  def pattern
    { q: "%#{ActiveRecord::Base.sanitize_sql_like(query)}%" }
  end

  def scope(model)
    Pundit.policy_scope!(user, model)
  end

  def faq
    needle = query.downcase
    Faq.for(user.role).select { |entry| "#{entry.question} #{entry.answer}".downcase.include?(needle) }.first(LIMIT)
  end

  def tickets
    scope(SupportTicket).where(TICKET_COLUMNS, pattern).recent_first.limit(LIMIT)
  end

  # O host também acha pelo nome do cleaner; o cleaner nunca busca pelo nome do host.
  def cleanings
    columns = user.host? ? "#{BOOKING_COLUMNS} OR #{CLEANER_NAME}" : BOOKING_COLUMNS
    own_bookings.where(columns, pattern).includes(:property).order(starts_at: :desc).limit(LIMIT)
  end

  def properties
    return [] unless user.host?

    scope(Property).where(PROPERTY_COLUMNS, pattern).order(:name).limit(LIMIT)
  end

  # Host: as vagas que publicou. Cleaner: só as vagas a que se candidatou, e sem o nome do imóvel.
  def jobs
    own = user.host? ? JobPost.owned_by(user) : JobPost.applied_by(user).joins(:property)
    columns = user.host? ? HOST_JOB_COLUMNS : CLEANER_JOB_COLUMNS
    own.where(columns, pattern).includes(:property).order(starts_at: :desc).limit(LIMIT)
  end

  def messages
    BookingMessage.where(booking_id: own_bookings.select(:id)).where(MESSAGE_COLUMNS, pattern)
                  .includes(:sender, booking: :property).order(created_at: :desc).limit(LIMIT)
  end

  def own_bookings
    scope(Booking).joins(:property)
  end
end
