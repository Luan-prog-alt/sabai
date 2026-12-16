class DemoReviewDataset
  TARGET = 8
  PROPERTY_NOTE = "REV-02 fictional review dataset".freeze
  BOOKING_PREFIX = "REV-02 fictional cleaning ".freeze

  HOST_NAMES = [
    "Marina Costa", "Rafael Teixeira", "Beatriz Ramos", "Lucas Moraes", "Camila Duarte", "Tiago Ribeiro"
  ].freeze

  # Only these seed accounts and their identifiable histories count toward the target.
  CLEANERS = {
    "fabio.cleaner@sabai.test" => nil,
    "carla.cleaner@sabai.test" => ["ana.host@sabai.test", "Copacabana Studio", "Ratings demo: historical cleaning."],
    "diego.cleaner@sabai.test" => ["bruno.host@sabai.test", "Botafogo Loft", "Ratings demo: historical cleaning."],
    "elisa.cleaner@sabai.test" => ["ana.host@sabai.test", "Ipanema Two Bedroom", "Ratings demo: historical cleaning."],
    "maria.cleaner@sabai.test" => ["alex.host@sabai.test", "Sunset Loft", "First cleaning with Maria."]
  }.freeze

  MONTHS = [11, 10, 8, 7, 5, 4, 2, 1].freeze
  RATINGS = [
    [5, 4, 5, 5, 4, 5, 5, 4],
    [5, 4, 5, 5, 3, 5, 5, 4],
    [5, 4, 5, 5, 4, 5, 5, 4],
    [5, 4, 5, 5, 4, 5, 5, 4],
    [5, 4, 5, 5, 4, 5, 5, 3]
  ].freeze
  COMMENTS = [
    [
      "Cheguei para conferir o loft e só precisei repor o café.",
      "A cozinha ficou ótima. Só faltou uma toalha de rosto.",
      "O box ficou sem marcas, mesmo depois de uma semana de chuva.",
      "Os hóspedes chegaram cedo e o apartamento já estava pronto.",
      "O piso da sala ficou impecável. Achei um pouco de areia na varanda.",
      "O sofá ficou sem pelos, o que fez toda a diferença nessa troca.",
      "Gostei do cuidado com as taças e com as bancadas de madeira.",
      "A roupa de cama estava bem posta. Pedi só um ajuste nos travesseiros."
    ],
    [
      "Tinha muita areia na entrada e o corredor ficou limpo até nos cantos.",
      "A limpeza foi boa. A lixeira do banheiro ficou sem saco de reposição.",
      "As roupas de cama ficaram separadas por quarto, do jeito que pedi.",
      "O espelho grande ficou sem uma única mancha.",
      "O fogão ficou limpo, mas precisei tirar a gordura do forno antes da chegada.",
      "Mandou aviso assim que terminou, o que me ajudou com a entrega das chaves.",
      "Deu atenção ao quarto extra mesmo com a troca apertada.",
      "Tudo pronto para a chegada. Só reposicionei as cadeiras da sala."
    ],
    [
      "As duas camas estavam bem arrumadas e o banheiro cheirava a limpo.",
      "A geladeira ficou em ordem. Faltou passar um pano em uma prateleira.",
      "Gostei de encontrar a varanda varrida e seca.",
      "A equipe da portaria liberou tarde, mas a limpeza terminou a tempo.",
      "O quarto principal ficou ótimo. Ainda havia um pouco de poeira no rodapé.",
      "Deixou as toalhas extras no armário certo, como havíamos combinado.",
      "O apartamento estava pronto para as fotos logo depois da limpeza.",
      "A bancada ficou boa. Recolhi só algumas migalhas junto à torradeira."
    ],
    [
      "O banheiro do corredor ficou melhor do que eu esperava.",
      "A sala ficou muito boa. Precisei recolher um copo na varanda.",
      "Separou os itens esquecidos pelos hóspedes e me avisou.",
      "A troca foi tranquila mesmo com o prédio cheio no feriado.",
      "O apartamento ficou bem limpo. Senti falta de repor o tapete do box.",
      "O piso secou a tempo e a entrada ficou sem cheiro forte de produto.",
      "Avisou sobre a lâmpada queimada antes da chegada dos hóspedes.",
      "A limpeza foi caprichada. Havia uma marca pequena na porta de vidro."
    ],
    [
      "Os hóspedes elogiaram o quarto assim que entraram.",
      "Gostei do resultado. Na próxima, vou pedir um cuidado extra com os trilhos.",
      "O micro-ondas ficou limpo por dentro, inclusive o prato.",
      "Consegui liberar o check-in cedo porque estava tudo em ordem.",
      "A suíte ficou impecável. Só precisei repor papel no lavabo.",
      "O apartamento estava fresco e bem ventilado quando fui vistoriar.",
      "Deixou as chaves com a portaria conforme combinado e avisou no mesmo dia.",
      "O piso e os quartos ficaram bons, mas o lavabo precisou de uma segunda limpeza."
    ]
  ].freeze

  def self.verify_local_database!
    config = ActiveRecord::Base.connection_db_config
    host = config.configuration_hash[:host].presence || ENV.fetch("PGHOST", nil)
    local_socket = host.blank? || (host.start_with?("/") && !host.include?(","))
    deployment_or_service = ENV.values_at("DYNO", "HEROKU_APP_NAME", "PGHOSTADDR", "PGSERVICE").any?(&:present?)
    unless Rails.env.development? && config.database == "sabai_development" && local_socket && !deployment_or_service
      raise ArgumentError, "REV-02 requires sabai_development on a local PostgreSQL socket."
    end

    ActiveRecord::Base.with_connection do |connection|
      unless connection.select_value("SELECT inet_server_addr() IS NULL AND current_database() = 'sabai_development'")
        raise ArgumentError, "REV-02 could not verify the local database."
      end
    end
  end

  def run(apply: false)
    User.transaction do
      accounts = User.cleaners.where(email: CLEANERS.keys).order(:id)
      cleaners = (apply ? accounts.lock : accounts).index_by(&:email)
      properties = demo_properties
      puts "REV-02 #{apply ? 'apply' : 'dry run'} | fictional dataset | " \
           "#{properties.count(&:new_record?)} new hosts/properties"
      properties.select(&:new_record?).each(&:save!) if apply

      CLEANERS.each_with_index do |(email, legacy), index|
        if (cleaner = cleaners[email])
          process_cleaner(cleaner, properties, legacy, index, apply: apply)
        else
          puts "#{email}: missing or wrong role; skipped"
        end
      end
    end
  end

  private

  def process_cleaner(cleaner, properties, legacy, index, apply:)
    existing = verified_reviews(cleaner, properties, legacy)
    rows = review_rows(cleaner, existing, index)
    placeholder = available_placeholder(cleaner) if rows.any?
    if rows.any? && !placeholder
      puts "#{cleaner.email}: no valid booking window in the next 28 days; skipped"
      rows.clear
    end

    puts "#{cleaner.email}: #{existing.size} verified, #{rows.size} to add (target #{TARGET})"
    rows.each do |row|
      property = properties.fetch(row.fetch(:property_index))
      puts "  #{row.fetch(:starts_at).to_date} → #{row.fetch(:reviewed_at).to_date} | " \
           "#{row.fetch(:rating)} stars | #{property.user.name}"
      create_review!(cleaner, property, placeholder, row) if apply
    end
  end

  def demo_properties
    HOST_NAMES.each_with_index.map do |name, index|
      number = index + 1
      host = User.find_or_initialize_by(email: "rev02-host-#{number}@sabai.test") do |user|
        user.assign_attributes(role: :host, name: name, password: SecureRandom.base58(32))
      end
      property = host.properties.find_or_initialize_by(name: "REV-02 Apartment #{number}") do |record|
        record.assign_attributes(address: "Rua Fictícia, #{number}", neighborhood: "Ipanema", notes: PROPERTY_NOTE)
      end
      unexpected_host = host.persisted? && (host.name != name || property.new_record?)
      if !host.host? || unexpected_host || property.notes != PROPERTY_NOTE
        raise ArgumentError, "REV-02 dataset identity conflict for #{host.email}."
      end

      property
    end
  end

  def verified_reviews(cleaner, properties, legacy)
    bookings = cleaner.cleaner_bookings.completed.joins(:review)
    notes = MONTHS.each_index.map { |slot| booking_note(slot) }
    current = bookings.where(property: properties.select(&:persisted?), note: notes)
    return current.pluck(:note) unless legacy

    email, property_name, note = legacy
    legacy_property = Property.joins(:user).where(name: property_name, users: { email: email, role: :host })
    current.or(bookings.where(property: legacy_property, note: note)).pluck(:note)
  end

  def review_rows(cleaner, existing, cleaner_index)
    return [] if existing.size >= TARGET

    MONTHS.filter_map.with_index do |month, slot|
      next if existing.include?(booking_note(slot))

      starts_at = Time.zone.local(2026, month, 4 + cleaner_index, 11)
      reviewed_at = ScheduleClock.instant(starts_at + (1 + (slot % 3)).days)
      next if reviewed_at > Time.current
      next if cleaner.cleaner_bookings.where(status: Booking::CONFIRMED_STATUSES + ["completed"])
                     .overlapping(starts_at, starts_at + 1.hour).exists?

      { property_index: (slot + cleaner_index) % HOST_NAMES.size, note: booking_note(slot),
        starts_at: starts_at, reviewed_at: reviewed_at, rating: RATINGS.fetch(cleaner_index).fetch(slot),
        comment: COMMENTS.fetch(cleaner_index).fetch(slot) }
    end.first(TARGET - existing.size)
  end

  def available_placeholder(cleaner)
    return unless cleaner.cleaner_profile_complete?

    hours = cleaner.availabilities.index_by(&:wday)
    (1..28).each do |days_ahead|
      date = ScheduleClock.today + days_ahead
      next unless (availability = hours[date.wday])

      clock = availability.starts_at
      starts_at = Time.zone.local(date.year, date.month, date.day, clock.hour, clock.min, clock.sec)
      return starts_at if User.available_for(starts_at, starts_at + 1.hour).exists?(cleaner.id)
    end

    nil
  end

  def booking_note(slot)
    "#{BOOKING_PREFIX}#{slot + 1}"
  end

  def create_review!(cleaner, property, placeholder, row)
    created_at = ScheduleClock.instant(row.fetch(:starts_at) - 2.days)
    booking = property.bookings.create!(
      cleaner: cleaner, status: :completed, completion_method: :manual,
      note: row.fetch(:note), starts_at: placeholder, ends_at: placeholder + 1.hour, created_at: created_at
    )
    HistoricalDemoCleaning.backdate!(booking, row.fetch(:starts_at), created_at: created_at)
    reviewed_at = row.fetch(:reviewed_at)
    booking.create_review!(**row.slice(:rating, :comment), created_at: reviewed_at, updated_at: reviewed_at)
  end
end
