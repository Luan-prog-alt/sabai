require "digest"

module Observability
  # Soma as medições na memória do processo. Nada aqui toca o banco: quem grava é o Flusher.
  # Só entram nomes de código e números. Parâmetros, URL, IP, usuário e mensagem de erro ficam de fora.
  # Da pessoa, só o perfil (visitante, host ou cleaner), nas visitas por página e nas contagens do assistente.
  class Collector
    BUCKET_SECONDS = 300
    SLOW_MS = 1000
    MAX_KEYS = 2000

    @mutex = Mutex.new
    @metrics = {}
    @errors = {}
    @dropped = 0

    class << self
      attr_reader :dropped

      def record(kind:, name:, dimension: "", duration_ms: 0, at: Time.current)
        key = [bucket(at), kind.to_s, name.to_s.first(120), dimension.to_s.first(60)]
        elapsed = duration_ms.to_f.round
        @mutex.synchronize do
          entry = slot(@metrics, key) { { count: 0, sum_ms: 0, max_ms: 0, slow_count: 0 } } or return
          entry[:count] += 1
          entry[:sum_ms] += elapsed
          entry[:max_ms] = elapsed if elapsed > entry[:max_ms]
          entry[:slow_count] += 1 if elapsed >= SLOW_MS
        end
      end

      def record_error(error, handled:, source: nil, at: Time.current)
        location = place(error)
        source = source.to_s.first(60)
        fingerprint = Digest::SHA256.hexdigest([error.class.name, location, source].join("|")).first(32)
        @mutex.synchronize do
          entry = slot(@errors, fingerprint) do
            { fingerprint: fingerprint, error_class: error.class.name.to_s.first(120), source: source,
              location: location, handled: handled ? true : false, occurrences: 0, first_seen_at: at }
          end or return
          entry[:occurrences] += 1
          entry[:last_seen_at] = at
        end
      end

      # Entrega o que foi somado e recomeça do zero, numa troca só.
      def drain
        metrics, errors = @mutex.synchronize do
          taken = [@metrics, @errors]
          @metrics = {}
          @errors = {}
          taken
        end
        rows = metrics.map do |(bucket_at, kind, name, dimension), sums|
          { bucket_at: bucket_at, kind: kind, name: name, dimension: dimension, **sums }
        end
        [rows, errors.values]
      end

      def reset!
        @mutex.synchronize do
          @metrics = {}
          @errors = {}
          @dropped = 0
        end
      end

      private

      def bucket(time)
        Time.zone.at(time.to_i - (time.to_i % BUCKET_SECONDS))
      end

      # Limite de chaves: um nome inesperado não faz a memória crescer sem fim.
      def slot(store, key)
        return store[key] if store.key?(key)
        return (@dropped += 1) && nil if store.size >= MAX_KEYS

        store[key] = yield
      end

      # O primeiro ponto do código da aplicação, sem o número da linha, para o grupo não mudar a cada edição.
      # Numa view, o nome do método compilado traz números que mudam a cada processo: saem também.
      def place(error)
        root = "#{Rails.root}/"
        line = Array(error.backtrace).find { |frame| frame.start_with?(root) && !frame.include?("/vendor/") }
        line.to_s.delete_prefix(root).sub(/:\d+:in /, " in ").sub(/_{2,3}\d+_\d+(?=')/, "").first(200)
      end
    end
  end
end
